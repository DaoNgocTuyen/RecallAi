import 'package:flutter/material.dart' show BackButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/features/classroom/classroom_api.dart';
import 'package:recallai_frontend/features/classroom/report_widgets.dart';

import 'classroom_flow_test.dart' as flow;

const learner = {
  'student_id': 'an',
  'full_name': 'Minh An',
  'status': 'active',
  'joined_at': '2026-09-05T02:00:00Z',
};
const path = '/classrooms/room/members/an/learning-insights';
const evidence = {
  'assignment_title': 'Kiểm tra hình học',
  'position': 3,
  'question': 'Tam giác ABC vuông tại A. Cạnh nào là cạnh huyền?',
  'selected_choice_id': 'B',
  'selected_text': 'AC',
  'correct_choice_id': 'A',
  'correct_text': 'BC',
};
final gap = {
  'chapter': 'Tam giác vuông',
  'concept': 'Xác định cạnh huyền',
  'wrong_count': 2,
  'recurring': true,
  'suggestion':
      'Đánh dấu góc vuông rồi chỉ ra cạnh đối diện trước khi tính độ dài.',
  'evidence': [
    evidence,
    {...evidence, 'assignment_title': 'Bài tập tuần 2', 'position': 1},
  ],
};
const history = [
  {
    'assignment_id': 'work',
    'attempt_id': 'attempt',
    'title': 'Kiểm tra hình học',
    'kind': 'quiz',
    'submitted_at': '2026-12-14T08:30:00Z',
    'score_percent': 75,
    'correct_count': 3,
    'graded_count': 4,
    'wrong_count': 1,
    'unanswered_count': 0,
  },
  {
    'assignment_id': 'math',
    'attempt_id': 'second',
    'title': 'Bài tập tuần 2',
    'kind': 'homework',
    'submitted_at': '2026-12-11T08:30:00Z',
    'score_percent': 25,
    'correct_count': 1,
    'graded_count': 4,
    'wrong_count': 2,
    'unanswered_count': 1,
  },
];
const dashboard = {
  'enrolled_count': 2,
  'graded_student_count': 1,
  'submission_count': 2,
  'average_score': 50,
  'items': [
    {
      ...learner,
      'average_score': 50,
      'submission_count': 2,
      'topics': [
        {'concept': 'Định lý Pythagore'},
      ],
    },
    {
      'full_name': 'An Bình',
      'student_id': 'binh',
      'average_score': null,
      'submission_count': 0,
      'topics': [],
    },
  ],
  'topics': [
    {'concept': 'Định lý Pythagore', 'wrong_count': 2, 'student_count': 1},
  ],
};
final report = {
  'history': history,
  'correct_count': 4,
  'average_score': 50,
  'student_id': 'an',
  'submission_count': 2,
  'graded_count': 8,
  'wrong_count': 3,
  'unanswered_count': 1,
  'source': 'local',
  'ai_status': 'not_requested',
  'items': [
    gap,
    {
      ...gap,
      'chapter': 'Đại số',
      'concept': 'Quy tắc đổi dấu',
      'wrong_count': 1,
      'recurring': false,
      'suggestion': 'Kiểm tra dấu khi chuyển vế.',
      'evidence': [
        {
          ...evidence,
          'assignment_title': 'Bài tập đại số',
          'position': 4,
          'question': 'Tính x nếu x + 3 = 0.',
          'selected_text': '3',
          'correct_text': '-3',
        },
      ],
    },
  ],
};

Future<void> roster(
  WidgetTester tester,
  http.Response Function(http.Request) answer,
) async {
  await flow.mount(tester, 'teacher', '/teacher/classes', (r) {
    switch (flow.endpoint(r)) {
      case '/classrooms':
        return flow.listed([flow.room]);
      case '/classrooms/room/dashboard':
        return flow.out(dashboard);
      case '/classrooms/room/members':
        return flow.listed([
          learner,
          {
            ...learner,
            'status': 'removed',
            'student_id': 'mai',
            'full_name': 'Mai',
          },
        ]);
      case '/classrooms/room/assignments':
      case '/classrooms/room/invitations':
        return flow.listed([]);
      default:
        expect(flow.endpoint(r), path);
        expect(r.headers['Authorization'], 'Bearer session-teacher');
        return answer(r);
    }
  }, size: const Size(320, 640));
  await flow.tap(tester, 'Toán 9A');
  await flow.tap(tester, 'Thành viên');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await DesignAssets.load();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
  });

  testWidgets(
    '320dp: only active students open reports; no AI until confirmation',
    (tester) async {
      final calls = <String>[];
      await roster(tester, (r) {
        calls.add(r.method);
        if (r.method == 'POST') {
          expect(flow.reqBody(r), {'use_ai': true});
          return flow.out({...report, 'source': 'groq', 'ai_status': 'ready'});
        }
        return flow.out(report);
      });
      await flow.tap(tester, 'Mai');
      expect(calls, isEmpty);
      await flow.tap(tester, 'Minh An');
      expect(calls, ['GET']);
      for (final label in [
        'Lỗi lặp lại · 2 câu sai',
        'Dấu hiệu cần kiểm tra · 1 câu sai',
        'Kiểm tra hình học',
        'Lịch sử làm bài',
        '8 câu đã chấm',
        '3 sai',
        '1 bỏ trống',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.textContaining('Cạnh nào'), findsNothing);
      expect(find.textContaining('Đáp án:'), findsNothing);
      await flow.tap(tester, 'Phân tích với AI');
      expect(find.textContaining('email'), findsOneWidget);
      await flow.tap(tester, 'Hủy');
      expect(calls, ['GET']);
      await flow.tap(tester, 'Phân tích với AI');
      await flow.tap(tester, 'Đồng ý phân tích');
      expect(calls, ['GET', 'POST']);
      expect(find.textContaining('Gợi ý từ Groq'), findsOneWidget);
      expect(find.text('Phân tích với AI'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (count, title) in [
    (0, 'Chưa có bài nộp'),
    (2, 'Chưa ghi nhận câu sai'),
  ]) {
    testWidgets('no AI when $title', (tester) async {
      await roster(tester, (r) {
        expect(r.method, 'GET');
        return flow.out({
          ...report,
          'submission_count': count,
          'correct_count': 0,
          'average_score': count == 0 ? null : 0,
          'history': history.take(count).toList(),
          'graded_count': count,
          'wrong_count': 0,
          'unanswered_count': count,
          'items': [],
        });
      });
      await flow.tap(tester, 'Minh An');
      expect(find.text(title), findsOneWidget);
      expect(find.text('Phân tích với AI'), findsNothing);
    });
  }

  testWidgets(
    'quota fallback stays local and revoked access clears cached evidence',
    (tester) async {
      var revoked = false;
      await roster(tester, (r) {
        if (r.method == 'POST') {
          return flow.out({...report, 'ai_status': 'limited'});
        }
        if (revoked) return flow.out({'detail': 'not_found'}, 404);
        return flow.out(report);
      });
      await flow.tap(tester, 'Minh An');
      await flow.tap(tester, 'Phân tích với AI');
      await flow.tap(tester, 'Đồng ý phân tích');
      expect(find.textContaining('giới hạn lượt'), findsOneWidget);
      expect(find.text('Xác định cạnh huyền'), findsOneWidget);
      revoked = true;
      final refresh = find.byTooltip('Tải lại bài làm');
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Xác định cạnh huyền'), findsNothing);
      expect(find.text('Thử lại'), findsOneWidget);
    },
  );

  testWidgets('reject evidence for a different student', (tester) async {
    await roster(
      tester,
      (_) => flow.out(<String, dynamic>{...report, 'student_id': 'other'}),
    );
    await flow.tap(tester, 'Minh An');
    expect(find.text('Xác định cạnh huyền'), findsNothing);
    expect(
      find.text(const ClassroomFailure(0, 'invalid_response').message),
      findsOneWidget,
    );
  });

  testWidgets('grading view opens the correct learner across assignments', (
    tester,
  ) async {
    var views = 0;
    await flow.mount(tester, 'teacher', '/teacher/classes', (r) {
      expect(r.method, 'GET');
      switch (flow.endpoint(r)) {
        case '/classrooms':
          return flow.listed([flow.room]);
        case '/classrooms/room/assignments':
          return flow.listed([flow.assignment]);
        case '/classrooms/room/invitations':
          return flow.listed([]);
        case '/classrooms/room/members':
          return flow.listed([learner]);
        case '/assignments/work':
          return flow.out(flow.assignment);
        case '/assignments/work/submissions':
          return flow.listed([
            {
              ...learner,
              'attempt_id': 'attempt',
              'state': 'submitted',
              'submitted_at': flow.receipt['submitted_at'],
              'summary': flow.summary,
            },
          ]);
        case '/assignments/work/submissions/attempt':
          return flow.out({
            ...flow.receipt,
            'summary': flow.summary,
            'items': [],
            'answers': [],
          });
        case path:
          views++;
          return flow.out(report);
        default:
          return flow.out({'detail': 'not_found'}, 404);
      }
    });
    await flow.tap(tester, 'Toán 9A');
    await flow.tap(tester, 'Bài được giao');
    await flow.tap(tester, 'Tam giác vuông');
    await flow.tap(tester, 'Minh An');
    expect(views, 0);
    await flow.tap(tester, 'Xem kiến thức cần ôn');
    expect(views, 1);
    expect(find.text('Xác định cạnh huyền'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final size in [const Size(320, 640), const Size(1440, 900)]) {
    testWidgets('teacher dashboard, summary and single assessment at $size', (
      tester,
    ) async {
      final requests = <String>[];
      await flow.mount(tester, 'teacher', '/teacher/dashboard', (r) {
        final p = flow.endpoint(r);
        expect(r.method, 'GET');
        requests.add(p);
        switch (p) {
          case '/classrooms':
            return flow.listed([flow.room]);
          case '/classrooms/room/members':
            return flow.listed([learner]);
          case '/classrooms/room/assignments':
          case '/classrooms/room/invitations':
            return flow.listed([]);
          case '/classrooms/room/dashboard':
            return flow.out(dashboard);
          case path:
            return flow.out(report);
          case '/assignments/math/submissions/second':
            return flow.out({
              ...flow.receipt,
              'id': 'second',
              'assignment_id': 'math',
              'items': [
                {...flow.item, 'correct_choice_id': 'A'},
                {
                  ...flow.item,
                  'id': 'item2',
                  'position': 2,
                  'correct_choice_id': 'A',
                },
              ],
              'answers': [
                {'item_id': 'item', 'choice_id': 'B'},
              ],
              'summary': history.last,
            });
          default:
            return flow.out({'detail': 'not_found'}, 404);
        }
      }, size: size);
      await flow.tap(tester, 'Quản lý lớp');
      await flow.tap(tester, 'Toán 9A');
      expect(find.text('Chất lượng học tập'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('50%'), findsNWidgets(2));
      expect(find.text('1/1 học sinh · 2 lượt sai'), findsOneWidget);
      expect(find.text('Chưa có bài chấm'), findsOneWidget);
      expect(find.text('0%'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(requests, isNot(contains(path)));
      await flow.tap(tester, 'Minh An');
      expect(requests.last, path);
      expect(find.text('Xác định cạnh huyền'), findsOneWidget);
      expect(find.textContaining('Cạnh nào'), findsNothing);
      expect(find.textContaining('Đáp án'), findsNothing);
      expect(find.text('Câu 1'), findsNothing);
      final left = tester.getTopLeft(find.text('Đánh giá tổng quan'));
      final right = tester.getTopLeft(find.text('Lịch sử làm bài'));
      if (size.width > 900) {
        expect(right.dx, greaterThan(left.dx + 400));
        expect(right.dy, closeTo(left.dy, 8));
      } else {
        expect(right.dy, greaterThan(left.dy));
      }
      await flow.tap(tester, 'Bài tập tuần 2');
      expect(requests.where((p) => p.contains('/submissions/')).toList(), [
        '/assignments/math/submissions/second',
      ]);
      expect(find.text('Chi tiết từng câu'), findsOneWidget);
      expect(find.text('Học sinh chọn'), findsOneWidget);
      expect(find.text('Học sinh bỏ trống'), findsOneWidget);
      expect(find.text('Đáp án đúng'), findsNWidgets(2));
      expect(find.text('Viết nhận xét'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Lịch sử làm bài'), findsOneWidget);
      expect(find.text('Đáp án đúng'), findsNothing);
    });
  }
  testWidgets('dashboard cannot block other tabs when API denies access', (
    tester,
  ) async {
    var calls = 0;
    await flow.mount(tester, 'teacher', '/teacher/classes', (r) {
      switch (flow.endpoint(r)) {
        case '/classrooms':
          return flow.listed([flow.room]);
        case '/classrooms/room/dashboard':
          calls++;
          if (calls == 1) return flow.out({'detail': 'forbidden'}, 403);
          return flow.out({
            ...dashboard,
            'enrolled_count': 0,
            'graded_student_count': 0,
            'submission_count': 0,
            'items': [],
            'topics': [],
            'average_score': null,
          });
        case '/classrooms/room/assignments':
          return flow.listed([flow.assignment]);
        default:
          return flow.listed([]);
      }
    });
    await flow.tap(tester, 'Toán 9A');
    expect(find.textContaining('không có quyền'), findsOneWidget);
    await flow.tap(tester, 'Thử lại');
    expect(find.text('Chưa có học sinh trong lớp'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
    await flow.tap(tester, 'Bài được giao');
    expect(find.text('Tam giác vuông'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('missing scores are distinct from a real zero', () {
    expect(gradePercent(null), '—');
    expect(gradePercent(0), '0%');
    expect(gradePercent(100), '100%');
    expect(gradePercent(76.5), '76,5%');
    expect(gradePercent(1.75), '1,75%');
  });
  testWidgets(
    'teacher history rejects mismatched attempt, then server denies retry',
    (tester) async {
      var attempt = 0;
      await flow.mount(tester, 'teacher', '/teacher/classes', (r) {
        switch (flow.endpoint(r)) {
          case '/classrooms':
            return flow.listed([flow.room]);
          case '/classrooms/room/dashboard':
            return flow.out(dashboard);
          case path:
            return flow.out(report);
          case '/assignments/work/submissions/attempt':
            if (++attempt > 1) return flow.out({'detail': 'not_found'}, 404);
            return flow.out({
              ...flow.receipt,
              'id': 'other',
              'items': [flow.item],
              'answers': [],
              'summary': flow.summary,
            });
          default:
            return flow.listed([]);
        }
      });
      await flow.tap(tester, 'Toán 9A');
      await flow.tap(tester, 'Minh An');
      await flow.tap(tester, 'Kiểm tra hình học');
      expect(
        find.text(const ClassroomFailure(0, 'invalid_response').message),
        findsOneWidget,
      );
      expect(find.text('Chi tiết từng câu'), findsNothing);
      await flow.tap(tester, 'Thử lại');
      expect(find.textContaining('không có quyền truy cập'), findsOneWidget);
      expect(find.text('Chi tiết từng câu'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
