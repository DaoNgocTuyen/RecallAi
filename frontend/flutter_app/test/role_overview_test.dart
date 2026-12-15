import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/features/classroom/flashcard_screen.dart';

import 'classroom_flow_test.dart' as flow;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await DesignAssets.load();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
  });

  testWidgets(
    'small student home opens private flashcards without a dashboard fetch',
    (tester) async {
      final calls = <String>[];
      await flow.mount(tester, 'student', '/student/dashboard', (r) {
        calls.add(flow.endpoint(r));
        return flow.listed([]);
      }, size: const Size(320, 640));
      expect(calls, isEmpty);
      expect(find.text('Quản lý lớp'), findsNothing);
      await flow.tap(tester, 'Mở Flashcard AI');
      expect(find.byType(FlashcardDeckScreen), findsOneWidget);
      expect(calls, ['/me/flashcard-decks']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'teacher classroom handles long titles and real collection sizes at 320dp',
    (tester) async {
      await flow.mount(tester, 'teacher', '/teacher/dashboard', (r) {
        if (flow.endpoint(r) == '/classrooms') {
          return flow.listed([
            {
              ...flow.room,
              'name': 'Đại số và hình học nâng cao học kỳ một',
              'description': 'Cùng học các bài về tam giác và bất đẳng thức.',
            },
          ]);
        }
        return flow.listed([]);
      }, size: const Size(320, 640));
      expect(find.text('Mở Flashcard AI'), findsNothing);
      await flow.tap(tester, 'Quản lý lớp');
      expect(find.text('1'), findsOneWidget);
      await flow.tap(tester, 'Đại số và hình học nâng cao học kỳ một');
      await flow.tap(tester, 'Bài được giao');
      expect(find.text('Chưa có bài được giao.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'student count only includes assignments the server says are actionable',
    (tester) async {
      await flow.mount(tester, 'student', '/student/assignments', (r) {
        if (flow.endpoint(r) == '/classrooms') return flow.listed([flow.room]);
        return flow.listed([
          for (final state in [
            'available',
            'in_progress',
            'submitted',
            'released',
            'expired',
            'not_open',
          ])
            {...flow.assignment, 'id': state, 'student_state': state},
        ]);
      }, size: const Size(320, 640));
      expect(find.text('Bạn còn 2 bài có thể làm ngay.'), findsOneWidget);
      expect(find.text('Đã nộp · Chờ công bố'), findsOneWidget);
      expect(find.text('Đã công bố kết quả'), findsOneWidget);
      expect(find.text('Đã hết hạn'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
