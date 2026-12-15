import 'dart:async';

import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import 'assignment_builder.dart';
import 'classroom_api.dart';
import 'classroom_overview.dart';
import 'classroom_screen.dart';
import 'classroom_widgets.dart';
import 'learner_insights.dart';

export 'assignment_builder.dart';

class StudentAssignment extends StatefulWidget {
  const StudentAssignment({
    super.key,
    required this.api,
    required this.initial,
  });
  final ClassroomApi api;
  final Data initial;
  @override
  State<StudentAssignment> createState() => _StudentAssignmentState();
}

class _StudentAssignmentState extends State<StudentAssignment>
    with ClassroomActions<StudentAssignment> {
  String get path => "/assignments/${widget.initial.str('id')}";
  Future<void> start(VoidCallback reload) => action(() async {
    final response = await widget.api.post('$path/attempts');
    if (!mounted) return;
    if (response.str('status') == 'submitted' ||
        response.str('status') == 'expired') {
      await openClassPage<void>(
        context,
        'Bài làm của tôi',
        StudentReceipt(api: widget.api, receipt: response),
      );
    } else if (response.rows('items').isNotEmpty) {
      await openClassPage<void>(
        context,
        widget.initial.str('title'),
        AttemptPage(api: widget.api, view: response),
      );
    } else {
      throw const ClassroomFailure(0, 'invalid_response');
    }
    if (mounted) reload();
  });

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: () => widget.api.get(path),
    show: (context, row, reload) {
      final state = row.str('student_state');
      return VStack([
        AssignmentBadge(row, teacher: false),
        VStack([
          SectionTitle(row.str('title'), large: true),
          Muted(
            "${kindLabel(row)} · ${row.integer('question_count')} câu · 1 lượt",
          ),
        ], gap: 4),
        RecallCard(
          minHeight: 0,
          padding: 16,
          child: VStack([
            for (final (label, key, icon) in [
              ('Giờ mở', 'opens_at', Icons.event_available_outlined),
              ('Hạn nộp', 'due_at', Icons.alarm_rounded),
            ])
              Row(
                children: [
                  Icon(icon, color: RecallColors.green, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text("$label: ${classDate(context, row.str(key))}"),
                  ),
                ],
              ),
          ], gap: 12),
        ),
        if (issue != null) InlineError(issue!),
        if ([
          'available',
          'in_progress',
          'submitted',
          'released',
        ].contains(state))
          RecallButton(switch (state) {
            'in_progress' => 'Tiếp tục làm bài',
            'submitted' => 'Xem xác nhận nộp',
            'released' => 'Xem kết quả',
            _ => 'Bắt đầu làm bài',
          }, onPressed: busy ? null : () => start(reload)),
        RecallButton(
          'Tải lại trạng thái',
          outlined: true,
          onPressed: busy ? null : reload,
        ),
      ]);
    },
  );
}

class AttemptPage extends StatefulWidget {
  const AttemptPage({super.key, required this.api, required this.view});
  final ClassroomApi api;
  final Data view;
  @override
  State<AttemptPage> createState() => _AttemptPageState();
}

class _AttemptPageState extends State<AttemptPage> {
  ClassroomApi get api => widget.api;
  String get path => "/attempts/${widget.view.str('id')}";
  late int revision = widget.view.integer('revision');
  late final items = widget.view.rows('items');
  late Map<String, String> answers = _answers(widget.view);
  Timer? timer;
  Data? conflict, receipt;
  Data? pendingSubmit;
  int index = 0;
  bool dirty = false, saving = false, blocked = false, confirming = false;
  String? issue;

  static Map<String, String> _answers(Data row) => {
    for (final answer in row.rows('answers'))
      answer.str('item_id'): answer.str('choice_id'),
  };

  static List<Data> _encodeAnswers(Map<String, String> input) => [
    for (final id in (input.keys.toList()..sort()))
      {'item_id': id, 'choice_id': input[id]},
  ];

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void select(String id, String? answer) {
    if (blocked || receipt != null || pendingSubmit != null) return;
    setState(() {
      if (answer == null) {
        answers.remove(id);
      } else {
        answers[id] = answer;
      }
      dirty = true;
      if (conflict == null) issue = null;
    });
    scheduleSave();
  }

  void scheduleSave() {
    timer?.cancel();
    if (conflict == null && !blocked && pendingSubmit == null) {
      timer = Timer(const Duration(milliseconds: 650), save);
    }
  }

  bool terminal(String s) => s == 'submitted' || s == 'expired';
  bool closed(ClassroomFailure e) => [
    'assignment_closed',
    'assignment_expired',
    'attempt_expired',
    'attempt_already_submitted',
    'attempt_closed',
    'deadline_passed',
    'attempt_not_open',
    'assignment_not_open',
  ].contains(e.code);

  Future<void> readConflict() async {
    try {
      final latest = await api.get(path);
      if (!mounted) return;
      setState(() {
        if (terminal(latest.str('status'))) {
          receipt = latest;
          dirty = false;
          pendingSubmit = null;
          issue = null;
        } else {
          conflict = latest;
          pendingSubmit = null;
          issue =
              'Có thay đổi ở phiên khác. Chọn bản máy chủ hoặc giữ bản đang làm trên thiết bị này.';
        }
      });
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          blocked = true;
          issue = errorMessage(e);
        });
      }
    }
  }

  Future<void> save() async {
    if (!mounted ||
        saving ||
        !dirty ||
        conflict != null ||
        blocked ||
        pendingSubmit != null ||
        receipt != null) {
      return;
    }
    final snapshot = Map<String, String>.of(answers);
    setState(() => saving = true);
    var saved = false;
    try {
      final result = await api.put('$path/answers', {
        'expected_revision': revision,
        'answers': _encodeAnswers(snapshot),
      });
      if (!mounted) return;
      saved = true;
      setState(() {
        revision = result.integer('revision', revision);
        dirty = !_same(snapshot, answers);
        issue = null;
      });
    } on ClassroomFailure catch (e) {
      if (!mounted) return;
      if (e.code == 'stale_revision') {
        await readConflict();
      } else {
        setState(() {
          issue = e.message;
          blocked = closed(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
        if (saved && dirty) scheduleSave();
      }
    }
  }

  bool _same(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length &&
      a.entries.every((pair) => b[pair.key] == pair.value);

  void resolve(bool useServer) {
    final server = conflict;
    if (server == null) return;
    setState(() {
      revision = server.integer('revision', revision);
      if (useServer) answers = _answers(server);
      dirty = !useServer;
      blocked = false;
      conflict = null;
      issue = null;
    });
    if (dirty) scheduleSave();
  }

  Future<void> submit() async {
    if (blocked ||
        saving ||
        confirming ||
        conflict != null ||
        receipt != null) {
      return;
    }
    timer?.cancel();
    if (pendingSubmit == null) {
      setState(() => confirming = true);
      final remaining = items.length - answers.length;
      final ok = await confirmClassAction(
        context,
        title: 'Nộp bài?',
        description: remaining > 0
            ? 'Còn $remaining câu chưa trả lời. Sau khi nộp, bạn không thể sửa.'
            : 'Bạn đã trả lời tất cả câu. Sau khi nộp, bạn không thể sửa.',
        action: 'Xác nhận nộp bài',
      );
      if (!mounted) return;
      setState(() => confirming = false);
      if (!ok) {
        scheduleSave();
        return;
      }
      pendingSubmit = {
        'expected_revision': revision,
        'answers': _encodeAnswers(answers),
      };
    }
    setState(() {
      saving = true;
      issue = null;
    });
    try {
      final result = await api.post('$path/submit', pendingSubmit!);
      if (mounted) {
        setState(() {
          receipt = result;
          dirty = false;
          pendingSubmit = null;
        });
      }
    } on ClassroomFailure catch (e) {
      if (!mounted) return;
      if (e.code == 'stale_revision') {
        await readConflict();
      } else {
        setState(() {
          issue = e.message;
          blocked = closed(e);
          // Preserve the exact payload for a retry after an uncertain response.
          if (e.status >= 400 && e.status < 500) pendingSubmit = null;
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> reloadStatus() async {
    setState(() => saving = true);
    await readConflict();
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (receipt case final value?) {
      return StudentReceipt(api: api, receipt: value);
    }
    final item = items[index];
    final id = item.str('id');
    return PopScope(
      canPop: !dirty && !saving && pendingSubmit == null,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || saving) return;
        final leave = await confirmClassAction(
          context,
          title: 'Rời bài làm?',
          description: pendingSubmit != null
              ? 'Chưa xác minh được máy chủ đã nhận bài. Mở lại bài để xem trạng thái.'
              : 'Một số câu chưa đồng bộ. Rời trang sẽ mất thay đổi chưa lưu.',
          action: 'Rời bài làm',
        );
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: VStack([
        Muted("Hạn nộp: ${classDate(context, widget.view.str('due_at'))}"),
        VStack([
          Text(
            "Câu ${index + 1} / ${items.length} · Đã chọn ${answers.length} câu",
            style: Theme.of(context).textTheme.labelLarge,
          ),
          LinearProgressIndicator(
            value: items.isEmpty
                ? 0
                : (answers.length / items.length).clamp(0.0, 1.0),
            minHeight: 6,
            borderRadius: BorderRadius.circular(4),
            backgroundColor: RecallColors.border,
            semanticsLabel: 'Số câu đã chọn',
          ),
        ], gap: 8),
        LinearProgressIndicator(value: (index + 1) / items.length),
        QuestionView(
          item,
          answer: answers[id] ?? '',
          select: blocked || pendingSubmit != null || conflict != null
              ? null
              : (choice) => select(id, choice),
        ),
        if (answers.containsKey(id) &&
            !blocked &&
            pendingSubmit == null &&
            conflict == null)
          TextButton(
            onPressed: () => select(id, null),
            child: const Text('Bỏ chọn câu này'),
          ),
        if (issue != null) InlineError(issue!),
        if (conflict != null)
          ActionGroup([
            RecallButton(
              'Nạp bản máy chủ',
              outlined: true,
              onPressed: saving ? null : () => resolve(true),
            ),
            RecallButton(
              'Giữ bản của tôi và đồng bộ',
              onPressed: saving ? null : () => resolve(false),
            ),
          ]),
        if (blocked)
          RecallButton(
            'Đọc lại trạng thái bài',
            outlined: true,
            onPressed: saving ? null : reloadStatus,
          ),
        if (!blocked &&
            dirty &&
            issue != null &&
            conflict == null &&
            pendingSubmit == null)
          RecallButton(
            'Thử lưu lại',
            outlined: true,
            onPressed: saving ? null : save,
          ),
        Muted(
          saving
              ? 'Đang đồng bộ…'
              : dirty
              ? 'Có thay đổi chưa lưu'
              : 'Đã đồng bộ',
        ),
        ActionGroup([
          RecallButton(
            'Câu trước',
            outlined: true,
            onPressed: index == 0 ? null : () => setState(() => index--),
          ),
          if (index + 1 < items.length)
            RecallButton(
              'Câu tiếp theo',
              outlined: true,
              onPressed: () => setState(() => index++),
            ),
          RecallButton(
            pendingSubmit == null ? 'Nộp bài' : 'Thử nộp lại',
            onPressed: blocked || saving || conflict != null ? null : submit,
          ),
        ]),
      ]),
    );
  }
}

class StudentReceipt extends StatelessWidget {
  const StudentReceipt({super.key, required this.api, required this.receipt});
  final ClassroomApi api;
  final Data receipt;

  @override
  Widget build(BuildContext context) {
    final expired = receipt.str('status') == 'expired';
    return VStack([
      SectionTitle(expired ? 'Đã hết hạn' : 'Đã nộp bài', large: true),
      if (expired)
        const Muted('Không có bài nộp. Hệ thống không tự nộp khi hết hạn.')
      else ...[
        Muted(
          "Đã nộp lúc ${classDate(context, receipt.str('submitted_at'))}. Điểm, nhận xét chỉ hiện sau công bố.",
        ),
        RecallButton(
          'Kiểm tra kết quả',
          onPressed: () {
            openClassPage<void>(
              context,
              'Kết quả',
              LoadPane(
                fetch: () => api.get("/attempts/${receipt.str('id')}/result"),
                show: (context, data, _) => data.str('published_at').isEmpty
                    ? const Muted('Giáo viên chưa công bố kết quả.')
                    : VStack([
                        ScoreSummary(data.object('summary')),
                        if (data.str('feedback_text').isNotEmpty)
                          ClassTile(
                            'Nhận xét của giáo viên',
                            detail: data.str('feedback_text'),
                          ),
                        if (data.rows('review_items').isNotEmpty) ...[
                          const SectionTitle('Xem lại đáp án'),
                          for (final row in data.rows('review_items'))
                            ClassTile(
                              "Câu ${row.integer('position')}",
                              extra: QuestionView(
                                row,
                                answer: row.str('selected_choice_id'),
                                keyAnswer: row.str('correct_choice_id'),
                                review: QuestionReview.student,
                              ),
                            ),
                        ],
                      ]),
              ),
            );
          },
        ),
      ],
    ]);
  }
}

class ScoreSummary extends StatelessWidget {
  const ScoreSummary(this.data, {super.key});
  final Data data;
  @override
  Widget build(BuildContext context) {
    final score = data['score_percent'];
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFE6F7F1),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(16),
      child: VStack([
        Text(
          score is num ? '$score%' : 'Kết quả',
          style: const TextStyle(
            color: Color(0xFF075B50),
            fontSize: 26,
            height: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (score is num && score.isFinite)
          LinearProgressIndicator(
            value: (score / 100).clamp(0.0, 1.0),
            minHeight: 6,
            borderRadius: BorderRadius.circular(4),
            backgroundColor: const Color(0xFFC2E4D9),
            semanticsLabel: 'Điểm bài làm',
          ),
        Text(
          "${data.integer('correct_count')}/${data.integer('graded_count')} đúng · ${data.integer('wrong_count')} sai · ${data.integer('unanswered_count')} bỏ trống",
        ),
      ], gap: 10),
    );
  }
}

class TeacherAssignment extends StatefulWidget {
  const TeacherAssignment({
    super.key,
    required this.api,
    required this.initial,
    required this.room,
  });
  final ClassroomApi api;
  final Data initial, room;
  @override
  State<TeacherAssignment> createState() => _TeacherAssignmentState();
}

class _TeacherAssignmentState extends State<TeacherAssignment>
    with ClassroomActions<TeacherAssignment> {
  ClassroomApi get api => widget.api;
  String get path => "/assignments/${widget.initial.str('id')}";
  Future<({Data assignment, List<Data> submissions})> fetch() async {
    final base = await api.get(path);
    return (assignment: base, submissions: await api.list('$path/submissions'));
  }

  Future<void> change(String op, VoidCallback reload) async {
    final close = op == 'close';
    final ok = await confirmClassAction(
      context,
      title: close ? 'Đóng bài sớm?' : 'Công bố kết quả?',
      description: close
          ? 'Học sinh chưa nộp sẽ không thể nộp sau khi đóng.'
          : 'Điểm và nhận xét đã lưu sẽ hiển thị cho học sinh đã nộp. Chỉ công bố khi bài đã đóng hoặc hết hạn.',
      action: close ? 'Đóng bài' : 'Công bố',
      danger: close,
    );
    if (!mounted || !ok) return;
    await action(() async {
      await api.post('$path/$op');
      if (mounted) reload();
    });
  }

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: fetch,
    show: (context, record, reload) {
      final row = record.assignment;
      final done = row.str('results_published_at').isNotEmpty;
      final submitted = record.submissions
          .where((s) => s.str('submitted_at').isNotEmpty)
          .length;
      return VStack([
        SectionTitle(row.str('title'), large: true),
        Text(
          "${kindLabel(row)} · Hạn ${classDate(context, row.str('due_at'))}",
        ),
        Muted(
          done
              ? "Đã công bố: ${classDate(context, row.str('results_published_at'))}"
              : row.str('closed_at').isNotEmpty
              ? 'Đã đóng bài'
              : 'Chưa công bố kết quả',
        ),
        ActionGroup([
          if (row.str('closed_at').isEmpty && !done)
            RecallButton(
              'Đóng bài sớm',
              outlined: true,
              onPressed: busy ? null : () => change('close', reload),
            ),
          if (!done)
            RecallButton(
              'Công bố kết quả',
              onPressed: busy ? null : () => change('publish-results', reload),
            ),
          RecallButton(
            'Xem phân tích lỗi',
            outlined: true,
            onPressed: busy
                ? null
                : () {
                    openClassPage<void>(
                      context,
                      'Phân tích bài làm',
                      TeacherAnalysisPage(
                        api: api,
                        assignment: row,
                        room: widget.room,
                      ),
                    );
                  },
          ),
          RecallButton(
            'Tải lại',
            outlined: true,
            onPressed: busy ? null : reload,
          ),
        ]),
        if (issue != null) InlineError(issue!),
        const SectionTitle('Danh sách bài nộp'),
        if (record.submissions.isNotEmpty)
          VStack([
            Text('$submitted / ${record.submissions.length} đã nộp'),
            LinearProgressIndicator(
              value: submitted / record.submissions.length,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: RecallColors.border,
              semanticsLabel: 'Tiến độ nộp bài',
            ),
          ], gap: 8),
        if (record.submissions.isEmpty)
          const Muted('Chưa có học sinh nhận bài.'),
        for (final s in record.submissions)
          ClassTile(
            s.str('full_name'),
            detail: s.str('submitted_at').isEmpty
                ? assignmentState(s.str('state'))
                : "Đã nộp · ${classDate(context, s.str('submitted_at'))}",
            extra: s.object('summary').isEmpty
                ? null
                : ScoreSummary(s.object('summary')),
            onTap: busy || s.str('submitted_at').isEmpty
                ? null
                : () async {
                    await openClassPage<void>(
                      context,
                      s.str('full_name'),
                      _Submission(
                        api: api,
                        room: widget.room,
                        learner: s,
                        path: "$path/submissions/${s.str('attempt_id')}",
                        published: done,
                      ),
                    );
                    if (mounted) reload();
                  },
          ),
      ]);
    },
  );
}

/// Reuse the teacher's graded snapshot, but without nested links back into the
/// learner report or any grading actions in this historical view.
Future<void> openAssessmentReview(
  BuildContext context, {
  required ClassroomApi api,
  required Data room,
  required Data learner,
  required Data assessment,
}) => openClassPage<void>(
  context,
  assessment.str('title'),
  _Submission(
    api: api,
    room: room,
    learner: learner,
    path:
        "/assignments/${assessment.str('assignment_id')}/submissions/${assessment.str('attempt_id')}",
    assessment: assessment,
  ),
);

class _Submission extends StatefulWidget {
  const _Submission({
    required this.api,
    required this.room,
    required this.learner,
    required this.path,
    this.published = false,
    this.assessment,
  });
  final ClassroomApi api;
  final String path;
  final Data room, learner;
  final bool published;
  final Data? assessment;
  @override
  State<_Submission> createState() => _SubmissionState();
}

class _SubmissionState extends State<_Submission>
    with ClassroomActions<_Submission> {
  Future<void> draft(Data row, VoidCallback reload) async {
    final text = await promptFields(
      context,
      'Nhận xét riêng cho học sinh',
      [
        field(
          'Nhận xét',
          initial: row.str('feedback_text_draft'),
          lines: 5,
          max: 2000,
          required: false,
        ),
      ],
      help:
          'Nhận xét đang là bản nháp. Học sinh chỉ thấy sau khi bạn công bố kết quả.',
      save: 'Lưu nhận xét',
    );
    if (!mounted || text == null) return;
    await action(() async {
      await widget.api.put('${widget.path}/feedback', {
        'feedback_text': text.single,
      });
      if (mounted) reload();
    });
  }

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: () async {
      final row = await widget.api.get(widget.path);
      final expected = widget.assessment;
      if (expected != null &&
          (row.str('id') != expected.str('attempt_id') ||
              row.str('assignment_id') != expected.str('assignment_id') ||
              row.str('status') != 'submitted' ||
              row['items'] is! List ||
              row['answers'] is! List ||
              row.object('summary').isEmpty)) {
        throw const ClassroomFailure(0, 'invalid_response');
      }
      return row;
    },
    show: (context, row, reload) {
      final answers = {
        for (final a in row.rows('answers'))
          a.str('item_id'): a.str('choice_id'),
      };
      return VStack([
        if (widget.assessment != null)
          VStack([
            SectionTitle(widget.learner.str('full_name')),
            Muted(
              "${widget.room.str('name')} · Nộp lúc ${classDate(context, row.str('submitted_at'))}",
            ),
          ], gap: 3),
        ScoreSummary(row.object('summary')),
        if (widget.assessment == null &&
            widget.learner.str('student_id').isNotEmpty)
          RecallButton(
            'Xem kiến thức cần ôn',
            outlined: true,
            leading: const Icon(Icons.insights_outlined, size: 20),
            onPressed: busy
                ? null
                : () => openLearnerInsights(
                    context,
                    api: widget.api,
                    room: widget.room,
                    learner: widget.learner,
                  ),
          ),
        if (widget.assessment == null)
          ClassTile(
            widget.published ? 'Nhận xét đã công bố' : 'Nhận xét nháp',
            detail: row.str('feedback_text_draft', 'Chưa có nhận xét.'),
            extra: widget.published
                ? null
                : RecallButton(
                    'Viết nhận xét',
                    onPressed: busy ? null : () => draft(row, reload),
                  ),
          ),
        if (issue != null) InlineError(issue!),
        if (widget.assessment != null) const SectionTitle('Chi tiết từng câu'),
        for (final item in row.rows('items'))
          ClassTile(
            "Câu ${item.integer('position')}",
            extra: QuestionView(
              item,
              answer: answers[item.str('id')] ?? '',
              keyAnswer: item.str('correct_choice_id'),
              review: QuestionReview.teacher,
            ),
          ),
      ]);
    },
  );
}

class TeacherAnalysisPage extends StatelessWidget {
  const TeacherAnalysisPage({
    super.key,
    required this.api,
    required this.assignment,
    required this.room,
  });
  final ClassroomApi api;
  final Data assignment, room;

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: () => api.get("/assignments/${assignment.str('id')}/analysis"),
    show: (context, data, _) {
      final suggested = Set<String>.from(
        (data['suggested_item_ids'] as List? ?? const []).whereType<String>(),
      );
      final advice = data.object('guidance').str('message');
      final submitted = data.integer('submitted_count');
      return VStack([
        SectionTitle(
          "${data.integer('submitted_count')} / ${data.integer('recipient_count')} đã nộp",
        ),
        if (data['has_data'] != true)
          const Muted('Chưa có bài nộp để phân tích.')
        else ...[
          const SectionTitle('Theo chương'),
          for (final ch in data.rows('chapters'))
            ClassTile(
              ch.str('label'),
              detail:
                  "${ch.integer('opportunity_count')} lượt đối chiếu · ${ch.integer('correct_count')} đúng · ${ch.integer('wrong_count')} sai · ${ch.integer('unanswered_count')} bỏ trống",
            ),
          const SectionTitle('Theo câu hỏi'),
          for (final item in data.rows('items'))
            ClassTile(
              "Câu ${item.integer('position')}",
              detail: [
                "${item.integer('correct_count')} đúng · ${item.integer('wrong_count')} sai · ${item.integer('unanswered_count')} bỏ trống",
                if (suggested.contains(item.str('item_id')))
                  'Nên đưa vào bài ôn',
                if (item.rows('distractors').isNotEmpty)
                  "Lựa chọn sai: ${item.rows('distractors').map((d) => "${d.str('choice_id')} (${d.integer('count')})").join(', ')}",
              ].join('\n'),
            ),
        ],
        Muted(
          advice.isNotEmpty
              ? advice
              : suggested.isNotEmpty
              ? 'Tham khảo các câu được đánh dấu để chọn nội dung ôn.'
              : submitted < 2
              ? 'Cần ít nhất 2 bài nộp để có đề xuất. Bạn vẫn có thể chọn câu theo thống kê trên.'
              : 'Chưa có câu được đề xuất từ dữ liệu hiện tại. Bạn có thể tự chọn câu trong ngân hàng đề.',
        ),
        RecallButton(
          'Soạn bài ôn cho lớp',
          outlined: true,
          onPressed: () {
            openClassPage<bool>(
              context,
              'Giao bài ôn',
              AssignmentBuilder(api: api, room: room, chooseExam: true),
            );
          },
        ),
      ]);
    },
  );
}
