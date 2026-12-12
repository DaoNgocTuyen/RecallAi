import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../design/recall_theme.dart';
import '../../../widgets/recall_widgets.dart';
import '../models/imported_exam.dart';
import '../services/exam_import_api.dart';

class GeometryReview extends StatefulWidget {
  const GeometryReview({
    super.key,
    required this.block,
    required this.original,
    required this.questionContext,
    required this.onChanged,
    this.api = const ExamImportApi(),
  });
  final ExamBlock block;
  final Widget original;
  final String questionContext;
  final VoidCallback onChanged;
  final ExamImportApi api;
  @override
  State<GeometryReview> createState() => _GeometryReviewState();
}

class _GeometryReviewState extends State<GeometryReview> {
  bool busy = false;
  String? error;
  Future<void> _rebuild() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      widget.block.geometryError = null;
    });
    try {
      final result = await widget.api.rebuildGeometry(
        widget.block.data,
        widget.questionContext,
      );
      if (!mounted) return;
      _receive(result);
    } on ExamImportFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _receive(Map<String, dynamic> result) {
    widget.block.geometryError = null;
    widget.block.rebuiltSvg = result['svg'] as String;
    widget.block.geometry = Map<String, dynamic>.from(result['spec'] as Map);
    widget.block.geometryWarnings = List<String>.from(
      result['warnings'] as List? ?? [],
    );
    widget.block.useRebuilt =
        false; // A new draft is never silently used in an attempt.
    widget.onChanged();
    setState(() {});
  }

  Future<void> _edit() async {
    var source = const JsonEncoder.withIndent(
      '  ',
    ).convert(widget.block.geometry);
    final edited = await recallDialog<String>(
      context,
      'Sửa dữ liệu hình học',
      VStack([
        const Text(
          'Sửa điểm, đường, ellipse hoặc nhãn. Backend kiểm tra quan hệ rồi vẽ lại SVG; bước này không gọi model AI.',
        ),
        RecallField(
          'Geometry JSON',
          initial: source,
          lines: 16,
          onChanged: (v) => source = v,
        ),
      ]),
      actions: [
        RecallButton(
          'Kiểm tra và vẽ',
          onPressed: () => Navigator.pop(context, source),
        ),
      ],
    );
    if (edited == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final spec = jsonDecode(edited) as Map<String, dynamic>;
      final result = await widget.api.renderGeometry(spec);
      if (mounted) _receive(result);
    } on ExamImportFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'JSON chưa hợp lệ. Kiểm tra dấu ngoặc và các trường dữ liệu.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final hasDraft = block.rebuiltSvg.isNotEmpty;
    return VStack([
      if (hasDraft)
        LayoutBuilder(
          builder: (context, c) {
            final original = VStack([
              const SectionTitle('Ảnh gốc'),
              widget.original,
            ]);
            final rebuilt = VStack([
              const SectionTitle('Hình dựng lại · SVG'),
              SvgPicture.string(
                block.rebuiltSvg,
                width: c.maxWidth < 650 ? c.maxWidth : (c.maxWidth - 24) / 2,
                height: 360,
                fit: BoxFit.contain,
                semanticsLabel: 'Bản dựng hình học cần kiểm tra',
              ),
            ]);
            if (c.maxWidth < 650) return VStack([original, rebuilt], gap: 24);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: original),
                const SizedBox(width: 24),
                Expanded(child: rebuilt),
              ],
            );
          },
        )
      else
        widget.original,
      ActionGroup([
        RecallButton(
          busy
              ? 'Đang dựng hình…'
              : hasDraft
              ? 'Nhận diện lại hình'
              : 'Dựng lại hình bằng AI',
          leading: const Icon(Icons.polyline_outlined, size: 18),
          outlined: true,
          onPressed: busy ? null : _rebuild,
        ),
        if (hasDraft)
          RecallButton(
            'Sửa dữ liệu hình',
            quiet: true,
            onPressed: busy ? null : _edit,
          ),
      ]),
      if (busy) const LinearProgressIndicator(),
      if (error != null || block.geometryError != null)
        Text(
          error ?? block.geometryError!,
          style: const TextStyle(color: RecallColors.error),
        ),
      if (hasDraft) ...[
        for (final warning in block.geometryWarnings)
          Muted(warning, small: true),
        ActionGroup([
          FilterChip(
            label: const Text('Đã đối chiếu · Dùng SVG trong bài làm'),
            selected: block.useRebuilt,
            onSelected: busy
                ? null
                : (v) {
                    setState(() => block.useRebuilt = v);
                    widget.onChanged();
                  },
          ),
          if (block.useRebuilt)
            TextButton(
              onPressed: () {
                setState(() => block.useRebuilt = false);
                widget.onChanged();
              },
              child: const Text('Quay về ảnh gốc'),
            ),
        ]),
        Muted(
          block.useRebuilt
              ? 'Bài làm sẽ dùng hình vector đã xác nhận.'
              : 'Chưa xác nhận SVG; bài làm vẫn dùng ảnh gốc.',
          small: true,
        ),
      ] else
        const Muted(
          'Gửi riêng hình này và nội dung câu hỏi tới model Vision để dựng lại điểm, đường và nhãn. Ảnh gốc luôn được giữ.',
          small: true,
        ),
    ], gap: 12);
  }
}
