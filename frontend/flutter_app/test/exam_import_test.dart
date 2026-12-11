import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/features/exam_import/exam_import_screen.dart';
import 'package:recallai_frontend/features/exam_import/models/imported_exam.dart';
import 'package:recallai_frontend/features/exam_import/services/exam_import_api.dart';
import 'package:recallai_frontend/features/exam_import/widgets/exam_content.dart';
import 'package:recallai_frontend/models/demo_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> sampleJson;
  setUpAll(() async {
    await DesignAssets.load();
    sampleJson =
        jsonDecode(
              await rootBundle.loadString(
                'assets/exam_import/sample_exam.json',
              ),
            )
            as Map<String, dynamic>;
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
  });
  ImportedExam fixture() => ImportedExam.fromJson(sampleJson);
  Future<void> mount(
    WidgetTester tester,
    Size size, {
    ImportedExam? exam,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = DemoStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      DemoScope(
        store: store,
        child: MaterialApp(
          theme: recallTheme(),
          home: ExamImportScreen(initialExam: exam),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  for (final size in [const Size(390, 844), const Size(1440, 1000)]) {
    testWidgets('import preview, math, table and image render at $size', (
      tester,
    ) async {
      await mount(tester, size);
      await tap(tester, 'Thử đề mẫu có công thức, bảng và hình');
      expect(find.byType(ExamContent), findsWidgets);
      expect(find.byType(Image), findsWidgets);
      expect(find.text('Bắt đầu làm 3 câu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'review is required; answer navigation and unkeyed scoring stay correct',
    (tester) async {
      final exam = fixture();
      await mount(tester, const Size(1440, 1000), exam: exam);
      await tap(tester, 'Bắt đầu làm 3 câu');
      expect(find.text('Nộp bài'), findsNothing);
      for (final q in exam.questions.skip(1)) {
        q.reviewed = true;
      }
      // Confirm the remaining question using the real review control.
      final chip = find.byType(FilterChip).first;
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      await tap(tester, 'Bắt đầu làm 3 câu');
      await tap(tester, '5');
      await tap(tester, 'Câu tiếp theo');
      await tap(tester, 'Câu trước');
      expect(find.textContaining('1 câu đã trả lời'), findsOneWidget);
      await tap(tester, 'Nộp bài');
      await tap(tester, 'Xác nhận nộp bài');
      expect(
        find.text('1 / 2 câu có đáp án được trả lời đúng.'),
        findsOneWidget,
      );
      expect(
        find.text('1 câu chưa có đáp án, không tính vào kết quả.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('cancel editor preserves original question and key', (
    tester,
  ) async {
    final exam = fixture();
    await mount(tester, const Size(1440, 1000), exam: exam);
    final before = jsonEncode(exam.questions.first.toJson());
    await tap(tester, 'Sửa câu 1');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'Nội dung chưa lưu',
    );
    await tap(tester, 'Hủy');
    expect(jsonEncode(exam.questions.first.toJson()), before);
  });
  testWidgets(
    'saved answer correction is reviewed and records user provenance',
    (tester) async {
      final exam = fixture();
      await mount(tester, const Size(1440, 1000), exam: exam);
      await tap(tester, 'Sửa câu 1');
      final dropdown = find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tap(tester, 'B');
      await tap(tester, 'Lưu và xác nhận câu');
      expect(exam.questions.first.correctChoiceId, 'B');
      expect(exam.questions.first.answerSource, 'user_confirmed');
      expect(exam.questions.first.reviewed, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'API sends multipart and reports provider limits without raw error',
    () async {
      final client = MockClient((request) async {
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data'),
        );
        expect(request.url.path, '/api/v1/exam-import/extract');
        return http.Response('{"detail":"datalab_limit"}', 429);
      });
      addTearDown(client.close);
      final api = ExamImportApi(
        baseUrl: 'http://localhost:8000',
        client: client,
      );
      await expectLater(
        api.extract('de.png', Uint8List.fromList([1, 2])),
        throwsA(
          isA<ExamImportFailure>().having(
            (e) => e.message,
            'message',
            contains('Datalab'),
          ),
        ),
      );
    },
  );
}
