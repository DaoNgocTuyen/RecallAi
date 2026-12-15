import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/features/classroom/classroom_api.dart';
import 'package:recallai_frontend/features/classroom/classroom_widgets.dart';
import 'package:recallai_frontend/features/classroom/exam_bank_screen.dart';
import 'package:recallai_frontend/features/exam_import/models/imported_exam.dart';
import 'package:recallai_frontend/models/demo_store.dart';
import 'package:recallai_frontend/recall_app.dart';
import 'package:recallai_frontend/services/auth_api.dart';

const roomPath = '/classrooms/room';
const assignmentPath = '/assignments/work';
const room = {
  'id': 'room',
  'name': 'Toán 9A',
  'description': 'Hình học',
  'owner_name': 'Cô Mai',
};
const assignment = {
  'id': 'work',
  'classroom_id': 'room',
  'title': 'Tam giác vuông',
  'kind': 'homework',
  'opens_at': '2026-12-15T02:00:00Z',
  'due_at': '2027-01-01T04:00:00Z',
  'question_count': 1,
};
const item = {
  'id': 'item',
  'position': 1,
  'blocks': [
    {'type': 'text', 'text': 'AB = 3, AC = 4. Tính BC?'},
  ],
  'choices': [
    {
      'id': 'A',
      'blocks': [
        {'type': 'text', 'text': '5 cm'},
      ],
    },
    {
      'id': 'B',
      'blocks': [
        {'type': 'text', 'text': '6 cm'},
      ],
    },
  ],
};
const summary = {
  'correct_count': 1,
  'graded_count': 1,
  'wrong_count': 0,
  'unanswered_count': 0,
  'score_percent': 100,
};
const receipt = {
  'id': 'attempt',
  'assignment_id': 'work',
  'status': 'submitted',
  'attempt_no': 1,
  'revision': 5,
  'submitted_at': '2026-12-15T02:20:00Z',
};
const chapter = {'id': 'chapter', 'name': 'Tam giác'};
const attempt = {
  'id': 'attempt',
  'assignment_id': 'work',
  'status': 'in_progress',
  'revision': 1,
  'items': [item],
  'answers': [],
  'due_at': '2027-01-01T04:00:00Z',
};

http.Response out(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);
http.Response listed(List<Object> items) =>
    out({'items': items, 'total': items.length});
String endpoint(http.Request request) =>
    request.url.path.replaceFirst('/api/v1', '');
Data reqBody(http.Request r) => jsonDecode(r.body) as Data;

Future<void> tap(WidgetTester tester, String label) async {
  final f = find.text(label).last;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> mount(
  WidgetTester tester,
  String role,
  String route,
  http.Response Function(http.Request) handle, {
  Size size = const Size(390, 844),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = MockClient((r) async => handle(r));
  addTearDown(client.close);
  final store = DemoStore()
    ..authSession = AuthSession.fromJson({
      'workspace': role,
      'access_token': 'session-$role',
      'email': 'classroom@example.com',
      'full_name': 'Demo Test',
    });
  addTearDown(store.dispose);
  await tester.pumpWidget(
    RecallApp(
      initialRoute: route,
      store: store,
      authApi: AuthApi(baseUrl: 'https://mock.recallai.test/', client: client),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ImportedExam fixture;
  setUpAll(() async {
    await DesignAssets.load();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
    fixture = ImportedExam.fromJson(
      jsonDecode(
            await rootBundle.loadString('assets/exam_import/sample_exam.json'),
          )
          as Data,
    );
  });

  testWidgets(
    'teacher creates a class and sends an in-app Gmail invitation only',
    (tester) async {
      Data? created, invited;
      final writes = <String>[];
      await mount(tester, 'teacher', '/teacher/dashboard', (r) {
        final path = endpoint(r);
        if (r.method != 'GET') writes.add(path);
        switch ((r.method, path)) {
          case ('GET', '/classrooms'):
            return listed([if (created != null) room]);
          case ('POST', '/classrooms'):
            created = reqBody(r);
            return out(room, 201);
          case ('GET', '$roomPath/assignments'):
            return listed([]);
          case ('GET', '$roomPath/members'):
            return listed([]);
          case ('GET', '$roomPath/invitations'):
            return listed([
              if (invited != null)
                {
                  'id': 'invite',
                  'email': invited!['email'],
                  'status': 'pending',
                  'expires_at': '2027-01-02T06:00:00Z',
                },
            ]);
          case ('POST', '$roomPath/invitations'):
            invited = reqBody(r);
            return out({'id': 'invite', 'status': 'pending'}, 201);
          default:
            return out({'detail': 'not_found'}, 404);
        }
      });
      await tap(tester, 'Quản lý lớp');
      await tap(tester, 'Tạo lớp học');
      await tester.enterText(find.byType(TextFormField).first, 'Toán 9A');
      await tap(tester, 'Tạo lớp');
      expect(created?['name'], 'Toán 9A');
      await tap(tester, 'Mời bằng Gmail');
      expect(find.textContaining('không gửi thư'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField),
        ' Hoc.Sinh+lop@GMAIL.COM ',
      );
      await tap(tester, 'Tạo lời mời');
      expect(invited?['email'], 'hoc.sinh+lop@gmail.com');
      expect(writes, ['/classrooms', '$roomPath/invitations']);
      expect(find.text('hoc.sinh+lop@gmail.com'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'student accepts invite, reconciles autosave conflict and only sees published result',
    (tester) async {
      var accepted = false,
          published = false,
          submitted = false,
          conflict = true;
      Data? finalPayload;
      final writes = <String>[];
      await mount(tester, 'student', '/student/classes', (r) {
        final path = endpoint(r);
        if (r.method != 'GET') writes.add(path);
        switch ((r.method, path)) {
          case ('GET', '/classrooms'):
            return listed([if (accepted) room]);
          case ('GET', '/me/classroom-invitations'):
            return listed([
              if (!accepted)
                {
                  'id': 'invite',
                  'classroom_name': room['name'],
                  'owner_name': 'Cô Mai',
                  'status': 'pending',
                  'expires_at': '2027-01-02T06:00:00Z',
                },
            ]);
          case ('POST', '/me/classroom-invitations/invite/accept'):
            accepted = true;
            return out(room);
          case ('GET', '$roomPath/assignments'):
            return listed([
              {...assignment, 'student_state': 'available'},
            ]);
          case ('GET', assignmentPath):
            return out({...assignment, 'student_state': 'available'});
          case ('POST', '$assignmentPath/attempts'):
            return out(attempt, 201);
          case ('PUT', '/attempts/attempt/answers'):
            if (conflict) {
              conflict = false;
              return out({'detail': 'stale_revision'}, 409);
            }
            return out({'revision': 4});
          case ('GET', '/attempts/attempt'):
            return out({
              ...attempt,
              'revision': 3,
              'answers': [
                {'item_id': 'item', 'choice_id': 'B'},
              ],
            });
          case ('POST', '/attempts/attempt/submit'):
            submitted = true;
            finalPayload = reqBody(r);
            return out(receipt);
          case ('GET', '/attempts/attempt/result'):
            return published
                ? out({
                    'summary': summary,
                    'feedback_text': 'Trình bày theo Py-ta-go.',
                    'published_at': '2026-12-16T00:00:00Z',
                  })
                : out({'detail': 'result_unpublished'}, 409);
          default:
            return out({'detail': 'not_found'}, 404);
        }
      });
      await tap(tester, 'Chấp nhận');
      expect(accepted, isFalse);
      await tap(tester, 'Tham gia');
      expect(accepted, isTrue);
      await tap(tester, 'Tam giác vuông');
      await tap(tester, 'Bắt đầu làm bài');
      expect(find.text('Đáp án đúng'), findsNothing);
      // ExamRichText uses an inline text span, not the raw Text.data property.
      final answer = find.text('A.').last;
      await tester.ensureVisible(answer);
      await tester.tap(answer);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(find.textContaining('Có thay đổi ở phiên khác'), findsOneWidget);
      await tap(tester, 'Giữ bản của tôi và đồng bộ');
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      await tap(tester, 'Nộp bài');
      expect(submitted, isFalse);
      await tap(tester, 'Xác nhận nộp bài');
      expect(submitted, isTrue);
      expect(finalPayload, {
        'expected_revision': 4,
        'answers': [
          {'item_id': 'item', 'choice_id': 'A'},
        ],
      });
      await tap(tester, 'Kiểm tra kết quả');
      expect(find.text('Giáo viên chưa công bố kết quả.'), findsOneWidget);
      expect(find.text('100%'), findsNothing);
      published = true;
      await tap(tester, 'Thử lại');
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Trình bày theo Py-ta-go.'), findsOneWidget);
      expect(find.text('Đáp án đúng'), findsNothing);
      expect(writes.where((p) => p.endsWith('/answers')), hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'teacher saves a named imported draft by chapter preserving blocks and missing keys',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Data? saved;
      final client = MockClient((r) async {
        return switch ((r.method, endpoint(r))) {
          ('GET', '/exam-chapters') => listed([chapter]),
          ('POST', '/exams') => () {
            saved = reqBody(r);
            return out({'id': 'exam'}, 201);
          }(),
          _ => out({'detail': 'not_found'}, 404),
        };
      });
      addTearDown(client.close);
      final api = ClassroomApi('teacher', 'https://mock.recallai.test', client);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openClassPage<bool>(
                  context,
                  'Lưu vào ngân hàng đề',
                  ExamEditor(api: api, imported: fixture),
                ),
                child: const Text('Mở rà soát'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, 'Mở rà soát');
      await tester.enterText(find.byType(TextFormField).first, 'Đề hình học');
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tap(tester, 'Tam giác');
      await tap(tester, 'Lưu đề');
      expect(saved?['title'], 'Đề hình học');
      expect(saved?['chapter_id'], 'chapter');
      final items = saved!.rows('items');
      expect(items, hasLength(3));
      expect(
        items[0].rows('blocks').map((b) => b.str('type')),
        containsAll(['text', 'image', 'math']),
      );
      expect(
        items[1].rows('blocks').map((b) => b.str('type')),
        contains('table'),
      );
      expect(items[2]['correct_choice_id'], isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('teacher saves private feedback and confirms close and publish', (
    tester,
  ) async {
    String draft = '';
    var closed = false, published = false;
    var publishes = 0;
    await mount(tester, 'teacher', '/teacher/classes', (r) {
      switch ((r.method, endpoint(r))) {
        case ('GET', '/classrooms'):
          return listed([room]);
        case ('GET', '$roomPath/assignments'):
          return listed([assignment]);
        case ('GET', '$roomPath/invitations') || ('GET', '$roomPath/members'):
          return listed([]);
        case ('GET', assignmentPath):
          return out({
            ...assignment,
            if (closed) 'closed_at': '2026-12-16T00:00:00Z',
            if (published) 'results_published_at': '2026-12-16T00:00:00Z',
          });
        case ('GET', '$assignmentPath/submissions'):
          return listed([
            {
              'full_name': 'Học sinh mẫu',
              'state': 'submitted',
              'attempt_id': 'attempt',
              'submitted_at': receipt['submitted_at'],
              'summary': summary,
            },
          ]);
        case ('GET', '$assignmentPath/submissions/attempt'):
          return out({
            ...receipt,
            'items': [
              {...item, 'correct_choice_id': 'A'},
            ],
            'answers': [
              {'item_id': 'item', 'choice_id': 'B'},
            ],
            'summary': summary,
            'feedback_text_draft': draft,
          });
        case ('GET', '$assignmentPath/analysis'):
          return out({
            'submitted_count': 1,
            'recipient_count': 1,
            'has_data': true,
            'chapters': [],
            'items': [],
            'suggested_item_ids': [],
          });
        case ('PUT', '$assignmentPath/submissions/attempt/feedback'):
          draft = reqBody(r).str('feedback_text');
          return out({'feedback_text_draft': draft});
        case ('POST', '$assignmentPath/close'):
          closed = true;
          return out({...assignment, 'closed_at': '2026-12-16T00:00:00Z'});
        case ('POST', '$assignmentPath/publish-results'):
          publishes++;
          published = true;
          return out({'published_count': 1});
        default:
          return out({'detail': 'not_found'}, 404);
      }
    }, size: const Size(1440, 1000));
    await tap(tester, 'Toán 9A');
    await tap(tester, 'Bài được giao');
    await tap(tester, 'Tam giác vuông');
    await tap(tester, 'Học sinh mẫu');
    final correct = find.byKey(const ValueKey('choice-A'));
    final selected = find.byKey(const ValueKey('choice-B'));
    expect(
      find.descendant(of: correct, matching: find.text('Đáp án đúng')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: selected, matching: find.text('Học sinh chọn')),
      findsOneWidget,
    );
    expect(tester.widget<Card>(correct).color, RecallColors.mint);
    expect(
      tester.widget<Card>(selected).color,
      Theme.of(tester.element(selected)).colorScheme.errorContainer,
    );
    expect(
      find.descendant(
        of: selected,
        matching: find.byIcon(Icons.check_circle_outline),
      ),
      findsNothing,
    );
    await tap(tester, 'Viết nhận xét');
    await tester.enterText(find.byType(TextFormField), 'Cần nêu công thức.');
    await tap(tester, 'Lưu nhận xét');
    expect(draft, 'Cần nêu công thức.');
    final back = MaterialLocalizations.of(
      tester.element(find.byType(AppBar)),
    ).backButtonTooltip;
    await tester.tap(find.byTooltip(back).last);
    await tester.pumpAndSettle();
    await tap(tester, 'Xem phân tích lỗi');
    expect(find.textContaining('Cần ít nhất 2 bài nộp'), findsOneWidget);
    expect(find.text('Soạn bài ôn cho lớp'), findsOneWidget);
    await tester.tap(find.byTooltip(back).last);
    await tester.pumpAndSettle();
    await tap(tester, 'Đóng bài sớm');
    expect(closed, isFalse);
    await tap(tester, 'Đóng bài');
    expect(closed, isTrue);
    await tap(tester, 'Công bố kết quả');
    expect(publishes, 0);
    await tap(tester, 'Công bố');
    expect(publishes, 1);
    expect(find.textContaining('Đã công bố:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'teacher schedules only selected keyed exam items after confirmation',
    (tester) async {
      Data? assigned;
      await mount(tester, 'teacher', '/teacher/classes', (r) {
        switch ((r.method, endpoint(r))) {
          case ('GET', '/classrooms'):
            return listed([room]);
          case ('GET', '$roomPath/assignments'):
            return listed([if (assigned != null) assignment]);
          case ('GET', '$roomPath/members'):
            return listed([
              {
                'student_id': 'active',
                'status': 'active',
                'full_name': 'Học sinh A',
              },
              {
                'student_id': 'removed',
                'status': 'removed',
                'full_name': 'Học sinh B',
              },
            ]);
          case ('GET', '$roomPath/invitations'):
            return listed([]);
          case ('GET', '/exams'):
            return listed([
              {'id': 'exam', 'title': 'Đề định lý'},
            ]);
          case ('GET', '/exams/exam'):
            return out({
              'id': 'exam',
              'title': 'Đề định lý',
              'revision': 7,
              'items': [
                {...item, 'correct_choice_id': 'A'},
                {
                  ...item,
                  'id': 'unkeyed',
                  'position': 2,
                  'correct_choice_id': null,
                },
              ],
            });
          case ('POST', '$roomPath/assignments'):
            assigned = reqBody(r);
            return out(assignment, 201);
          default:
            return out({'detail': 'not_found'}, 404);
        }
      }, size: const Size(1440, 1000));
      await tap(tester, 'Toán 9A');
      await tap(tester, 'Giao bài');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tap(tester, 'Đề định lý');
      await tap(tester, 'Chọn hạn nộp');
      final cal = tester.element(find.byType(DatePickerDialog));
      final l = MaterialLocalizations.of(cal);
      await tester.tap(find.byTooltip(l.nextMonthTooltip));
      await tester.pumpAndSettle();
      await tap(tester, '15');
      await tap(tester, l.okButtonLabel);
      final timer = tester.element(find.byType(TimePickerDialog));
      await tap(tester, MaterialLocalizations.of(timer).okButtonLabel);
      await tap(tester, 'Giao bài');
      expect(assigned, isNull);
      expect(find.textContaining('chưa có đáp án'), findsOneWidget);
      await tap(tester, 'Chỉ giao câu đã chọn');
      await tester.tap(find.byType(CheckboxListTile).first);
      await tester.pumpAndSettle();
      await tap(tester, 'Giao bài');
      expect(assigned, isNull);
      expect(find.textContaining('Lớp: Toán 9A'), findsOneWidget);
      expect(find.textContaining('Hạn nộp:'), findsOneWidget);
      expect(
        find.textContaining('1 thành viên đang hoạt động'),
        findsOneWidget,
      );
      expect(find.textContaining('lời mời chưa chấp nhận'), findsOneWidget);
      await tap(tester, 'Xác nhận giao bài');
      expect(assigned?['exam_item_ids'], ['item']);
      expect(assigned?['exam_revision'], 7);
      expect(assigned?['answer_visibility'], 'never');
      expect(DateTime.parse(assigned!['due_at'] as String).isUtc, isTrue);
      expect(
        assigned?['publish_key'],
        matches(
          RegExp(
            r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'review defaults to no visible key, while live answer selection stays mint',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuestionView(
              item,
              answer: 'B',
              review: QuestionReview.student,
            ),
          ),
        ),
      );
      final selected = find.byKey(const ValueKey('choice-B'));
      expect(
        find.descendant(of: selected, matching: find.text('Bạn chọn')),
        findsOneWidget,
      );
      expect(find.text('Đáp án đúng'), findsNothing);
      expect(tester.widget<Card>(selected).color, isNot(RecallColors.mint));
      final choices = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuestionView(
              item,
              answer: 'B',
              keyAnswer: 'A',
              select: choices.add,
            ),
          ),
        ),
      );
      expect(find.text('Đáp án đúng'), findsNothing);
      expect(find.text('Bạn chọn'), findsNothing);
      expect(tester.widget<Card>(selected).color, RecallColors.mint);
      expect(
        find.descendant(
          of: selected,
          matching: find.byIcon(Icons.check_circle_outline),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('A.'));
      expect(choices, ['A']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('student makes private flashcards and flips their two sides', (
    tester,
  ) async {
    Data? deck, card;
    await mount(tester, 'student', '/student/flashcards', (r) {
      switch ((r.method, endpoint(r))) {
        case ('GET', '/me/flashcard-decks'):
          return listed([if (deck != null) deck!]);
        case ('POST', '/me/flashcard-decks'):
          deck = {'id': 'deck', ...reqBody(r)};
          return out(deck!, 201);
        case ('GET', '/me/flashcard-decks/deck/cards'):
          return listed([if (card != null) card!]);
        case ('POST', '/me/flashcard-decks/deck/cards'):
          card = {'id': 'card', ...reqBody(r)};
          return out(card!, 201);
        default:
          return out({'detail': 'not_found'}, 404);
      }
    });
    await tap(tester, 'Tạo bộ flashcard');
    await tester.enterText(find.byType(TextFormField), 'Ôn hình');
    await tap(tester, 'Tạo bộ');
    await tap(tester, 'Thêm thẻ');
    await tester.enterText(find.byType(TextFormField).first, 'Cạnh huyền');
    await tester.enterText(
      find.byType(TextFormField).last,
      'Cạnh đối diện góc vuông',
    );
    await tap(tester, 'Lưu thẻ');
    expect(card?['back'], 'Cạnh đối diện góc vuông');
    await tap(tester, 'Ôn bộ thẻ');
    expect(find.text('Cạnh huyền'), findsOneWidget);
    expect(find.text('Cạnh đối diện góc vuông'), findsNothing);
    await tap(tester, 'Lật xem mặt sau');
    expect(find.text('Cạnh đối diện góc vuông'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
