import 'package:flutter/material.dart';
import '../../widgets/recall_widgets.dart';
import '../../design/recall_theme.dart';
import '../exam_import/models/imported_exam.dart';
import '../exam_import/widgets/exam_content.dart';
import 'bank_api.dart';

class BankEditor extends StatefulWidget {
  const BankEditor({super.key, required this.api, this.entry});
  final BankApi api;
  final BankEntry? entry;
  @override
  State<BankEditor> createState() => _BankEditorState();
}

class _BankEditorState extends State<BankEditor> {
  late final question =
      widget.entry?.question ??
      ImportedQuestion(
        id: '',
        number: 1,
        page: 1,
        blocks: [ExamBlock(type: 'text')],
        choices: [
          for (final id in ['A', 'B', 'C', 'D'])
            ImportedChoice(id, [ExamBlock(type: 'text')]),
        ],
      );
  late String topic = widget.entry?.topic ?? '';
  late String answer = question.correctChoiceId ?? '';
  bool busy = false;
  String? error;

  List<Widget> fields(String label, List<ExamBlock> blocks) => [
    for (final block in blocks)
      if (block.type == 'text' || block.type == 'math')
        RecallField(
          block.type == 'math' ? '$label · LaTeX' : label,
          key: ObjectKey(block),
          initial: block.text,
          lines: label == 'Câu hỏi' ? 3 : 1,
          onChanged: (v) => block.text = v,
        )
      else
        VStack([
          Muted(label),
          ExamContent([block]),
        ], gap: 6),
  ];

  Future<void> save() async {
    if (busy) return;
    if (topic.trim().runes.length > 120 ||
        [...question.blocks, for (final c in question.choices) ...c.blocks].any(
          (b) =>
              (b.type == 'text' || b.type == 'math') && b.text.trim().isEmpty,
        )) {
      setState(
        () =>
            error = 'Điền đủ câu hỏi và các lựa chọn. Chủ đề tối đa 120 ký tự.',
      );
      return;
    }
    final updated = ImportedQuestion(
      id: question.id,
      number: question.number,
      page: question.page,
      blocks: question.blocks,
      choices: question.choices,
      warnings: question.warnings,
      correctChoiceId: answer.isEmpty ? null : answer,
      answerSource: answer.isEmpty
          ? 'none'
          : answer == question.correctChoiceId
          ? question.answerSource
          : 'user_confirmed',
    );
    final entry = (
      source: widget.entry?.source ?? 'Tự soạn',
      topic: topic.trim(),
      question: updated,
    );
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.entry == null) {
        final result = await widget.api.save([entry]);
        if (result.added == 0) {
          throw const BankFailure('Câu hỏi này đã có trong ngân hàng.');
        }
      } else {
        await widget.api.update(entry);
      }
      if (mounted) Navigator.pop(context, true);
    } on BankFailure catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.entry == null ? 'Thêm câu hỏi' : 'Sửa câu hỏi'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: AbsorbPointer(
                absorbing: busy,
                child: VStack([
                  RecallField(
                    'Chủ đề',
                    initial: topic,
                    hint: 'Ví dụ: Hình học',
                    onChanged: (v) => topic = v,
                  ),
                  ...fields('Câu hỏi', question.blocks),
                  for (final choice in question.choices)
                    ...fields('Lựa chọn ${choice.id}', choice.blocks),
                  if (widget.entry == null)
                    ActionGroup([
                      if (question.choices.length < 6)
                        TextButton(
                          onPressed: () => setState(
                            () => question.choices.add(
                              ImportedChoice(
                                'ABCDEF'[question.choices.length],
                                [ExamBlock(type: 'text')],
                              ),
                            ),
                          ),
                          child: const Text('Thêm lựa chọn'),
                        ),
                      if (question.choices.length > 2)
                        TextButton(
                          onPressed: () => setState(() {
                            if (question.choices.removeLast().id == answer) {
                              answer = '';
                            }
                          }),
                          child: const Text('Bỏ lựa chọn cuối'),
                        ),
                    ]),
                  const SectionTitle('Đáp án đúng'),
                  ActionGroup([
                    for (final id in ['', ...question.choices.map((c) => c.id)])
                      ChoiceChip(
                        label: Text(id.isEmpty ? 'Chưa xác định' : id),
                        selected: answer == id,
                        onSelected: (_) => setState(() => answer = id),
                      ),
                  ], spacing: 8),
                  if (error != null)
                    Text(
                      error!,
                      style: const TextStyle(color: RecallColors.error),
                    ),
                  RecallButton(
                    busy ? 'Đang lưu…' : 'Lưu câu hỏi',
                    onPressed: busy ? null : save,
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
