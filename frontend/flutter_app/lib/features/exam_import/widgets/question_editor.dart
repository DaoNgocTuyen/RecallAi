import 'package:flutter/material.dart';
import '../../../widgets/recall_widgets.dart';
import '../models/imported_exam.dart';

Future<bool> editImportedQuestion(
  BuildContext context,
  ImportedQuestion question,
) async {
  // Work on a copy; cancelling must not change the question or answer key.
  final copy = ImportedQuestion.fromJson(question.toJson());
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: VStack([
              SectionTitle('Sửa câu ${question.number}', large: true),
              const Muted(
                'Kiểm tra với đề gốc. Hình trích xuất được giữ nguyên.',
              ),
              ..._fields(copy.blocks, 'Nội dung câu hỏi'),
              for (final choice in copy.choices) ...[
                SectionTitle('Lựa chọn ${choice.id}'),
                ..._fields(choice.blocks, 'Nội dung'),
              ],
              DropdownButtonFormField<String>(
                initialValue: copy.correctChoiceId ?? '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Đáp án đúng'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Chưa xác định'),
                  ),
                  for (final c in copy.choices)
                    DropdownMenuItem(value: c.id, child: Text(c.id)),
                ],
                onChanged: (value) => refresh(
                  () => copy.correctChoiceId = value == '' ? null : value,
                ),
              ),
              ActionGroup([
                RecallButton(
                  'Lưu và xác nhận câu',
                  onPressed: () {
                    bool valid(List<ExamBlock> blocks) =>
                        blocks.isNotEmpty &&
                        blocks.every(
                          (b) =>
                              b.type == 'image' ||
                              b.type == 'table' &&
                                  b.rows.any(
                                    (r) => r.any((c) => c.trim().isNotEmpty),
                                  ) ||
                              (b.type == 'text' || b.type == 'math') &&
                                  b.text.trim().isNotEmpty,
                        );
                    if (!valid(copy.blocks) ||
                        copy.choices.any((c) => !valid(c.blocks))) {
                      feedback(
                        context,
                        'Nội dung câu hỏi và các lựa chọn không được trống.',
                      );
                      return;
                    }
                    Navigator.pop(context, true);
                  },
                ),
                RecallButton(
                  'Hủy',
                  outlined: true,
                  onPressed: () => Navigator.pop(context, false),
                ),
              ]),
            ], gap: 20),
          ),
        ),
      ),
    ),
  );
  if (accepted != true) return false;
  question.blocks
    ..clear()
    ..addAll(copy.blocks);
  question.choices
    ..clear()
    ..addAll(copy.choices);
  if (question.correctChoiceId != copy.correctChoiceId) {
    question.answerSource = copy.correctChoiceId == null
        ? 'none'
        : 'user_confirmed';
  }
  question.correctChoiceId = copy.correctChoiceId;
  question.reviewed = true;
  return true;
}

List<Widget> _fields(List<ExamBlock> blocks, String label) => [
  for (var i = 0; i < blocks.length; i++)
    if (blocks[i].type == 'text' || blocks[i].type == 'math')
      RecallField(
        blocks[i].type == 'math' ? '$label · LaTeX' : label,
        initial: blocks[i].text,
        lines: 3,
        onChanged: (v) => blocks[i].text = v,
      )
    else if (blocks[i].type == 'table')
      RecallField(
        '$label · Bảng (các ô cách nhau bằng |, mỗi dòng là một hàng)',
        initial: blocks[i].rows.map((r) => r.join(' | ')).join('\n'),
        lines: 5,
        onChanged: (v) => blocks[i].rows = v
            .split('\n')
            .map((r) => r.split('|').map((c) => c.trim()).toList())
            .toList(),
      )
    else
      const Muted('Hình gốc đã trích xuất · Không thay đổi khi sửa chữ.'),
];
