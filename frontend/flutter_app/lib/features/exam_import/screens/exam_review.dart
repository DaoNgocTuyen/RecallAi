import 'package:flutter/material.dart';
import '../../../design/recall_theme.dart';
import '../../../widgets/recall_widgets.dart';
import '../models/imported_exam.dart';
import '../widgets/exam_content.dart';
import '../widgets/question_editor.dart';
import '../services/exam_import_api.dart';

class ExamReview extends StatelessWidget {
  const ExamReview({
    super.key,
    required this.exam,
    required this.onChanged,
    required this.onStart,
    required this.onReset,
    required this.onJson,
    this.api = const ExamImportApi(),
  });
  final ImportedExam exam;
  final ExamImportApi api;
  final VoidCallback onChanged, onStart, onReset, onJson;
  @override
  Widget build(BuildContext context) {
    final selected = exam.questions.where((q) => q.included).toList();
    final reviewed = selected.where((q) => q.reviewed).length;
    final keyed = selected.where((q) => q.correctChoiceId != null).length;
    return VStack([
      ActionGroup([
        Pill('${exam.questions.length} câu nhận diện'),
        Pill('$reviewed / ${selected.length} câu đã kiểm tra'),
        Pill('$keyed câu có đáp án'),
      ]),
      RecallField(
        'Tên đề',
        initial: exam.title,
        onChanged: (v) => exam.title = v,
      ),
      for (final warning in exam.warnings)
        Text(warning, style: Theme.of(context).textTheme.bodySmall),
      const Text(
        'Đối chiếu đề gốc, sửa nội dung nếu cần rồi xác nhận từng câu. '
        'Câu chưa có đáp án vẫn làm được nhưng không tính điểm.',
      ),
      for (final q in exam.questions)
        RecallCard(
          child: VStack([
            Row(
              children: [
                Checkbox(
                  value: q.included,
                  onChanged: (v) {
                    q.included = v ?? false;
                    onChanged();
                  },
                  semanticLabel: 'Đưa câu ${q.number} vào đề',
                ),
                Expanded(
                  child: SectionTitle('Câu ${q.number} · Trang ${q.page}'),
                ),
                Icon(
                  q.reviewed
                      ? Icons.check_circle_outline
                      : Icons.fact_check_outlined,
                  color: q.reviewed ? RecallColors.green : RecallColors.muted,
                ),
              ],
            ),
            ExamContent(
              q.blocks,
              reviewGeometry: true,
              api: api,
              questionContext: q.blocks.map((b) => b.text).join(' '),
              onGeometryChanged: () {
                q.reviewed = false;
                onChanged();
              },
            ),
            for (final choice in q.choices)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 32,
                    child: Text(
                      '${choice.id}.',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    child: ExamContent(
                      choice.blocks,
                      reviewGeometry: true,
                      api: api,
                      questionContext: q.blocks.map((b) => b.text).join(' '),
                      onGeometryChanged: () {
                        q.reviewed = false;
                        onChanged();
                      },
                    ),
                  ),
                ],
              ),
            for (final warning in q.warnings)
              Text(warning, style: const TextStyle(color: RecallColors.error)),
            Text(
              q.correctChoiceId == null
                  ? 'Đáp án: chưa xác định'
                  : 'Đáp án: ${q.correctChoiceId} · Cần đối chiếu với đề gốc',
            ),
            ActionGroup([
              RecallButton(
                'Sửa câu ${q.number}',
                outlined: true,
                onPressed: () async {
                  if (await editImportedQuestion(context, q)) onChanged();
                },
              ),
              FilterChip(
                label: Text(
                  q.reviewed ? 'Đã kiểm tra' : 'Xác nhận đã kiểm tra',
                ),
                selected: q.reviewed,
                onSelected: (v) {
                  q.reviewed = v;
                  onChanged();
                },
              ),
            ]),
          ], gap: 16),
        ),
      ActionGroup([
        RecallButton(
          'Bắt đầu làm ${selected.length} câu',
          onPressed: selected.isNotEmpty && reviewed == selected.length
              ? onStart
              : null,
        ),
        RecallButton('Xem JSON', outlined: true, onPressed: onJson),
        RecallButton('Nhập đề khác', quiet: true, onPressed: onReset),
      ]),
      if (selected.isEmpty)
        const Muted('Chọn ít nhất một câu để làm bài.')
      else if (reviewed != selected.length)
        const Muted('Cần xác nhận tất cả câu được chọn trước khi bắt đầu.'),
    ], gap: 24);
  }
}
