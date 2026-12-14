import 'package:flutter/material.dart';
import '../../../design/recall_theme.dart';
import '../../../widgets/recall_widgets.dart';
import '../models/imported_exam.dart';
import '../services/exam_import_api.dart';
import 'exam_content.dart';

class ImportedQuestionPreview extends StatelessWidget {
  const ImportedQuestionPreview({
    super.key,
    required this.question,
    required this.showGeometryTools,
    required this.api,
  });

  final ImportedQuestion question;
  final bool showGeometryTools;
  final ExamImportApi api;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final questionContext = showGeometryTools
        ? question.blocks.map((block) => block.text).join(' ')
        : '';
    return RecallCard(
      padding: 16,
      minHeight: 0,
      child: VStack([
        Semantics(
          header: true,
          child: Text(
            'Câu ${question.number}',
            style: textTheme.titleMedium?.copyWith(color: RecallColors.green),
          ),
        ),
        ExamContent(
          question.blocks,
          reviewGeometry: showGeometryTools,
          api: api,
          questionContext: questionContext,
        ),
        VStack([
          for (final choice in question.choices)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: RecallColors.background,
                border: Border.all(color: RecallColors.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    constraints: const BoxConstraints(minWidth: 28),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: RecallColors.mint,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      choice.id,
                      style: textTheme.labelLarge?.copyWith(
                        color: RecallColors.green,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ExamContent(
                      choice.blocks,
                      reviewGeometry: showGeometryTools,
                      api: api,
                      questionContext: questionContext,
                    ),
                  ),
                ],
              ),
            ),
        ], gap: 8),
        for (final warning in question.warnings)
          Text(warning, style: textTheme.bodySmall),
      ], gap: 12),
    );
  }
}
