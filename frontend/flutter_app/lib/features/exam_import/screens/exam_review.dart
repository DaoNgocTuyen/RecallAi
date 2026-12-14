import 'package:flutter/material.dart';
import '../../../design/recall_theme.dart';
import '../../../widgets/recall_widgets.dart';
import '../models/imported_exam.dart';
import '../services/exam_import_api.dart';
import '../widgets/imported_question_preview.dart';

enum _ExamAction { importAgain, showJson }

class ExamReview extends StatelessWidget {
  const ExamReview({
    super.key,
    required this.exam,
    required this.onStart,
    required this.onReset,
    required this.onJson,
    required this.showGeometryTools,
    required this.buildingGeometry,
    required this.onBuildGeometry,
    required this.api,
  });

  final ImportedExam exam;
  final ExamImportApi api;
  final VoidCallback onStart, onReset, onJson;
  final VoidCallback? onBuildGeometry;
  final bool showGeometryTools, buildingGeometry;

  @override
  Widget build(BuildContext context) {
    final questions = exam.questions;
    final keyed = questions
        .where((question) => question.correctChoiceId != null)
        .length;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: VStack([
          RecallCard(
            minHeight: 0,
            padding: 16,
            color: RecallColors.mint,
            child: VStack([
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: VStack([
                      SectionTitle(exam.title, large: true),
                      Muted(
                        '${questions.length} câu nhận diện · $keyed câu có đáp án',
                      ),
                    ], gap: 4),
                  ),
                  const SizedBox(width: 8),
                  PopupMenuButton<_ExamAction>(
                    tooltip: 'Tùy chọn đề',
                    onSelected: (action) => switch (action) {
                      _ExamAction.importAgain => onReset(),
                      _ExamAction.showJson => onJson(),
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: _ExamAction.importAgain,
                        child: Text('Nhập đề khác'),
                      ),
                      PopupMenuItem(
                        value: _ExamAction.showJson,
                        child: Text('Xem JSON'),
                      ),
                    ],
                  ),
                ],
              ),
              LayoutBuilder(
                builder: (context, constraints) => ActionGroup([
                  RecallButton(
                    'Bắt đầu làm ${questions.length} câu',
                    leading: const Icon(Icons.play_arrow_rounded, size: 20),
                    fullWidth: constraints.maxWidth < 420,
                    onPressed: questions.isEmpty ? null : onStart,
                  ),
                  if (onBuildGeometry != null)
                    TextButton.icon(
                      icon: const Icon(Icons.polyline_outlined, size: 18),
                      label: Text(
                        buildingGeometry
                            ? 'Đang dựng SVG…'
                            : 'Dựng SVG cho hình',
                      ),
                      onPressed: buildingGeometry ? null : onBuildGeometry,
                    ),
                ], spacing: 8),
              ),
              if (buildingGeometry) const LinearProgressIndicator(),
            ], gap: 12),
          ),
          if (questions.isEmpty)
            const Muted('Tệp này chưa có câu hỏi để làm bài.')
          else if (keyed < questions.length)
            const Muted('Câu chưa có đáp án vẫn làm được nhưng không tính điểm.'),
          for (final warning in exam.warnings)
            Text(warning, style: Theme.of(context).textTheme.bodySmall),
          for (final question in questions)
            ImportedQuestionPreview(
              question: question,
              showGeometryTools: showGeometryTools,
              api: api,
            ),
        ], gap: 12),
      ),
    );
  }
}
