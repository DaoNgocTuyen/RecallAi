import 'package:flutter/material.dart';
import '../../widgets/recall_widgets.dart';
import 'classroom_api.dart';

const reportInk = Color(0xFF113C3A);
const reportMint = Color(0xFFBCF7E6);
const reviewInk = Color(0xFF8C4F16);

/// A missing grade and a recorded zero must never be interchangeable.
String gradePercent(Object? score) {
  if (score is! num || !score.isFinite || score < 0 || score > 100) {
    return '—';
  }
  final value = score
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceFirst('.', ',');
  return '$value%';
}

String topicName(Data row) => row.str('concept').isNotEmpty
    ? row.str('concept')
    : row.str('chapter', 'Chưa phân loại');

/// Align the two panels at the top without stretching a short history
/// to the full height of a long evaluation table.
class ReportColumns extends StatelessWidget {
  const ReportColumns(
    this.main,
    this.side, {
    super.key,
    this.sideFirstOnPhone = false,
  });
  final Widget main, side;
  final bool sideFirstOnPhone;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => bounds.maxWidth >= 880
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 61, child: main),
              const SizedBox(width: 18),
              Expanded(flex: 39, child: side),
            ],
          )
        : VStack(sideFirstOnPhone ? [side, main] : [main, side]),
  );
}

class ReportBanner extends StatelessWidget {
  const ReportBanner(
    this.title, {
    super.key,
    this.subtitle,
    required this.onRefresh,
    required this.body,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onRefresh;
  final Widget body;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
    decoration: BoxDecoration(
      color: reportInk,
      borderRadius: BorderRadius.circular(18),
    ),
    child: VStack([
      Row(
        children: [
          Expanded(
            child: VStack([
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
              if (subtitle != null)
                Text(subtitle!, style: const TextStyle(color: reportMint)),
            ], gap: 3),
          ),
          IconButton(
            tooltip: 'Tải lại bài làm',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
      ),
      const Divider(height: 1, color: Color(0xFF3A615D)),
      body,
    ], gap: 12),
  );
}
