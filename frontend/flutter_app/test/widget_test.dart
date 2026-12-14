import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/models/demo_store.dart';
import 'package:recallai_frontend/recall_app.dart';
import 'package:recallai_frontend/widgets/cards.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await DesignAssets.load();
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    await font.load();
  });
  const routes = [
    '/splash',
    '/register',
    '/login',
    '/onboarding',
    '/role',
    '/student/dashboard',
    '/student/documents',
    '/student/studio',
    '/student/pdf',
    '/student/generator',
    '/student/quiz',
    '/student/results',
    '/student/explanation',
    '/student/decks',
    '/student/flashcards',
    '/student/review',
    '/student/analytics',
    '/student/planner',
    '/student/classes',
    '/student/assigned-quiz',
    '/student/assigned-results',
    '/teacher/dashboard',
    '/teacher/classes',
    '/teacher/classroom',
    '/teacher/generate',
    '/teacher/questions',
    '/teacher/edit',
    '/teacher/builder',
    '/teacher/assign',
    '/teacher/quizzes',
    '/teacher/grading',
    '/teacher/analytics',
    '/teacher/recommendations',
    '/settings',
  ];
  for (final width in [1440.0, 390.0]) {
    for (final route in routes) {
      testWidgets(
        '$route renders at ${width.toInt()}px without layout exceptions',
        (tester) async {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(RecallApp(initialRoute: route));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    }
  }
  testWidgets('PDF source cards share the same width on mobile', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = DemoStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      RecallApp(initialRoute: '/student/studio', store: store),
    );
    await tester.pumpAndSettle();

    final uploadCard = find.byWidgetPredicate(
      (widget) => widget is RecallCard && widget.color == RecallColors.background,
    );
    final selectedCard = find.byWidgetPredicate(
      (widget) => widget is RecallCard && widget.color == RecallColors.mint,
    );
    final uploadRect = tester.getRect(uploadCard);
    final fileRect = tester.getRect(selectedCard);
    expect(fileRect.left, uploadRect.left);
    expect(fileRect.right, uploadRect.right);

    final removeFile = find.byTooltip('Xóa tệp đã chọn');
    await tester.ensureVisible(removeFile);
    await tester.tap(removeFile);
    await tester.pumpAndSettle();
    expect(store.fileSelected, isFalse);
    expect(selectedCard, findsNothing);
    expect(uploadCard, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile toolbar clears status bar and shows one title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 32);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);

    await tester.pumpWidget(
      const RecallApp(initialRoute: '/student/dashboard'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tổng quan học tập'), findsOneWidget);
    for (final tooltip in ['Menu', 'Thông báo', 'Tài khoản']) {
      expect(
        tester.getTopLeft(find.byTooltip(tooltip)).dy,
        greaterThanOrEqualTo(32),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('avatar menu highlights the active role and switches views', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = DemoStore()..name = 'Trần Minh Anh';
    addTearDown(store.dispose);
    await tester.pumpWidget(
      RecallApp(initialRoute: '/student/studio', store: store),
    );
    await tester.pumpAndSettle();

    final trigger = find.byTooltip('Tài khoản');
    final student = find.text('Giao diện sinh viên');
    final teacher = find.text('Giao diện giáo viên');
    Finder checkFor(Finder label) => find.descendant(
      of: find.ancestor(
        of: label,
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      ),
      matching: find.byIcon(Icons.check_rounded),
    );

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(find.text(store.name), findsOneWidget);
    expect(checkFor(student), findsOneWidget);
    expect(checkFor(teacher), findsNothing);
    expect(
      tester.getTopLeft(find.text(store.name)).dy,
      greaterThan(tester.getBottomRight(trigger).dy),
    );

    await tester.tap(teacher);
    await tester.pumpAndSettle();
    expect(store.teacher, isTrue);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(checkFor(teacher), findsOneWidget);
    expect(find.text('Cài đặt tài khoản'), findsOneWidget);
    expect(find.text('Đăng xuất'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('review calendar aligns weekdays on a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const RecallApp(initialRoute: '/student/review'));
    await tester.pumpAndSettle();

    Finder day(int number) {
      final date = dateLabel(DateTime(2026, 11, number));
      return find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            (widget.properties.label?.contains('$date ·') ?? false),
      );
    }

    final monday = tester.getRect(day(9));
    for (var number = 10; number <= 15; number++) {
      final cell = tester.getRect(day(number));
      expect(cell.top, closeTo(monday.top, 0.01));
      expect(cell.width, closeTo(monday.width, 0.01));
    }

    final month = find.text('Theo tháng');
    await tester.ensureVisible(month);
    await tester.tap(month);
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(day(1)).dx,
      closeTo(tester.getCenter(find.text('CN')).dx, 0.01),
    );
    expect(tester.getTopLeft(day(2)).dy, greaterThan(tester.getTopLeft(day(1)).dy));
    expect(tester.takeException(), isNull);
  });

  for (final (width, textScale, columns) in [
    (1440.0, 1.0, 4),
    (390.0, 1.0, 2),
    (390.0, 1.5, 1),
  ]) {
    testWidgets('dashboard metrics and actions align in $columns columns', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        const RecallApp(initialRoute: '/student/dashboard'),
      );
      await tester.pumpAndSettle();

      final metrics = find.byType(Metric);
      expect(metrics, findsNWidgets(4));
      expect(find.text('7'), findsOneWidget);
      expect(find.text('Ngày học liên tiếp'), findsOneWidget);
      final cards = List.generate(4, (i) => tester.getRect(metrics.at(i)));
      for (var i = 0; i < cards.length; i++) {
        final firstInRow = cards[i - i % columns];
        expect(cards[i].top, firstInRow.top);
        expect(cards[i].size, firstInRow.size);
        if (i >= columns) {
          expect(cards[i].left, cards[i - columns].left);
          expect(cards[i].top - cards[i - columns].bottom, 16);
        }
      }
      final actions = [
        for (final label in [
          'Tải tài liệu',
          'Tạo bài luyện tập',
          'Học Flashcard',
          'Xem lịch ôn tập',
        ])
          tester.getRect(find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((widget) =>
                widget is ConstrainedBox &&
                widget.constraints.minHeight == 48),
          )),
      ];
      for (var i = 0; i < actions.length; i++) {
        final firstInRow = actions[i - i % columns];
        expect(actions[i].top, firstInRow.top);
        expect(actions[i].size, firstInRow.size);
        expect(actions[i].height, greaterThanOrEqualTo(48));
        if (i % columns != 0) {
          expect(actions[i].left - actions[i - 1].right, 16);
        }
        if (i >= columns) {
          expect(actions[i].left, actions[i - columns].left);
          expect(actions[i].top - actions[i - columns].bottom, 16);
        }
      }
      expect(tester.takeException(), isNull);
    });
  }
  test('mock sample statistics and review dates remain consistent', () {
    final store = DemoStore();
    expect(store.correct, 7);
    expect(store.wrongIndices, [5, 6, 7]);
    expect(store.accuracy, 70);
    store.explain(5);
    store.saveCard(
      store.explained.prompt,
      store.explained.correctText,
      store.explained.explanation,
    );
    expect(store.dueCount, 25);
    store.rate('Khó');
    expect(store.currentCard!.due, DateTime(2026, 11, 12, 9, 10));
    expect(store.dueCount, 24);
    store.reviewAgain(store.currentCard!);
    expect(store.dueCount, 25);
  });
  testWidgets('mistake editor creates an editable card with source identity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = DemoStore()..explain(5);
    await tester.pumpWidget(
      RecallApp(initialRoute: '/student/explanation', store: store),
    );
    await tester.pumpAndSettle();
    final create = find.text('Tạo Flashcard');
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'INNER JOIN giữ lại những dòng nào?',
    );
    final save = find.text('Lưu vào bộ thẻ');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(store.currentCard!.question.id, 'Q-CSDL-06');
    expect(store.currentCard!.front, 'INNER JOIN giữ lại những dòng nào?');
    expect(find.text('Học bằng Flashcard'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets('quiz keeps answers when moving back and hides grading labels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = DemoStore()..beginQuiz();
    await tester.pumpWidget(
      RecallApp(initialRoute: '/student/quiz', store: store),
    );
    await tester.pumpAndSettle();
    expect(find.text('ĐÁP ÁN ĐÚNG'), findsNothing);
    await tester.tap(find.text('Định danh duy nhất một bản ghi'));
    await tester.tap(find.text('Câu tiếp theo'));
    await tester.pumpAndSettle();
    expect(store.questionIndex, 1);
    await tester.tap(find.text('Câu trước'));
    await tester.pumpAndSettle();
    expect(store.questionIndex, 0);
    expect(store.answers[0], 0);
    expect(find.text('ĐÁP ÁN ĐÚNG'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
