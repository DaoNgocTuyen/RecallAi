import 'package:flutter/material.dart';
import '../../../design/recall_theme.dart';
import '../../../widgets/recall_widgets.dart';
import '../models/imported_exam.dart';
import '../widgets/exam_content.dart';

class ImportedExamAttempt extends StatefulWidget {
  const ImportedExamAttempt({
    super.key,
    required this.exam,
    required this.onBack,
    this.fromBank = false,
  });
  final ImportedExam exam;
  final VoidCallback onBack;
  final bool fromBank;
  @override
  State<ImportedExamAttempt> createState() => _ImportedExamAttemptState();
}

class _ImportedExamAttemptState extends State<ImportedExamAttempt> {
  List<ImportedQuestion> get questions => widget.exam.questions;
  final answers = <String, String>{};
  int index = 0;
  bool submitted = false;
  String get backLabel =>
      widget.fromBank ? 'Về ngân hàng câu hỏi' : 'Về đề đã nhập';
  Future<void> _submit() async {
    final remaining = questions.length - answers.length;
    final confirmed = await recallDialog<bool>(
      context,
      'Nộp bài?',
      Text(
        remaining == 0
            ? 'Bạn đã trả lời tất cả câu hỏi.'
            : 'Còn $remaining câu chưa trả lời.',
      ),
      actions: [
        RecallButton(
          'Xác nhận nộp bài',
          onPressed: () => Navigator.pop(context, true),
        ),
        RecallButton(
          'Làm tiếp',
          outlined: true,
          onPressed: () => Navigator.pop(context, false),
        ),
      ],
    );
    if (confirmed == true && mounted) setState(() => submitted = true);
  }

  Future<void> _leave() async {
    if (submitted) {
      widget.onBack();
      return;
    }
    final confirmed = await recallDialog<bool>(
      context,
      'Dừng lượt làm bài?',
      Text(
        widget.fromBank
            ? 'Câu trả lời của lượt này sẽ bị xóa. Các câu hỏi vẫn còn trong ngân hàng.'
            : 'Câu trả lời của lượt này sẽ bị xóa. Đề đã nhập vẫn được giữ để xem lại.',
      ),
      actions: [
        RecallButton(
          widget.fromBank ? 'Dừng và về ngân hàng' : 'Dừng và xem lại đề',
          onPressed: () => Navigator.pop(context, true),
        ),
        RecallButton(
          'Làm tiếp',
          outlined: true,
          onPressed: () => Navigator.pop(context, false),
        ),
      ],
    );
    if (confirmed == true && mounted) widget.onBack();
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: backLabel,
          onPressed: _leave,
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(widget.exam.title),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: submitted ? _results() : _question(),
          ),
        ),
      ),
    ),
  );
  Widget _question() {
    final q = questions[index];
    return VStack([
      Text(
        'Câu ${index + 1} / ${questions.length} · ${answers.length} câu đã trả lời',
      ),
      LinearProgressIndicator(value: (index + 1) / questions.length),
      ExamContent(q.blocks),
      for (final choice in q.choices)
        Semantics(
          button: true,
          selected: answers[q.id] == choice.id,
          child: InkWell(
            onTap: () => setState(() => answers[q.id] = choice.id),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: answers[q.id] == choice.id
                    ? RecallColors.mint
                    : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: answers[q.id] == choice.id
                      ? RecallColors.green
                      : RecallColors.border,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 36,
                    child: Text(
                      '${choice.id}.',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(child: ExamContent(choice.blocks)),
                ],
              ),
            ),
          ),
        ),
      ActionGroup([
        RecallButton(
          'Câu trước',
          outlined: true,
          onPressed: index == 0 ? null : () => setState(() => index--),
        ),
        if (index + 1 < questions.length)
          RecallButton(
            'Câu tiếp theo',
            onPressed: () => setState(() => index++),
          ),
        RecallButton('Nộp bài', secondary: true, onPressed: _submit),
      ]),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < questions.length; i++)
            OutlinedButton(
              onPressed: () => setState(() => index = i),
              child: Text(
                '${i + 1}${answers.containsKey(questions[i].id) ? ' ✓' : ''}',
              ),
            ),
        ],
      ),
    ], gap: 24);
  }

  Widget _results() {
    final keyed = questions.where((q) => q.correctChoiceId != null).toList();
    final correct = keyed
        .where((q) => answers[q.id] == q.correctChoiceId)
        .length;
    return VStack([
      const SectionTitle('Đã nộp bài', large: true),
      Text(
        keyed.isEmpty
            ? 'Đề chưa có đáp án nên chưa thể chấm điểm.'
            : '$correct / ${keyed.length} câu có đáp án được trả lời đúng.',
      ),
      if (keyed.length != questions.length)
        Text(
          '${questions.length - keyed.length} câu chưa có đáp án, không tính vào kết quả.',
        ),
      for (final q in questions)
        RecallCard(
          child: VStack([
            SectionTitle('Câu ${q.number}'),
            ExamContent(q.blocks),
            Text('Bạn chọn: ${answers[q.id] ?? 'Chưa trả lời'}'),
            Text(
              q.correctChoiceId == null
                  ? 'Chưa có đáp án để đối chiếu.'
                  : 'Đáp án: ${q.correctChoiceId} · ${answers[q.id] == q.correctChoiceId ? 'Đúng' : 'Chưa đúng'}',
            ),
            if (q.correctChoiceId != null)
              ExamContent(
                q.choices.firstWhere((c) => c.id == q.correctChoiceId).blocks,
              ),
          ]),
        ),
      RecallButton(backLabel, onPressed: widget.onBack),
    ], gap: 24);
  }
}
