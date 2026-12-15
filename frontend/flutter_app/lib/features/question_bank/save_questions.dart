import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import '../exam_import/models/imported_exam.dart';
import 'bank_api.dart';

/// OCR can emit empty formulas/tables alongside valid content. Skip only
/// empty blocks, never a choice: renumbering choices could change the key.
ImportedQuestion? _forBank(ImportedQuestion q) {
  List<ExamBlock> content(List<ExamBlock> blocks) => blocks.where((block) {
    return switch (block.type) {
      'text' || 'math' => block.text.trim().isNotEmpty,
      'table' => block.rows.any(
        (row) => row.any((cell) => cell.trim().isNotEmpty),
      ),
      _ => true,
    };
  }).toList();

  final blocks = content(q.blocks);
  final choices = [
    for (final c in q.choices) ImportedChoice(c.id, content(c.blocks)),
  ];
  if (blocks.isEmpty ||
      choices.length < 2 ||
      choices.length > 6 ||
      choices.indexed.any(
        (pair) => pair.$2.id != 'ABCDEF'[pair.$1] || pair.$2.blocks.isEmpty,
      ) ||
      (q.correctChoiceId != null &&
          !choices.any((c) => c.id == q.correctChoiceId))) {
    return null;
  }
  return ImportedQuestion(
    id: q.id,
    number: q.number,
    page: q.page,
    blocks: blocks,
    choices: choices,
    correctChoiceId: q.correctChoiceId,
    answerSource: q.answerSource,
    warnings: q.warnings,
  );
}

String _preview(ImportedQuestion question) {
  final text = question.blocks
      .map(
        (block) => switch (block.type) {
          'image' => block.alt.isEmpty ? 'Hình ảnh' : block.alt,
          'table' => 'Bảng dữ liệu',
          _ => block.text,
        },
      )
      .join(' ')
      .trim();
  return 'Câu ${question.number} · $text';
}

class SaveQuestions extends StatefulWidget {
  const SaveQuestions({
    super.key,
    required this.exam,
    required this.api,
    required this.teacher,
    required this.disabled,
  });
  final ImportedExam exam;
  final BankApi api;
  final bool teacher, disabled;
  @override
  State<SaveQuestions> createState() => _SaveQuestionsState();
}

class _SaveQuestionsState extends State<SaveQuestions> {
  String? result;

  Future<void> choose() async {
    final all = widget.exam.questions;
    final prepared = all.map(_forBank).toList();
    final valid = prepared.whereType<ImportedQuestion>().toList();
    final selected = valid.take(200).toSet();
    var topic = '';
    var saving = false;
    String? error;
    final summary = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Future<void> save() async {
            if (saving || selected.isEmpty) return;
            if (topic.runes.length > 120) {
              update(() => error = 'Chủ đề tối đa 120 ký tự.');
              return;
            }
            update(() {
              saving = true;
              error = null;
            });
            try {
              final counts = await widget.api.save([
                for (final q in selected)
                  (question: q, source: widget.exam.sourceName, topic: topic),
              ]);
              if (ctx.mounted) {
                Navigator.pop(
                  ctx,
                  'Đã lưu ${counts.added} câu · Bỏ qua ${counts.duplicates} câu trùng',
                );
              }
            } on BankFailure catch (e) {
              if (ctx.mounted) {
                update(() {
                  saving = false;
                  error = e.message;
                });
              }
            }
          }

          return PopScope<String>(
            canPop: !saving,
            child: Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 20,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: AbsorbPointer(
                          absorbing: saving,
                          child: SingleChildScrollView(
                            child: VStack([
                              const SectionTitle(
                                'Lưu vào ngân hàng',
                                large: true,
                              ),
                              RecallField(
                                'Chủ đề',
                                hint: 'Không bắt buộc',
                                onChanged: (v) => topic = v.trim(),
                              ),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  'Đã chọn ${selected.length} / ${all.length} câu',
                                ),
                                value: selected.isEmpty
                                    ? false
                                    : selected.length == valid.length
                                    ? true
                                    : null,
                                tristate: true,
                                onChanged: valid.isEmpty
                                    ? null
                                    : (_) => update(() {
                                        if (selected.isEmpty) {
                                          selected.addAll(valid.take(200));
                                        } else {
                                          selected.clear();
                                        }
                                      }),
                              ),
                              if (valid.length > 200)
                                const Muted('Mỗi lần lưu tối đa 200 câu.'),
                              if (valid.length != all.length)
                                const Muted(
                                  'Câu thiếu nội dung hoặc lựa chọn không hợp lệ sẽ không được lưu.',
                                ),
                              for (final (i, q) in prepared.indexed)
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  value: selected.contains(q),
                                  onChanged:
                                      q == null ||
                                          (!selected.contains(q) &&
                                              selected.length >= 200)
                                      ? null
                                      : (v) => update(() {
                                          if (v == true) {
                                            selected.add(q);
                                          } else {
                                            selected.remove(q);
                                          }
                                        }),
                                  title: Text(
                                    q == null
                                        ? 'Câu ${all[i].number} · Không thể lưu'
                                        : _preview(q),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ], gap: 6),
                          ),
                        ),
                      ),
                      if (error != null)
                        Text(
                          error!,
                          style: const TextStyle(color: RecallColors.error),
                        ),
                      const SizedBox(height: 12),
                      ActionGroup([
                        TextButton(
                          onPressed: saving ? null : () => Navigator.pop(ctx),
                          child: const Text('Hủy'),
                        ),
                        RecallButton(
                          saving ? 'Đang lưu…' : 'Lưu đã chọn',
                          onPressed: saving || selected.isEmpty ? null : save,
                        ),
                      ], spacing: 8),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted && summary != null) setState(() => result = summary);
  }

  @override
  Widget build(BuildContext context) => VStack([
    ActionGroup([
      RecallButton(
        'Lưu vào ngân hàng',
        leading: const Icon(Icons.bookmark_add_outlined, size: 18),
        outlined: true,
        onPressed: widget.disabled ? null : choose,
      ),
      TextButton(
        onPressed: () => go(
          context,
          widget.teacher ? '/teacher/questions' : '/student/questions',
        ),
        child: const Text('Mở ngân hàng'),
      ),
    ], spacing: 8),
    if (result != null) Text(result!),
  ], gap: 6);
}
