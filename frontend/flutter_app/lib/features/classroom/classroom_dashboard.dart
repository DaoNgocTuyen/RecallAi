import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import 'classroom_api.dart';
import 'classroom_overview.dart';
import 'classroom_widgets.dart';
import 'learner_insights.dart';
import 'report_widgets.dart';

/// One teacher-scoped request for all active learners, not one per student.
class ClassroomDashboard extends StatelessWidget {
  const ClassroomDashboard({super.key, required this.api, required this.room});
  final ClassroomApi api;
  final Data room;

  Future<Data> fetch() async {
    final result = await api.get("/classrooms/${room.str('id')}/dashboard");
    if (result['enrolled_count'] is! int ||
        result['graded_student_count'] is! int ||
        result['submission_count'] is! int ||
        result['items'] is! List ||
        result['topics'] is! List ||
        result.rows('items').length != result.integer('enrolled_count') ||
        result.rows('items').any((e) => e.str('student_id').isEmpty)) {
      throw const ClassroomFailure(0, 'invalid_response');
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: fetch,
    show: (context, data, reload) {
      final roster = data.rows('items');
      final graded = data.integer('graded_student_count');
      final submissions = data.integer('submission_count');
      final topics = data.rows('topics');
      return VStack([
        ReportBanner(
          'Chất lượng học tập',
          onRefresh: reload,
          body: LayoutBuilder(
            builder: (context, box) {
              final metrics = [
                (
                  'Học sinh đã có điểm',
                  '$graded / ${roster.length}',
                  Icons.groups_2_outlined,
                ),
                ('Bài đã chấm', '$submissions', Icons.fact_check_outlined),
                (
                  'Điểm TB các bài đã chấm',
                  gradePercent(data['average_score']),
                  Icons.insights_rounded,
                ),
              ];
              if (box.maxWidth < 580) {
                return VStack([
                  for (final (label, value, _) in metrics)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            style: const TextStyle(color: reportMint),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(value, style: _stat),
                      ],
                    ),
                ], gap: 8);
              }
              return Row(
                children: [
                  for (final (label, value, icon) in metrics)
                    Expanded(
                      child: Row(
                        children: [
                          Icon(icon, size: 27, color: reportMint),
                          const SizedBox(width: 14),
                          Expanded(
                            child: VStack([
                              Text(value, style: _stat.copyWith(fontSize: 25)),
                              Text(
                                label,
                                style: const TextStyle(
                                  color: reportMint,
                                  fontSize: 13,
                                ),
                              ),
                            ], gap: 3),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (roster.isEmpty)
          const ClassroomEmpty(
            'Chưa có học sinh trong lớp',
            'Mời học sinh bằng Gmail. Khi các em tham gia, bạn có thể theo dõi kết quả tại đây.',
            Icons.group_add_outlined,
          )
        else
          ReportColumns(
            _Roster(
              rows: roster,
              onTap: (row) => openLearnerInsights(
                context,
                api: api,
                room: room,
                learner: row,
              ),
            ),
            _ClassTopics(topics, graded: graded),
            sideFirstOnPhone: roster.length > 6,
          ),
      ]);
    },
  );
}

const _stat = TextStyle(
  fontSize: 17,
  color: Colors.white,
  fontWeight: FontWeight.w700,
  height: 1.3,
);
const _bold = TextStyle(fontWeight: FontWeight.w600);

class _Roster extends StatefulWidget {
  const _Roster({required this.rows, required this.onTap});
  final List<Data> rows;
  final ValueChanged<Data> onTap;
  @override
  State<_Roster> createState() => _RosterState();
}

class _RosterState extends State<_Roster> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows
        .where((r) => r.str('full_name').toLowerCase().contains(query))
        .toList();
    return RecallCard(
      minHeight: 0,
      padding: 16,
      child: VStack([
        CollectionHeading('Kết quả từng học sinh', widget.rows.length),
        if (widget.rows.length > 6)
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Tìm theo tên học sinh',
              isDense: true,
            ),
            onChanged: (text) =>
                setState(() => query = text.toLowerCase().trim()),
          ),
        if (rows.isEmpty) const Muted('Không tìm thấy học sinh phù hợp.'),
        LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 460;
            return VStack([
              if (wide)
                const Row(
                  children: [
                    Expanded(child: Muted('Học sinh', small: true)),
                    SizedBox(width: 84, child: Muted('Bài chấm', small: true)),
                    SizedBox(
                      width: 130,
                      child: Muted('Điểm trung bình', small: true),
                    ),
                  ],
                ),
              for (final row in rows) ...[
                const Divider(height: 1, color: RecallColors.border),
                _StudentRow(row, wide: wide, onTap: () => widget.onTap(row)),
              ],
            ], gap: 0);
          },
        ),
      ], gap: 12),
    );
  }
}

class _StudentRow extends StatelessWidget {
  const _StudentRow(this.row, {required this.wide, required this.onTap});
  final Data row;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final score = row['average_score'];
    final topics = row.rows('topics');
    final count = row.integer('submission_count');
    final name = row.str('full_name').trim();
    final note = count == 0
        ? 'Chưa có bài chấm'
        : topics.isEmpty
        ? 'Chưa ghi nhận câu sai'
        : 'Ôn: ${topicName(topics.first)}';
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            if (wide) ...[
              CircleAvatar(
                radius: 18,
                backgroundColor: RecallColors.mint,
                child: Text(
                  name.isEmpty
                      ? '?'
                      : name.split(' ').last.characters.first.toUpperCase(),
                  style: const TextStyle(
                    color: RecallColors.green,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: VStack([
                Text(name, style: _bold),
                Muted(
                  !wide && count > 0 ? '$count bài · $note' : note,
                  small: true,
                ),
              ], gap: 3),
            ),
            const SizedBox(width: 10),
            if (wide) SizedBox(width: 84, child: Text('$count')),
            SizedBox(
              width: wide ? 106 : 64,
              child: VStack([
                Text(
                  gradePercent(score),
                  style: _bold.copyWith(
                    color: score == null ? RecallColors.muted : reportInk,
                  ),
                ),
                if (score is num && score.isFinite)
                  LinearProgressIndicator(
                    semanticsLabel: 'Điểm trung bình của $name',
                    value: (score / 100).clamp(0, 1).toDouble(),
                    minHeight: 5,
                    borderRadius: BorderRadius.circular(5),
                    backgroundColor: RecallColors.border,
                  ),
              ], gap: 6),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 24,
              color: RecallColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _ClassTopics extends StatelessWidget {
  const _ClassTopics(this.topics, {required this.graded});
  final List<Data> topics;
  final int graded;

  @override
  Widget build(BuildContext context) => RecallCard(
    minHeight: 0,
    padding: 16,
    child: SizedBox(
      width: double.infinity,
      child: VStack([
        const SectionTitle('Nội dung cần ôn'),
        if (graded == 0)
          const Muted(
            'Chưa có bài được chấm. Điểm trung bình sẽ hiện khi học sinh nộp bài.',
          )
        else if (topics.isEmpty)
          const Muted(
            'Chưa ghi nhận câu trả lời sai. Câu bỏ trống được tính riêng.',
          )
        else ...[
          const Muted(
            'Theo số học sinh trả lời sai trong nhóm đã có điểm.',
            small: true,
          ),
          for (final t in topics) ...[
            const Divider(height: 1, color: RecallColors.border),
            VStack([
              Text(topicName(t), style: _bold),
              LinearProgressIndicator(
                value: (t.integer('student_count') / graded)
                    .clamp(0, 1)
                    .toDouble(),
                minHeight: 6,
                borderRadius: BorderRadius.circular(5),
                color: const Color(0xFFE7A749),
                backgroundColor: const Color(0xFFF7F0E6),
                semanticsLabel: 'Tỉ lệ học sinh trả lời sai',
              ),
              Muted(
                "${t.integer('student_count')}/$graded học sinh · ${t.integer('wrong_count')} lượt sai",
                small: true,
              ),
            ], gap: 6),
          ],
        ],
      ], gap: 12),
    ),
  );
}
