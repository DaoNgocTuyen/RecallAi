import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/features/exam_import/exam_import_screen.dart';
import 'package:recallai_frontend/features/exam_import/models/imported_exam.dart';
import 'package:recallai_frontend/features/exam_import/services/exam_import_api.dart';
import 'package:recallai_frontend/features/exam_import/widgets/exam_content.dart';
import 'package:recallai_frontend/models/demo_store.dart';

const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400">'
    '<path d="M 50 350 L 200 50 L 350 350 Z" fill="none" stroke="#17332d" stroke-width="3"/>'
    '<text x="200" y="30">A</text></svg>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> sample;
  setUpAll(() async {
    await DesignAssets.load();
    sample =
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
  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).first;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'SVG proposal requires explicit acceptance and is used in attempt at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final exam = ImportedExam.fromJson(sample);
        exam.questions.removeRange(1, exam.questions.length);
        final question = exam.questions.first;
        final block = question.blocks.firstWhere((b) => b.type == 'image');
        final original = block.data;
        final client = MockClient((request) async {
          expect(request.url.path, '/api/v1/exam-import/geometry/rebuild');
          final body = jsonDecode(request.body) as Map;
          expect(body['image'], original);
          expect(body['context'], contains('tam giác'));
          return http.Response(
            jsonEncode({
              'spec': {'description': 'Triangle ABC'},
              'svg': svg,
              'warnings': ['Đối chiếu với hình gốc.'],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });
        addTearDown(client.close);
        final store = DemoStore();
        addTearDown(store.dispose);
        await tester.pumpWidget(
          DemoScope(
            store: store,
            child: MaterialApp(
              theme: recallTheme(),
              home: ExamImportScreen(
                initialExam: exam,
                api: ExamImportApi(
                  baseUrl: 'http://localhost:8010',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Bắt đầu làm 1 câu'), findsOneWidget);
        expect(find.text('Hình dựng lại · SVG'), findsNothing);
        await tap(tester, 'Dựng SVG cho hình');
        expect(find.text('Hình dựng lại · SVG'), findsOneWidget);
        expect(block.useRebuilt, isFalse);
        expect(block.data, original);
        await tap(tester, 'Đã đối chiếu · Dùng SVG trong bài làm');
        expect(block.useRebuilt, isTrue);
        await tap(tester, 'Bắt đầu làm 1 câu');
        expect(find.text('Ảnh gốc'), findsNothing);
        final content = find.byType(ExamContent).first;
        expect(
          find.descendant(
            of: content,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is SvgPicture && w.semanticsLabel == 'Hình học đã dựng lại',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        // JSON round trip retains source, geometry and the explicit selection.
        final copy = ImportedExam.fromJson(
          jsonDecode(jsonEncode(exam.toJson())) as Map<String, dynamic>,
        );
        final copied = copy.questions.first.blocks.firstWhere(
          (b) => b.type == 'image',
        );
        expect(copied.useRebuilt, isTrue);
        expect(copied.rebuiltSvg, svg);
        expect(copied.data, original);
      },
    );
  }
  testWidgets('unsupported drawing reports error and retains source', (
    tester,
  ) async {
    final exam = ImportedExam.fromJson(sample);
    exam.questions.removeRange(1, exam.questions.length);
    final block = exam.questions.first.blocks.firstWhere(
      (b) => b.type == 'image',
    );
    final original = block.data;
    final client = MockClient(
      (_) async => http.Response('{"detail":"geometry_unsupported"}', 422),
    );
    addTearDown(client.close);
    final store = DemoStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      DemoScope(
        store: store,
        child: MaterialApp(
          theme: recallTheme(),
          home: ExamImportScreen(
            initialExam: exam,
            api: ExamImportApi(
              baseUrl: 'http://localhost:8010',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Dựng SVG cho hình');
    expect(find.textContaining('Chưa nhận diện chắc chắn'), findsOneWidget);
    expect(block.data, original);
    expect(block.rebuiltSvg, isEmpty);
    expect(block.useRebuilt, isFalse);
  });
}
