import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import 'assignment_screen.dart';
import 'classroom_api.dart';
import 'report_widgets.dart';
import 'classroom_overview.dart';
import 'classroom_widgets.dart';

Future<void> openLearnerInsights(
  BuildContext context, {
  required ClassroomApi api,
  required Data room,
  required Data learner,
}) => openClassPage<void>(
  context,
  'Chi tiết học sinh',
  LearnerInsights(api: api, room: room, learner: learner),
  maxWidth: 1120,
);

/// Opened only by the teacher roster and grading views. A local report must
/// never spend API quota or transmit content to a provider on navigation.
class LearnerInsights extends StatefulWidget {
  const LearnerInsights({
    super.key,
    required this.api,
    required this.room,
    required this.learner,
  });
  final ClassroomApi api;
  final Data room, learner;

  @override
  State<LearnerInsights> createState() => _LearnerInsightsState();
}

class _LearnerInsightsState extends State<LearnerInsights> {
  Data? report;
  String? issue;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool useAi = false}) async {
    if (busy) return;
    final student = widget.learner.str('student_id');
    final path =
        "/classrooms/${widget.room.str('id')}/members/$student/learning-insights";
    setState(() {
      busy = true;
      issue = null;
    });
    try {
      final value = useAi
          ? await widget.api.request(
              'POST',
              path,
              body: const {'use_ai': true},
              timeout: const Duration(seconds: 45),
            )
          : await widget.api.get(path);
      if (!mounted) return;
      if (value.str('student_id') != student ||
          value['items'] is! List ||
          value['history'] is! List ||
          value['correct_count'] is! int ||
          value['unanswered_count'] is! int ||
          value.rows('history').length != value.integer('submission_count') ||
          value
              .rows('history')
              .any(
                (test) =>
                    test.str('assignment_id').isEmpty ||
                    test.str('attempt_id').isEmpty,
              ) ||
          value['submission_count'] is! int ||
          value['wrong_count'] is! int ||
          value['graded_count'] is! int ||
          !{'local', 'groq'}.contains(value.str('source'))) {
        throw const ClassroomFailure(0, 'invalid_response');
      }
      setState(() => report = value);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        if (error is ClassroomFailure &&
            const {401, 403, 404}.contains(error.status)) {
          report = null;
        }
        issue = errorMessage(error);
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _confirmAi() async {
    if (busy) return;
    final agreed = await confirmClassAction(
      context,
      title: 'Phân tích với Groq?',
      description:
          'Groq sẽ nhận trích đoạn câu sai, lựa chọn của học sinh và đáp án đúng cho tối đa 6 chủ đề. RecallAI không gửi tên, email hay mã tài khoản. Hãy kiểm tra nội dung đề không chứa dữ liệu riêng tư.',
      action: 'Đồng ý phân tích',
    );
    if (mounted && agreed) await _load(useAi: true);
  }

  @override
  Widget build(BuildContext context) {
    final data = report;
    if (data == null) {
      return busy
          ? const LinearProgressIndicator(semanticsLabel: 'Đang tải bài làm')
          : VStack([
              InlineError(issue ?? 'Không tải được bài làm.'),
              RecallButton('Thử lại', onPressed: _load),
            ]);
    }
    final items = data.rows('items');
    final history = data.rows('history');
    final wrong = data.integer('wrong_count');
    final ai = data.str('source') == 'groq';
    final message = switch (data.str('ai_status')) {
      'limited' =>
        'Groq đang giới hạn lượt. Bạn vẫn xem được gợi ý từ bài làm.',
      'unavailable' =>
        'Chưa có gợi ý từ Groq. Bạn vẫn xem được gợi ý từ bài làm.',
      _ => null,
    };
    return VStack([
      ReportBanner(
        widget.learner.str('full_name'),
        subtitle: "${widget.room.str('name')} · ${history.length} bài đã nộp",
        onRefresh: busy ? null : _load,
        body: history.isEmpty
            ? const Text(
                'Chưa có điểm trung bình',
                style: TextStyle(color: reportMint),
              )
            : _Results(data),
      ),
      if (issue != null) InlineError(issue!),
      if (busy)
        const LinearProgressIndicator(semanticsLabel: 'Đang phân tích bài làm'),
      if (history.isEmpty)
        const ClassroomEmpty(
          'Chưa có bài nộp',
          'Khi học sinh nộp bài, bạn sẽ xem được kết quả tại đây.',
          Icons.fact_check_outlined,
        )
      else
        ReportColumns(
          RecallCard(
            minHeight: 0,
            padding: 16,
            child: VStack([
              const SectionTitle('Đánh giá tổng quan'),
              if (items.isEmpty || wrong == 0)
                ClassroomEmpty(
                  wrong == 0
                      ? 'Chưa ghi nhận câu sai'
                      : 'Chưa đủ dữ liệu phân tích',
                  data.integer('unanswered_count') > 0
                      ? 'Câu bỏ trống không tính là câu sai. Hãy kiểm tra thêm trước khi kết luận.'
                      : 'Chưa có nội dung cần ôn từ những bài đã chấm.',
                  Icons.fact_check_outlined,
                )
              else ...[
                if (ai)
                  const Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_outlined,
                        size: 19,
                        color: RecallColors.green,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Muted(
                          'Gợi ý từ Groq. Hãy đối chiếu bài làm trước khi nhận xét.',
                        ),
                      ),
                    ],
                  )
                else if (!busy)
                  RecallButton(
                    'Phân tích với AI',
                    leading: const Icon(Icons.auto_awesome_outlined, size: 19),
                    onPressed: _confirmAi,
                  ),
                if (message != null && !busy) Muted(message),
                _EvaluationTable(items),
              ],
            ], gap: 12),
          ),
          _History(
            history,
            onSelect: (test) => openAssessmentReview(
              context,
              api: widget.api,
              room: widget.room,
              learner: widget.learner,
              assessment: test,
            ),
          ),
        ),
    ], gap: 16);
  }
}

class _Results extends StatelessWidget {
  const _Results(this.report);
  final Data report;

  @override
  Widget build(BuildContext context) {
    final segments = [
      ('đúng', report.integer('correct_count'), const Color(0xFF60E7C3)),
      ('sai', report.integer('wrong_count'), const Color(0xFFFFAD82)),
      ('bỏ trống', report.integer('unanswered_count'), const Color(0xFFB9CDD0)),
    ];
    final summary = VStack([
      Text(
        gradePercent(report['average_score']),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 27,
          fontWeight: FontWeight.w700,
        ),
      ),
      const Text(
        'Điểm trung bình',
        style: TextStyle(color: reportMint, fontSize: 13),
      ),
    ], gap: 1);
    final distribution = VStack([
      Text(
        "${report.integer('graded_count')} câu đã chấm",
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Row(
          children: [
            for (final (_, count, color) in segments)
              if (count > 0)
                Expanded(
                  flex: count,
                  child: Container(height: 8, color: color),
                ),
          ],
        ),
      ),
      Wrap(
        spacing: 18,
        runSpacing: 4,
        children: [
          for (final (label, count, color) in segments)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, color: color, size: 9),
                const SizedBox(width: 6),
                Text(
                  '$count $label',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
        ],
      ),
    ], gap: 9);
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 560
          ? VStack([summary, distribution], gap: 12)
          : Row(
              children: [
                Expanded(flex: 1, child: summary),
                Expanded(flex: 3, child: distribution),
              ],
            ),
    );
  }
}

/// This view intentionally renders concepts only. Question text and choices are
/// loaded exclusively when a specific submission is selected in history.
class _EvaluationTable extends StatelessWidget {
  const _EvaluationTable(this.items);
  final List<Data> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 445;
      Widget cells(Widget a, Widget b) => wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: a),
                const SizedBox(width: 18),
                Expanded(flex: 5, child: b),
              ],
            )
          : VStack([a, b], gap: 8);
      final rows = <Widget>[];
      for (final item in items) {
        final n = item.integer('wrong_count');
        final repeats = item['recurring'] == true && n >= 2;
        final chapter = item.str('chapter');
        final concept = topicName(item);
        rows.add(
          cells(
            VStack([
              Text(
                concept,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              if (chapter.isNotEmpty && chapter != concept)
                Muted(chapter, small: true),
              Text(
                repeats
                    ? 'Lỗi lặp lại · $n câu sai'
                    : 'Dấu hiệu cần kiểm tra · $n câu sai',
                style: const TextStyle(
                  color: reviewInk,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ], gap: 4),
            VStack([
              if (item.str('source') == 'groq' || !wide)
                Text(
                  item.str('source') == 'groq'
                      ? 'Gợi ý ôn tập · AI'
                      : 'Gợi ý ôn tập',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: RecallColors.green,
                    fontSize: 13,
                  ),
                ),
              Text(item.str('suggestion')),
            ], gap: 5),
          ),
        );
      }
      return VStack([
        if (wide)
          cells(
            const Muted('Kiến thức cần ôn', small: true),
            const Muted('Gợi ý ôn tập', small: true),
          ),
        for (final row in rows) ...[
          const Divider(height: 1, color: RecallColors.border),
          row,
        ],
      ], gap: 14);
    },
  );
}

class _History extends StatelessWidget {
  const _History(this.items, {required this.onSelect});
  final List<Data> items;
  final ValueChanged<Data> onSelect;

  @override
  Widget build(BuildContext context) => RecallCard(
    padding: 16,
    minHeight: 0,
    child: VStack([
      CollectionHeading('Lịch sử làm bài', items.length),
      const Muted('Chọn một bài để xem chi tiết từng câu.', small: true),
      for (final row in items) ...[
        const Divider(height: 1, color: RecallColors.border),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onSelect(row),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: VStack([
                    Text(
                      row.str('title'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Muted(
                      "${kindLabel(row)} · ${classDate(context, row.str('submitted_at'))}",
                      small: true,
                    ),
                    Muted(
                      "${row.integer('correct_count')}/${row.integer('graded_count')} đúng",
                      small: true,
                    ),
                  ], gap: 3),
                ),
                const SizedBox(width: 8),
                Text(
                  gradePercent(row['score_percent']),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: reportInk,
                    fontSize: 16,
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: RecallColors.muted,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ],
    ], gap: 12),
  );
}
