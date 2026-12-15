import 'dart:async';
import 'package:flutter/material.dart';
import '../../widgets/recall_widgets.dart';
import '../../design/recall_theme.dart';
import '../exam_import/models/imported_exam.dart';
import '../exam_import/screens/imported_exam_attempt.dart';
import '../exam_import/widgets/exam_content.dart';
import 'bank_api.dart';
import 'bank_editor.dart';

class QuestionBankScreen extends StatefulWidget {
  const QuestionBankScreen({
    super.key,
    required this.api,
    required this.teacher,
  });
  final BankApi api;
  final bool teacher;
  @override
  State<QuestionBankScreen> createState() => _QuestionBankState();
}

class _QuestionBankState extends State<QuestionBankScreen> {
  final selected = <String>{};
  List<BankSummary> items = [];
  int total = 0, version = 0;
  String query = '';
  bool? answered;
  bool loading = true, busy = false;
  String? error;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    debounce?.cancel();
    final ticket = ++version;
    if (query.runes.length > 200) {
      setState(() {
        loading = false;
        items = [];
        error = 'Từ khóa tìm kiếm tối đa 200 ký tự.';
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
      if (!more) items = [];
    });
    try {
      final page = await widget.api.list(query, answered, items.length);
      if (!mounted || ticket != version) return;
      setState(() {
        items = [...items, ...page.items];
        total = page.total;
      });
    } on BankFailure catch (e) {
      if (mounted && ticket == version) setState(() => error = e.message);
    } finally {
      if (mounted && ticket == version) setState(() => loading = false);
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on BankFailure catch (e) {
      if (mounted) feedback(context, e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([String? id]) => run(() async {
    final entry = id == null ? null : await widget.api.get(id);
    if (!mounted) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BankEditor(api: widget.api, entry: entry),
      ),
    );
    if (mounted && saved == true) {
      feedback(context, 'Đã lưu câu hỏi.');
      await load();
    }
  });

  Future<void> remove(BankSummary row) async {
    final confirmed = await recallDialog<bool>(
      context,
      'Xóa câu hỏi?',
      Text(row.preview),
      actions: [
        RecallButton(
          'Hủy',
          outlined: true,
          onPressed: () => Navigator.pop(context, false),
        ),
        RecallButton(
          'Xóa câu hỏi',
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );
    if (!mounted || confirmed != true) return;
    await run(() async {
      await widget.api.remove(row.id);
      if (!mounted) return;
      selected.remove(row.id);
      await load();
    });
  }

  Future<void> practice() => run(() async {
    final questions = <ImportedQuestion>[];
    for (final id in selected.toList()) {
      final entry = await widget.api.get(id);
      if (!mounted) return;
      questions.add(
        ImportedQuestion.fromJson({
          ...entry.question.toJson(),
          'number': questions.length + 1,
        }),
      );
    }
    if (!mounted || questions.isEmpty) return;
    final exam = ImportedExam(
      title: 'Luyện tập từ ngân hàng',
      sourceName: 'Ngân hàng câu hỏi',
      questions: questions,
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (ctx) => ImportedExamAttempt(
          exam: exam,
          fromBank: true,
          onBack: () => Navigator.pop(ctx),
        ),
      ),
    );
  });

  Future<void> preview(String id) => run(() async {
    final entry = await widget.api.get(id);
    if (!mounted) return;
    final q = entry.question;
    // Release the loading indicator as soon as the preview is ready.
    unawaited(
      recallDialog<void>(
        context,
        'Chi tiết câu hỏi',
        VStack([
          Muted(
            [entry.topic, entry.source].where((s) => s.isNotEmpty).join(' · '),
          ),
          ExamContent(q.blocks),
          for (final c in q.choices)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${c.id}.  ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Expanded(child: ExamContent(c.blocks)),
              ],
            ),
          Text(
            q.correctChoiceId == null
                ? 'Chưa có đáp án'
                : 'Đáp án đúng: ${q.correctChoiceId}',
          ),
          for (final w in q.warnings) Muted(w),
        ]),
        actions: [
          RecallButton('Đóng', onPressed: () => Navigator.pop(context)),
        ],
      ),
    );
  });

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Ngân hàng câu hỏi',
    teacher: widget.teacher,
    active: 2,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: VStack([
          ActionGroup([
            RecallButton(
              'Thêm câu hỏi',
              leading: const Icon(Icons.add, size: 18),
              onPressed: busy ? null : () => edit(),
            ),
            RecallButton(
              'Nhập đề từ PDF / ảnh',
              outlined: true,
              onPressed: busy
                  ? null
                  : () async {
                      await Navigator.pushNamed(context, '/exam-import');
                      if (mounted) await load();
                    },
            ),
          ], spacing: 10),
          RecallField(
            'Tìm câu hỏi',
            hint: 'Nội dung, chủ đề hoặc tên tệp',
            prefix: const Icon(Icons.search),
            onChanged: (value) {
              query = value.trim();
              setState(() {
                version++;
                loading = true;
                error = null;
                items = [];
              });
              debounce?.cancel();
              debounce = Timer(const Duration(milliseconds: 300), () => load());
            },
          ),
          ActionGroup([
            for (final option in const <bool?, String>{
              null: 'Tất cả',
              true: 'Có đáp án',
              false: 'Chưa có đáp án',
            }.entries)
              ChoiceChip(
                label: Text(option.value),
                selected: answered == option.key,
                onSelected: (_) {
                  answered = option.key;
                  load();
                },
              ),
          ], spacing: 8),
          if (selected.isNotEmpty)
            ActionGroup([
              RecallButton(
                'Luyện tập ${selected.length} câu',
                onPressed: busy ? null : practice,
              ),
              TextButton(
                onPressed: busy ? null : () => setState(selected.clear),
                child: const Text('Bỏ chọn tất cả'),
              ),
            ]),
          if (busy || loading) const LinearProgressIndicator(),
          if (error != null)
            VStack([
              Text(error!, style: const TextStyle(color: RecallColors.error)),
              if (query.runes.length <= 200)
                RecallButton(
                  'Thử lại',
                  outlined: true,
                  onPressed: () => load(),
                ),
            ])
          else if (!loading && items.isEmpty)
            Muted(
              query.isEmpty && answered == null
                  ? 'Chưa có câu hỏi. Hãy thêm câu đầu tiên hoặc nhập đề có sẵn.'
                  : 'Không tìm thấy câu phù hợp. Thử từ khóa hoặc bộ lọc khác.',
            )
          else if (items.isNotEmpty)
            Muted('${items.length} / $total câu hỏi'),
          for (final row in items)
            RecallCard(
              minHeight: 0,
              padding: 12,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    semanticLabel: 'Chọn ${row.preview}',
                    value: selected.contains(row.id),
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            if (v == true) {
                              selected.add(row.id);
                            } else {
                              selected.remove(row.id);
                            }
                          }),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: busy ? null : () => preview(row.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: VStack([
                          Text(
                            row.preview,
                            style: Theme.of(context).textTheme.titleMedium,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Muted(
                            [
                              row.topic,
                              row.source,
                              row.answered ? 'Có đáp án' : 'Chưa có đáp án',
                            ].where((s) => s.isNotEmpty).join(' · '),
                            small: true,
                          ),
                        ], gap: 6),
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    enabled: !busy,
                    tooltip: 'Tùy chọn câu hỏi',
                    onSelected: (v) {
                      if (v == 'edit') {
                        edit(row.id);
                      } else {
                        remove(row);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Sửa')),
                      PopupMenuItem(value: 'remove', child: Text('Xóa')),
                    ],
                  ),
                ],
              ),
            ),
          if (!loading && items.length < total && error == null)
            RecallButton(
              'Xem thêm',
              outlined: true,
              onPressed: () => load(more: true),
            ),
        ], gap: 14),
      ),
    ),
  );
}
