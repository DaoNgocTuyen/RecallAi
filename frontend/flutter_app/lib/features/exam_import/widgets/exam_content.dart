import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../design/recall_theme.dart';
import '../models/imported_exam.dart';
import '../services/exam_import_api.dart';
import 'geometry_review.dart';

/// One renderer shared by review, answering and results. Choices use it too.
class ExamContent extends StatelessWidget {
  const ExamContent(
    this.blocks, {
    super.key,
    this.reviewGeometry = false,
    this.onGeometryChanged,
    this.questionContext = '',
    this.api = const ExamImportApi(),
  });
  final List<ExamBlock> blocks;
  final bool reviewGeometry;
  final VoidCallback? onGeometryChanged;
  final String questionContext;
  final ExamImportApi api;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final block in blocks)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: switch (block.type) {
            'math' => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _math(block.text, display: true),
            ),
            'image' =>
              reviewGeometry
                  ? GeometryReview(
                      block: block,
                      original: _image(block),
                      questionContext: questionContext,
                      onChanged: onGeometryChanged ?? () {},
                      api: api,
                    )
                  : block.useRebuilt && block.rebuiltSvg.isNotEmpty
                  ? SvgPicture.string(
                      block.rebuiltSvg,
                      height: 400,
                      fit: BoxFit.contain,
                      semanticsLabel: 'Hình học đã dựng lại',
                    )
                  : _image(block),
            'table' => _table(block),
            _ => ExamRichText(block.text),
          },
        ),
    ],
  );
  Widget _image(ExamBlock block) {
    try {
      final uri = UriData.parse(block.data);
      return Image.memory(
        uri.contentAsBytes(),
        semanticLabel: block.alt,
        fit: BoxFit.contain,
        height: null,
        errorBuilder: (_, _, _) =>
            const Text('Không tải được hình. Đối chiếu đề gốc.'),
      );
    } catch (_) {
      return const Text('Hình chưa hợp lệ. Đối chiếu đề gốc.');
    }
  }

  Widget _table(ExamBlock block) {
    if (block.rows.isEmpty) return const SizedBox.shrink();
    final width = block.rows
        .map((r) => r.length)
        .fold<int>(0, (a, b) => a > b ? a : b);
    if (width == 0) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: RecallColors.border),
        children: [
          for (var r = 0; r < block.rows.length; r++)
            TableRow(
              decoration: BoxDecoration(
                color: r == 0 ? RecallColors.mint : Colors.white,
              ),
              children: [
                for (var c = 0; c < width; c++)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 80,
                      maxWidth: 240,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: ExamRichText(
                        c < block.rows[r].length ? block.rows[r][c] : '',
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

Widget _math(String source, {bool display = false}) => Math.tex(
  source,
  mathStyle: display ? MathStyle.display : MathStyle.text,
  textStyle: const TextStyle(fontSize: 17, color: RecallColors.ink),
  onErrorFallback: (_) =>
      Text(source, style: const TextStyle(color: RecallColors.error)),
);

class ExamRichText extends StatelessWidget {
  const ExamRichText(this.text, {super.key});
  final String text;
  static final _formula = RegExp(r'\$([^\$\n]+)\$|\\\((.*?)\\\)', dotAll: true);
  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _formula.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: _math(match.group(1) ?? match.group(2) ?? ''),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(
      TextSpan(children: spans),
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.65),
    );
  }
}
