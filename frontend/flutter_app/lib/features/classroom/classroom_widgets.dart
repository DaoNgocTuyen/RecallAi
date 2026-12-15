import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import '../exam_import/models/imported_exam.dart';
import '../exam_import/widgets/exam_content.dart';
import 'classroom_api.dart';

Future<T?> openClassPage<T>(
  BuildContext context,
  String title,
  Widget child, {
  double maxWidth = 900,
}) => Navigator.of(context).push<T>(
  MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      ),
    ),
  ),
);

class LoadPane<T> extends StatefulWidget {
  const LoadPane({super.key, required this.fetch, required this.show});
  final Future<T> Function() fetch;
  final Widget Function(BuildContext, T, VoidCallback) show;

  @override
  State<LoadPane<T>> createState() => _LoadPaneState<T>();
}

class _LoadPaneState<T> extends State<LoadPane<T>> {
  Future<T>? value;
  void reload() {
    if (!mounted) return;
    setState(() {
      // Create the request alongside FutureBuilder so a fast retry failure
      // always has an error listener, even before the next frame.
      value = null;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: value ??= Future<T>.sync(widget.fetch),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: LinearProgressIndicator(semanticsLabel: 'Đang tải'),
        );
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return VStack([
          InlineError(errorMessage(snapshot.error)),
          RecallButton('Thử lại', outlined: true, onPressed: reload),
        ]);
      }
      return widget.show(context, snapshot.data as T, reload);
    },
  );
}

String errorMessage(Object? e) => e is ClassroomFailure
    ? e.message
    : 'Chưa hoàn tất thao tác. Vui lòng thử lại.';

class InlineError extends StatelessWidget {
  const InlineError(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(message, style: const TextStyle(color: RecallColors.error)),
  );
}

class ClassTile extends StatelessWidget {
  const ClassTile(
    this.title, {
    super.key,
    this.detail = '',
    this.onTap,
    this.extra,
  });
  final String title, detail;
  final VoidCallback? onTap;
  final Widget? extra;
  @override
  Widget build(BuildContext context) => RecallCard(
    minHeight: 0,
    padding: 14,
    onTap: onTap,
    child: SizedBox(
      width: double.infinity,
      child: VStack([
        Row(
          children: [
            Expanded(child: SectionTitle(title)),
            if (onTap != null) const Icon(Icons.chevron_right),
          ],
        ),
        if (detail.isNotEmpty) Muted(detail),
        ?extra,
      ], gap: 6),
    ),
  );
}

Future<bool> confirmClassAction(
  BuildContext context, {
  required String title,
  required String description,
  required String action,
  bool danger = false,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          scrollable: true,
          content: Text(description),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy'),
            ),
            RecallButton(
              action,
              danger: danger,
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ) ??
      false;
}

typedef PromptField = ({
  String label,
  String initial,
  int lines,
  int max,
  bool required,
});

Future<List<String>?> promptFields(
  BuildContext context,
  String title,
  List<PromptField> fields, {
  String save = 'Lưu',
  String help = '',
}) => showDialog<List<String>>(
  context: context,
  builder: (_) => _Prompt(title: title, fields: fields, save: save, help: help),
);

class _Prompt extends StatefulWidget {
  const _Prompt({
    required this.title,
    required this.fields,
    required this.save,
    required this.help,
  });
  final String title, save, help;
  final List<PromptField> fields;

  @override
  State<_Prompt> createState() => _PromptState();
}

class _PromptState extends State<_Prompt> {
  final form = GlobalKey<FormState>();
  late final values = [for (final f in widget.fields) f.initial];
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Form(
      key: form,
      child: VStack([
        if (widget.help.isNotEmpty) Muted(widget.help),
        for (final (i, f) in widget.fields.indexed)
          RecallField(
            f.label,
            initial: values[i],
            lines: f.lines,
            onChanged: (value) => values[i] = value,
            validator: (v) {
              final s = v?.trim() ?? '';
              if (f.required && s.isEmpty) {
                return 'Hãy nhập ${f.label.toLowerCase()}.';
              }
              if (s.runes.length > f.max) return 'Tối đa ${f.max} ký tự.';
              return null;
            },
          ),
      ]),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      RecallButton(
        widget.save,
        onPressed: () {
          if (form.currentState?.validate() == true) {
            Navigator.pop(context, values.map((s) => s.trim()).toList());
          }
        },
      ),
    ],
  );
}

PromptField field(
  String label, {
  String initial = '',
  int lines = 1,
  int max = 200,
  bool required = true,
}) => (
  label: label,
  initial: initial,
  lines: lines,
  max: max,
  required: required,
);

String classDate(BuildContext context, String value) {
  final date = DateTime.tryParse(value)?.toLocal();
  if (date == null) return '—';
  final l = MaterialLocalizations.of(context);
  return '${l.formatCompactDate(date)} · ${l.formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: true)}';
}

String assignmentState(String state) => switch (state) {
  'not_open' => 'Chưa mở',
  'available' => 'Có thể làm',
  'in_progress' => 'Đang làm',
  'submitted' => 'Đã nộp · Chờ công bố',
  'released' => 'Đã công bố kết quả',
  'expired' => 'Đã hết hạn',
  _ => 'Chưa nộp',
};

String kindLabel(Data row) =>
    row.str('kind') == 'quiz' ? 'Kiểm tra' : 'Bài tập';

List<ExamBlock> classBlocks(Data item) =>
    item.rows('blocks').map(ExamBlock.fromJson).toList();
List<ImportedChoice> classChoices(Data item) =>
    item.rows('choices').map(ImportedChoice.fromJson).toList();

enum QuestionReview { teacher, student }

class QuestionView extends StatelessWidget {
  const QuestionView(
    this.item, {
    super.key,
    this.answer = '',
    this.keyAnswer = '',
    this.select,
    this.review,
  });
  final Data item;
  final String answer, keyAnswer;
  final ValueChanged<String>? select;
  final QuestionReview? review;
  @override
  Widget build(BuildContext context) => VStack([
    ExamContent(classBlocks(item)),
    for (final choice in classChoices(item))
      Card(
        key: ValueKey('choice-${choice.id}'),
        margin: EdgeInsets.zero,
        color: _choiceColor(context, choice.id),
        child: InkWell(
          onTap: select == null || review != null
              ? null
              : () => select!(choice.id),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 32,
                  child: Text(
                    '${choice.id}.',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: VStack([
                    ExamContent(choice.blocks),
                    if (review != null &&
                        (choice.id == answer || _correct(choice.id)))
                      ActionGroup([
                        if (choice.id == answer)
                          _ReviewMark(
                            review == QuestionReview.teacher
                                ? 'Học sinh chọn'
                                : 'Bạn chọn',
                            icon: _incorrect(choice.id)
                                ? Icons.cancel_outlined
                                : Icons.radio_button_checked,
                            color: _incorrect(choice.id)
                                ? Theme.of(context).colorScheme.onErrorContainer
                                : RecallColors.ink,
                          ),
                        if (_correct(choice.id))
                          const _ReviewMark(
                            'Đáp án đúng',
                            icon: Icons.check_circle_outline,
                            color: RecallColors.green,
                          ),
                      ], spacing: 12),
                  ], gap: 8),
                ),
                if (review == null && choice.id == answer)
                  const Icon(
                    Icons.check_circle_outline,
                    semanticLabel: 'Đã chọn',
                  ),
              ],
            ),
          ),
        ),
      ),
    if (review != null && answer.isEmpty)
      Muted(
        review == QuestionReview.teacher ? 'Học sinh bỏ trống' : 'Bạn bỏ trống',
      ),
  ], gap: 8);

  bool _correct(String id) =>
      review != null && keyAnswer.isNotEmpty && id == keyAnswer;
  bool _incorrect(String id) =>
      review != null && keyAnswer.isNotEmpty && id == answer && id != keyAnswer;

  Color _choiceColor(BuildContext context, String id) {
    if (review == null) return id == answer ? RecallColors.mint : Colors.white;
    if (_correct(id)) return RecallColors.mint;
    if (_incorrect(id)) return Theme.of(context).colorScheme.errorContainer;
    if (id == answer) return Theme.of(context).colorScheme.surfaceContainerHigh;
    return Colors.white;
  }
}

class _ReviewMark extends StatelessWidget {
  const _ReviewMark(this.text, {required this.icon, required this.color});
  final String text;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        ),
      ),
    ],
  );
}

String itemPreview(Data item) => classBlocks(item)
    .map(
      (b) => switch (b.type) {
        'image' => b.alt.isEmpty ? 'Hình ảnh' : b.alt,
        'table' => 'Bảng dữ liệu',
        _ => b.text,
      },
    )
    .where((s) => s.trim().isNotEmpty)
    .join(' ');
