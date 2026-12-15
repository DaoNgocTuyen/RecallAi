import 'dart:async';
import 'dart:convert';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/features/classroom/classroom_api.dart';
import 'package:recallai_frontend/features/classroom/flashcard_composer.dart';
import 'package:recallai_frontend/features/classroom/flashcard_generation.dart';

import 'classroom_flow_test.dart'
    show endpoint, listed, mount, out, reqBody, tap;

class _Picker extends FileSelectorPlatform {
  XFile? file;
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    expect(
      acceptedTypeGroups!.single.uniformTypeIdentifiers,
      contains('com.adobe.pdf'),
    );
    return file;
  }
}

const route = '/student/flashcards';
const generate = '$flashcardDecksPath/generate';
const one = {
  'front': 'Khóa chính là gì?',
  'back': 'Định danh duy nhất một dòng.',
};
const sample = 'Các phép nối bảng trong SQL';
const input = 'Tạo thẻ với AI';
Matcher rejected(String code) =>
    throwsA(isA<ClassroomFailure>().having((e) => e.code, 'code', code));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await DesignAssets.load();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
  });

  test(
    'empty input, 0, 11 and more than 1000 code points never use quota',
    () async {
      const api = ClassroomApi('unused', '');
      for (final n in [0, 11]) {
        await expectLater(
          api.generateFlashcards(description: sample, count: n),
          rejected('invalid_input'),
        );
      }
      await expectLater(
        api.generateFlashcards(description: '   ', count: 1),
        rejected('missing_material'),
      );
      await expectLater(
        api.generateFlashcards(description: 'à' * 1001, count: 5),
        rejected('invalid_input'),
      );
    },
  );

  test(
    'file limits and empty/unsupported attachments are checked before upload',
    () async {
      for (final (name, length, why) in [
        ('test.txt', 0, 'empty_file'),
        ('test.bin', 1, 'unsupported_file'),
        ('test.pdf', 10 * 1024 * 1024 + 1, 'file_too_large'),
      ]) {
        await expectLater(
          checkStudyFile(XFile.fromData(Uint8List(length), path: name)),
          rejected(why),
        );
      }
      for (final ext in ['JPG', 'jpeg', 'pdf', 'txt', 'webp', 'png']) {
        expect(
          await checkStudyFile(XFile.fromData(Uint8List(5), path: 'test.$ext')),
          5,
        );
      }
    },
  );

  test('partial or malformed AI output is never saved', () async {
    for (final cards in [
      null,
      [],
      [one, one],
      [
        {'front': 'X', 'back': ' '},
      ],
      [true],
      [one, null],
    ]) {
      final client = MockClient((_) async => out({'cards': cards}));
      addTearDown(client.close);
      final api = ClassroomApi('session', 'https://mock.recallai.test', client);
      await expectLater(
        api.generateFlashcards(description: sample, count: 1),
        rejected('groq_invalid_response'),
      );
    }
  });

  testWidgets(
    'small phone: select, remove and reselect file; generate the 10 card maximum',
    (tester) async {
      final picker = _Picker()
        ..file = XFile.fromData(utf8.encode(sample), path: 'Đề_luyện_tập.TXT');
      final previous = FileSelectorPlatform.instance;
      FileSelectorPlatform.instance = picker;
      addTearDown(() => FileSelectorPlatform.instance = previous);
      var posts = 0;
      await mount(tester, 'student', route, (request) {
        if (request.method == 'GET') return listed([]);
        posts++;
        expect(endpoint(request), generate);
        expect(request.headers['authorization'], 'Bearer session-student');
        expect(
          request.headers['content-type'],
          contains('multipart/form-data; boundary='),
        );
        final body = utf8.decode(request.bodyBytes);
        expect(body, contains('name="count"\r\n\r\n10'));
        expect(body, contains('name="file"; filename="study.txt"'));
        expect(body, isNot(contains('Đề_luyện_tập')));
        expect(body, contains(sample));
        expect(body, contains('Ôn SQL'));
        return out({
          'cards': [
            for (var n = 1; n <= 10; n++)
              {'front': 'Câu $n', 'back': 'Đáp án $n'},
          ],
          'source_truncated': true,
        });
      }, size: const Size(320, 568));
      await tap(tester, input);
      await tap(tester, 'Tạo 5 thẻ với AI');
      expect(posts, 0);
      expect(find.text('11'), findsNothing);
      await tap(tester, 'Chọn tài liệu');
      expect(find.text('Đề_luyện_tập.TXT'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Bỏ tài liệu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Bỏ tài liệu'));
      await tester.pumpAndSettle();
      expect(find.text('Đề_luyện_tập.TXT'), findsNothing);
      await tap(tester, 'Tạo 5 thẻ với AI');
      expect(posts, 0);
      await tap(tester, 'Chọn tài liệu');
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(find.byType(TextField), 'Ôn SQL');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tap(tester, '10');
      await tap(tester, 'Tạo 10 thẻ với AI');
      expect(posts, 1);
      expect(find.text('Đề luyện tập'), findsOneWidget);
      expect(find.text('Câu 10'), findsOneWidget);
      expect(find.textContaining('một phần nội dung'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tap(tester, 'Bỏ bản nháp');
      expect(find.text('Đề_luyện_tập.TXT'), findsOneWidget);
      expect(find.text('Ôn SQL'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'one card from topic, edit both sides, atomic retry, study and flip',
    (tester) async {
      final saves = <Data>[];
      var aiCalls = 0;
      await mount(tester, 'student', route, (r) {
        switch ((r.method, endpoint(r))) {
          case ('GET', flashcardDecksPath):
            return listed([]);
          case ('POST', generate):
            aiCalls++;
            final body = utf8.decode(r.bodyBytes);
            expect(body, contains('name="count"\r\n\r\n1\r\n'));
            expect(body, contains(sample));
            expect(body, isNot(contains('name="file"')));
            return out({
              'cards': [one],
            });
          case ('POST', flashcardDecksPath):
            saves.add(reqBody(r));
            if (saves.length == 1) return out({}, 503);
            return out({'id': 'deck', 'name': 'SQL'}, 200);
          case ('GET', '$flashcardDecksPath/deck/cards'):
            return listed(saves.last.rows('cards'));
          default:
            throw StateError('unexpected path');
        }
      });
      await tap(tester, input);
      await tester.enterText(find.byType(TextField), sample);
      await tap(tester, '1');
      await tap(tester, 'Tạo 1 thẻ với AI');
      expect(saves, isEmpty);
      await tester.enterText(find.byType(TextField), 'SQL');
      await tester.tap(find.byTooltip('Sửa thẻ 1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mặt hỏi');
      await tester.enterText(find.byType(TextFormField).last, 'Mặt đáp');
      await tap(tester, 'Áp dụng');
      await tap(tester, 'Lưu bộ 1 thẻ');
      expect(find.textContaining('Máy chủ chưa xử lý'), findsOneWidget);
      await tap(tester, 'Lưu bộ 1 thẻ');
      expect(aiCalls, 1);
      expect(saves.length, 2);
      expect(saves.first, saves.last);
      expect(
        saves.last['client_request_id'],
        matches(RegExp(r'^[0-9a-f-]{36}$')),
      );
      expect(saves.last['name'], 'SQL');
      expect(saves.last.rows('cards').single, {
        'front': 'Mặt hỏi',
        'back': 'Mặt đáp',
      });
      await tap(tester, 'Ôn bộ thẻ');
      expect(find.text('Mặt hỏi'), findsOneWidget);
      expect(find.text('Mặt đáp'), findsNothing);
      await tap(tester, 'Mặt hỏi');
      expect(find.text('Mặt đáp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'file-only input: limited API shows Vietnamese, keeps material and does not retry automatically',
    (tester) async {
      final picker = _Picker()
        ..file = XFile.fromData(utf8.encode('PDF fixture'), path: 'SQL.pdf');
      final previous = FileSelectorPlatform.instance;
      FileSelectorPlatform.instance = picker;
      addTearDown(() => FileSelectorPlatform.instance = previous);
      var calls = 0;
      await mount(tester, 'student', route, (r) {
        if (r.method == 'GET') return listed([]);
        calls++;
        expect(utf8.decode(r.bodyBytes), contains('filename="study.pdf"'));
        return out({'detail': 'groq_limit'}, 429);
      });
      await tap(tester, input);
      await tap(tester, 'Chọn tài liệu');
      await tap(tester, 'Tạo 5 thẻ với AI');
      await tester.pump(const Duration(minutes: 1));
      expect(find.textContaining('giới hạn lượt dùng'), findsOneWidget);
      expect(find.text('SQL.pdf'), findsOneWidget);
      expect(calls, 1);
    },
  );

  testWidgets('double submit cannot launch a second model request', (
    tester,
  ) async {
    var calls = 0;
    final response = Completer<http.Response>();
    final client = MockClient((r) {
      calls++;
      return response.future;
    });
    addTearDown(client.close);
    final api = ClassroomApi('session', 'https://mock.recallai.test/', client);
    await tester.pumpWidget(
      MaterialApp(
        theme: recallTheme(),
        home: FlashcardComposer(api: api),
      ),
    );
    await tester.enterText(find.byType(TextField), sample);
    await tester.pumpAndSettle();
    final button = find.text('Tạo 5 thẻ với AI');
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Đang tạo thẻ…'), findsOneWidget);
    expect(calls, 1);
    response.complete(out({'detail': 'groq_not_configured'}, 503));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa kết nối được Groq'), findsOneWidget);
    expect(find.text(sample), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
