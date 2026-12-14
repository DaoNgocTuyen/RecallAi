import '../models/imported_exam.dart';
import 'exam_import_api.dart';

/// OCR crops are source material; each one gets a separate vector proposal.
Future<void> rebuildExamFigures(
  ImportedExam exam,
  ExamImportApi api, {
  void Function(int completed, int total)? onProgress,
  bool Function()? shouldContinue,
}) async {
  final figures = [
    for (final question in exam.questions)
      for (final block in [
        ...question.blocks,
        for (final choice in question.choices) ...choice.blocks,
      ])
        if (block.type == 'image') (question: question, block: block),
  ];
  for (var i = 0; i < figures.length; i++) {
    if (shouldContinue != null && !shouldContinue()) return;
    onProgress?.call(i, figures.length);
    final figure = figures[i];
    try {
      final result = await api.rebuildGeometry(
        figure.block.data,
        figure.question.blocks.map((b) => b.text).join(' '),
      );
      figure.block.rebuiltSvg = result['svg'] as String;
      figure.block.geometry = Map<String, dynamic>.from(result['spec'] as Map);
      figure.block.geometryWarnings = List<String>.from(
        result['warnings'] as List? ?? [],
      );
      figure.block.geometryError = null;
      figure.block.useRebuilt = false;
    } on ExamImportFailure catch (failure) {
      figure.block.geometryError = failure.message;
    } catch (_) {
      figure.block.geometryError =
          'Chưa dựng được SVG cho hình này. Giữ ảnh gốc để đối chiếu và bấm thử lại.';
    }
  }
  onProgress?.call(figures.length, figures.length);
}
