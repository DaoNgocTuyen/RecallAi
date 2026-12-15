import 'dart:convert';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/features/question_bank/bank_api.dart';
import 'package:recallai_frontend/recall_app.dart';
import 'package:recallai_frontend/services/auth_api.dart';

const _bank = '/api/v1/question-bank';
const _host = 'https://api.recallai.test/';
const _id = 'a7055ad1-763d-44e6-bccd-4eae05170ad0';
typedef Json = Map<String, dynamic>;

class _Picker extends FileSelectorPlatform {
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile.fromData(Uint8List.fromList([1, 2, 3]), path: 'de.pdf');
}

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json'},
);

Json _summary(String preview, {String id = _id, bool answered = true}) => {
  'id': id,
  'topic': 'Toán',
  'source': 'Tự soạn',
  'preview': preview,
  'has_answer': answered,
};

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _text(WidgetTester tester, String label) =>
    _tap(tester, find.text(label).last);

Future<void> _login(
  WidgetTester tester,
  http.Response Function(http.Request) handle, {
  bool teacher = false,
}) async {
  tester.view.physicalSize = teacher
      ? const Size(1440, 1000)
      : const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final calls = <http.Request>[];
  final client = MockClient((request) async {
    if (request.url.path == '/api/v1/auth/login') {
      return _json({
        'access_token': 'session-for-test',
        'full_name': 'Test User',
        'email': 'user@example.com',
        'workspace': teacher ? 'teacher' : 'student',
      });
    }
    calls.add(request);
    return handle(request);
  });
  addTearDown(() {
    client.close();
    expect(calls, isNotEmpty);
    for (final request in calls) {
      expect(request.url.host, 'api.recallai.test');
      if (request.url.path.startsWith(_bank)) {
        expect(request.headers['Authorization'], 'Bearer session-for-test');
      } else {
        expect(request.url.path, startsWith('/api/v1/exam-import/'));
        expect(request.headers['Authorization'], isNull);
      }
    }
  });
  await tester.pumpWidget(
    RecallApp(
      authApi: AuthApi(baseUrl: _host, client: client),
    ),
  );
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.first, 'user@example.com');
  await tester.enterText(fields.last, 'test-password');
  await _text(tester, 'Đăng nhập');
  expect(find.text('Xin chào, Test User'), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String sample;
  setUpAll(() async {
    await DesignAssets.load();
    sample = await rootBundle.loadString('assets/exam_import/sample_exam.json');
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
  });

  testWidgets(
    'teacher sidebar: create, view, edit, practise, confirm deletion',
    (tester) async {
      Json? entry;
      final requests = <String>[];
      await _login(tester, (r) {
        requests.add('${r.method} ${r.url.path}');
        switch ('${r.method} ${r.url.path}') {
          case 'GET $_bank':
            return _json({
              'total': entry == null ? 0 : 1,
              'items': [
                if (entry != null)
                  _summary(entry!['question']['blocks'][0]['text']),
              ],
            });
          case 'POST $_bank':
            entry = jsonDecode(r.body)['items'].single as Json;
            entry!['question']['id'] = _id;
            return _json({'added': 1, 'duplicates': 0});
          case 'GET $_bank/$_id':
            return _json(entry!);
          case 'PUT $_bank/$_id':
            entry = jsonDecode(r.body) as Json;
            return _json(entry!);
          case 'DELETE $_bank/$_id':
            entry = null;
            return http.Response('', 204);
          default:
            return http.Response('', 404);
        }
      }, teacher: true);
      await _text(tester, 'Ngân hàng câu hỏi');
      await _text(tester, 'Thêm câu hỏi');
      await _text(tester, 'Bỏ lựa chọn cuối');
      await _text(tester, 'Bỏ lựa chọn cuối');
      await _text(tester, 'Lưu câu hỏi');
      expect(requests, ['GET $_bank']);
      final fields = find.byType(TextFormField);
      for (final (i, value) in ['Toán', 'Một cộng một?', '2', '3'].indexed) {
        await tester.enterText(fields.at(i), value);
      }
      await _text(tester, 'B');
      await _text(tester, 'Lưu câu hỏi');
      expect(entry?['question']['answer_source'], 'user_confirmed');
      expect(entry?['question']['choices'], hasLength(2));
      await _text(tester, 'Một cộng một?');
      expect(find.text('Đáp án đúng: B'), findsOneWidget);
      await _text(tester, 'Đóng');
      await _tap(tester, find.byTooltip('Tùy chọn câu hỏi'));
      await _text(tester, 'Sửa');
      await tester.enterText(fields.at(1), '1 + 1 = ?');
      await _text(tester, 'A');
      await _text(tester, 'Lưu câu hỏi');
      expect(entry?['question']['correct_choice_id'], 'A');
      expect(find.text('1 + 1 = ?'), findsOneWidget);
      await _tap(tester, find.byType(Checkbox));
      await _text(tester, 'Luyện tập 1 câu');
      await _text(tester, '2');
      await _text(tester, 'Nộp bài');
      await _text(tester, 'Xác nhận nộp bài');
      expect(
        find.text('1 / 1 câu có đáp án được trả lời đúng.'),
        findsOneWidget,
      );
      await _text(tester, 'Về ngân hàng câu hỏi');
      for (final button in ['Hủy', 'Xóa câu hỏi']) {
        await _tap(tester, find.byTooltip('Tùy chọn câu hỏi'));
        await _text(tester, 'Xóa');
        expect(entry, isNotNull);
        await _text(tester, button);
      }
      expect(entry, isNull);
      expect(requests.where((r) => r.startsWith('DELETE')), hasLength(1));
      expect(find.text('Luyện tập 1 câu'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('student: import PDF, save selection, handle empty OCR and retry', (
    tester,
  ) async {
    final picker = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = _Picker();
    addTearDown(() => FileSelectorPlatform.instance = picker);
    final exam = jsonDecode(sample) as Json;
    exam['source_name'] = 'de.pdf';
    final questions = exam['questions'] as List;
    questions[0]['blocks'].add({'type': 'math', 'text': ' '});
    questions[1]['choices'][0]['blocks'].add({
      'type': 'table',
      'rows': [
        [' '],
      ],
    });
    questions.add({
      ...questions[2] as Json,
      'number': 4,
      'id': 'q-4',
      'blocks': [
        {'type': 'table', 'rows': []},
      ],
    });
    final batches = <List>[];
    const geometry = {
      'description': 'Tam giác ABC',
      'points': [
        {'id': 'A', 'x': 30, 'y': 20},
        {'id': 'B', 'x': 30, 'y': 80},
        {'id': 'C', 'x': 110, 'y': 20},
      ],
      'segments': [
        {'start': 'A', 'end': 'B'},
        {'start': 'B', 'end': 'C'},
        {'start': 'C', 'end': 'A'},
      ],
    };
    await _login(tester, (r) {
      switch (r.url.path) {
        case '/api/v1/exam-import/status':
          return _json({'configured': true, 'geometry_configured': true});
        case '/api/v1/exam-import/extract':
          return _json(exam);
        case '/api/v1/exam-import/geometry/rebuild':
          return _json({
            'spec': geometry,
            'svg':
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 140 100"><path d="M30 20 L30 80 L110 20 Z" fill="none" stroke="black"/></svg>',
          });
        case _bank:
          if (r.method == 'GET') {
            return _json({
              'total': 1,
              'items': [_summary('Câu đã nhập')],
            });
          }
          batches.add(jsonDecode(r.body)['items'] as List);
          if (batches.length == 1) return http.Response('', 503);
          return _json({'added': 1, 'duplicates': 1});
        default:
          return http.Response('', 404);
      }
    });
    await _text(tester, 'Nhập đề từ PDF / ảnh');
    expect(find.textContaining('Thử đề mẫu'), findsNothing);
    await _text(tester, 'Chọn PDF / ảnh');
    await _text(tester, 'Đọc đề bằng Datalab');
    await _text(tester, 'Dựng SVG cho hình');
    await _text(tester, 'Đã đối chiếu · Dùng SVG trong bài làm');
    await _text(tester, 'Lưu vào ngân hàng');
    expect(find.text('Đã chọn 3 / 4 câu'), findsOneWidget);
    expect(find.text('Câu 4 · Không thể lưu'), findsOneWidget);
    await _tap(tester, find.textContaining('Câu 3 ·'));
    await tester.enterText(find.byType(TextFormField), ' Hình học ');
    await _text(tester, 'Lưu đã chọn');
    expect(find.textContaining('tạm thời chưa khả dụng'), findsOneWidget);
    expect(find.text('Đã chọn 2 / 4 câu'), findsOneWidget);
    await _text(tester, 'Lưu đã chọn');
    expect(batches, hasLength(2));
    expect(batches.first, batches.last);
    final saved = batches.last;
    expect(saved, hasLength(2));
    expect(saved.first['source'], 'de.pdf');
    expect(saved.first['topic'], 'Hình học');
    expect(saved.first['question']['blocks'], hasLength(3));
    expect(saved.first['question']['blocks'][1]['use_rebuilt'], isTrue);
    expect(saved.first['question']['blocks'][1]['geometry'], geometry);
    expect(
      saved.first['question']['blocks'][1]['data'],
      questions[0]['blocks'][1]['data'],
    );
    expect(
      saved.first['question']['blocks'][2]['text'],
      questions[0]['blocks'][2]['text'],
    );
    expect(saved[1]['question']['choices'][0]['blocks'], hasLength(1));
    expect(
      saved[1]['question']['blocks'][1]['rows'],
      questions[1]['blocks'][1]['rows'],
    );
    expect(find.text('Đã lưu 1 câu · Bỏ qua 1 câu trùng'), findsOneWidget);
    await _text(tester, 'Mở ngân hàng');
    expect(find.text('Câu đã nhập'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('student dashboard: retry, paginate, search and filter', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    await _login(tester, (r) {
      final query = r.url.queryParameters;
      queries.add(query);
      if (queries.length == 1) return http.Response('', 401);
      if (query['q']!.isNotEmpty) return _json({'total': 0, 'items': []});
      final id = query['offset']!;
      return _json({
        'total': 2,
        'items': [_summary('Câu $id', id: id)],
      });
    });
    await _text(tester, 'Mở ngân hàng câu hỏi');
    expect(find.textContaining('Phiên đã hết hạn'), findsOneWidget);
    await _text(tester, 'Thử lại');
    await _text(tester, 'Xem thêm');
    expect(queries.last['offset'], '1');
    expect(find.text('2 / 2 câu hỏi'), findsOneWidget);
    await _text(tester, 'Chưa có đáp án');
    expect(queries.last['answered'], 'false');
    expect(queries.last['offset'], '0');
    await tester.enterText(find.byType(TextFormField), 'Tích phân');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(queries.last, {
      'q': 'Tích phân',
      'answered': 'false',
      'offset': '0',
    });
    expect(find.textContaining('Không tìm thấy câu phù hợp'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sample exam remains local and cannot be saved to an account', (
    tester,
  ) async {
    final requests = <Uri>[];
    final client = MockClient((r) async {
      requests.add(r.url);
      return http.Response('', 500);
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      RecallApp(
        initialRoute: '/demo/exam-import',
        authApi: AuthApi(baseUrl: _host, client: client),
      ),
    );
    await tester.pumpAndSettle();
    await _text(tester, 'Thử đề mẫu có công thức, bảng và hình');
    // The asset bundle reads from disk outside the test's fake clock.
    for (
      var i = 0;
      i < 20 && find.text('Bắt đầu làm 3 câu').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('Bắt đầu làm 3 câu'), findsOneWidget);
    expect(find.text('Lưu vào ngân hàng'), findsNothing);
    expect(find.text('Mở ngân hàng'), findsNothing);
    expect(requests, isEmpty);
  });

  test('invalid backend payloads become recoverable bank errors', () async {
    final client = MockClient(
      (r) async => _json({
        'items': [{}],
        'total': 1,
      }),
    );
    addTearDown(client.close);
    final api = BankApi('test', baseUrl: _host, client: client);
    await expectLater(api.list('', null, 0), throwsA(isA<BankFailure>()));
    await expectLater(api.get(_id), throwsA(isA<BankFailure>()));
  });
}
