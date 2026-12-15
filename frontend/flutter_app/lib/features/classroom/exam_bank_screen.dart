import 'package:flutter/material.dart';

import '../../widgets/recall_widgets.dart';
import '../exam_import/models/imported_exam.dart';
import '../exam_import/widgets/exam_content.dart';
import 'assignment_screen.dart';
import 'classroom_api.dart';
import 'classroom_screen.dart';
import 'classroom_widgets.dart';

String _labelForChapter(List<Data> chapters, String id) =>
    chapters.where((c) => c.str('id') == id).firstOrNull?.str('name') ??
    'Chưa đặt chương';

Data importedExamItem(ImportedQuestion question, String source) {
  List<Data> blocks(List<ExamBlock> input) => [
    for (final b in input)
      if (switch (b.type) {
        'text' || 'math' => b.text.trim().isNotEmpty,
        'table' => b.rows.any((r) => r.any((c) => c.trim().isNotEmpty)),
        _ => true,
      })
        b.toJson(),
  ];
  return {
    'source_name': source,
    'page': question.page,
    'blocks': blocks(question.blocks),
    'choices': [
      for (final c in question.choices)
        {'id': c.id, 'blocks': blocks(c.blocks)},
    ],
    'correct_choice_id': question.correctChoiceId,
    'answer_source': question.answerSource,
    'warnings': question.warnings,
  };
}

bool canAuthorSave(Data item) {
  final blocks = item.rows('blocks');
  final choices = item.rows('choices');
  bool nonempty(List<Data> xs) =>
      xs.isNotEmpty &&
      xs.every(
        (b) =>
            !['text', 'math'].contains(b.str('type')) ||
            b.str('text').trim().isNotEmpty,
      );
  return nonempty(blocks) &&
      choices.length >= 2 &&
      choices.length <= 6 &&
      choices.indexed.every(
        (row) =>
            row.$2.str('id') == 'ABCDEF'[row.$1] &&
            nonempty(row.$2.rows('blocks')),
      );
}

class ExamBankScreen extends StatefulWidget {
  const ExamBankScreen({super.key, required this.api});
  final ClassroomApi api;
  @override
  State<ExamBankScreen> createState() => _ExamBankScreenState();
}

class _ExamBankScreenState extends State<ExamBankScreen> {
  String? filter;
  String query = '';
  int reload = 0;
  Future<({List<Data> exams, List<Data> chapters})> fetch() async {
    final data = await Future.wait([
      widget.api.list(
        '/exams',
        query: {if (query.isNotEmpty) 'q': query, 'chapter_id': ?filter},
      ),
      widget.api.list('/exam-chapters'),
    ]);
    return (exams: data[0], chapters: data[1]);
  }

  void refresh() => setState(() => reload++);
  Future<void> add([Data? row]) async {
    final ok = await openClassPage<bool>(
      context,
      row == null ? 'Soạn đề' : 'Chỉnh sửa đề',
      row == null
          ? ExamEditor(api: widget.api)
          : LoadPane(
              fetch: () => widget.api.get("/exams/${row.str('id')}"),
              show: (_, data, _) => ExamEditor(api: widget.api, existing: data),
            ),
    );
    if (mounted && ok == true) refresh();
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Ngân hàng đề',
    teacher: true,
    subtitle: 'Đặt tên và phân chương cho bộ câu hỏi trước khi giao bài.',
    child: VStack([
      ActionGroup([
        RecallButton('Soạn đề mới', onPressed: add),
        RecallButton(
          'Nhập đề PDF / ảnh',
          outlined: true,
          onPressed: () async {
            await Navigator.pushNamed(context, '/exam-import');
            if (mounted) refresh();
          },
        ),
      ]),
      RecallField(
        'Tìm đề',
        hint: 'Nhập tên đề',
        initial: query,
        onChanged: (value) => query = value.trim(),
      ),
      RecallButton('Tìm', outlined: true, onPressed: refresh),
      LoadPane(
        key: ValueKey(reload),
        fetch: fetch,
        show: (context, data, _) => VStack([
          DropdownButtonFormField<String?>(
            initialValue: filter,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Chương'),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Tất cả chương'),
              ),
              for (final chapter in data.chapters)
                DropdownMenuItem<String?>(
                  value: chapter.str('id'),
                  child: Text(
                    chapter.str('name'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => setState(() {
              filter = id;
              reload++;
            }),
          ),
          if (data.exams.isEmpty)
            const EmptyPanel(
              'Chưa tìm thấy đề',
              'Soạn đề mới hoặc lưu đề đã nhập từ PDF / ảnh.',
            ),
          for (final exam in data.exams)
            ClassTile(
              exam.str('title'),
              detail:
                  "${_labelForChapter(data.chapters, exam.str('chapter_id'))} · ${exam.integer('item_count')} câu",
              onTap: () => add(exam),
              extra: RecallButton(
                'Giao từ đề này',
                outlined: true,
                onPressed: () {
                  openClassPage<bool>(
                    context,
                    'Giao bài',
                    AssignmentBuilder(api: widget.api, examSummary: exam),
                  );
                },
              ),
            ),
        ]),
      ),
    ]),
  );
}

class ExamEditor extends StatefulWidget {
  const ExamEditor({
    super.key,
    required this.api,
    this.existing,
    this.imported,
  });
  final ClassroomApi api;
  final Data? existing;
  final ImportedExam? imported;

  @override
  State<ExamEditor> createState() => _ExamEditorState();
}

class _ExamEditorState extends State<ExamEditor>
    with ClassroomActions<ExamEditor> {
  late String title =
      widget.existing?.str('title') ?? widget.imported?.title ?? '';
  late String? chapter = widget.existing?['chapter_id'] as String?;
  late final List<Data> items = [
    ...?widget.existing
        ?.rows('items')
        .map((row) => Map<String, dynamic>.of(row)),
    if (widget.imported case final imported?)
      for (final q in imported.questions)
        importedExamItem(q, imported.sourceName),
  ];
  bool dirty = false;

  Future<void> pickFromBank() async {
    final selected = await openClassPage<List<Data>>(
      context,
      'Chọn câu đã lưu',
      _PickBank(api: widget.api),
    );
    if (!mounted || selected == null) return;
    if (items.length + selected.length > 200) {
      setState(
        () =>
            issue = 'Một đề có tối đa 200 câu; hãy bỏ bớt câu trước khi thêm.',
      );
      return;
    }
    setState(() {
      items.addAll(selected);
      dirty = true;
    });
  }

  Future<void> addChapter(VoidCallback reload) async {
    final value = await promptFields(context, 'Thêm chương', [
      field('Tên chương', max: 120),
    ], save: 'Thêm chương');
    if (value == null) return;
    await action(() async {
      final data = await widget.api.post('/exam-chapters', {
        'name': value.single,
      });
      if (!mounted) return;
      setState(() {
        chapter = data.str('id');
        dirty = true;
      });
      reload();
    });
  }

  Future<void> editItem([int? index]) async {
    final edited = await openClassPage<Data>(
      context,
      index == null ? 'Soạn câu trắc nghiệm' : 'Rà soát câu ${index + 1}',
      _ExamItemEditor(item: index == null ? null : items[index]),
    );
    if (!mounted || edited == null) return;
    setState(() {
      if (index == null) {
        items.add(edited);
      } else {
        items[index] = edited;
      }
      dirty = true;
      issue = null;
    });
  }

  Future<void> save() async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty ||
        cleanTitle.runes.length > 200 ||
        chapter == null ||
        chapter!.isEmpty ||
        items.isEmpty ||
        items.length > 200) {
      setState(
        () => issue =
            'Nhập tên đề (tối đa 200 ký tự), chọn chương và thêm từ 1 đến 200 câu.',
      );
      return;
    }
    final invalid = [
      for (final (i, item) in items.indexed)
        if (!canAuthorSave(item)) i + 1,
    ];
    if (invalid.isNotEmpty) {
      setState(
        () => issue =
            "Câu ${invalid.join(', ')} có nội dung hoặc lựa chọn trống. Hãy sửa hoặc bỏ khỏi đề.",
      );
      return;
    }
    final existing = widget.existing;
    final body = <String, dynamic>{
      'title': cleanTitle,
      'chapter_id': chapter,
      'items': [
        for (final item in items)
          {
            for (final field in [
              'id',
              'chapter_id',
              'source_name',
              'page',
              'blocks',
              'choices',
              'correct_choice_id',
              'answer_source',
              'warnings',
            ])
              if (item[field] != null) field: item[field],
          },
      ],
    };
    await action(() async {
      if (existing == null) {
        await widget.api.post('/exams', body);
      } else {
        await widget.api.put("/exams/${existing.str('id')}", {
          ...body,
          'expected_revision': existing.integer('revision'),
        });
      }
      if (!mounted) return;
      dirty = false;
      Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !dirty && !busy,
    onPopInvokedWithResult: (popped, _) async {
      if (popped || busy || !dirty) return;
      final leave = await confirmClassAction(
        context,
        title: 'Bỏ thay đổi?',
        description: 'Điều chỉnh chưa lưu trong đề này sẽ bị bỏ.',
        action: 'Bỏ thay đổi',
        danger: true,
      );
      if (leave && context.mounted) {
        Navigator.pop(context);
      }
    },
    child: VStack([
      RecallField(
        'Tên đề',
        initial: title,
        onChanged: (s) {
          title = s;
          if (!dirty) setState(() => dirty = true);
        },
      ),
      LoadPane(
        fetch: () => widget.api.list('/exam-chapters'),
        show: (context, chapters, reload) => VStack([
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: chapters.any((c) => c.str('id') == chapter)
                ? chapter
                : null,
            decoration: const InputDecoration(labelText: 'Chương của đề'),
            items: [
              for (final c in chapters)
                DropdownMenuItem(
                  value: c.str('id'),
                  child: Text(c.str('name'), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: busy
                ? null
                : (id) => setState(() {
                    chapter = id;
                    dirty = true;
                  }),
          ),
          RecallButton(
            'Thêm chương',
            outlined: true,
            onPressed: busy ? null : () => addChapter(reload),
          ),
        ]),
      ),
      ActionGroup([
        RecallButton(
          'Soạn câu',
          onPressed: busy || items.length >= 200 ? null : editItem,
        ),
        RecallButton(
          'Chọn từ ngân hàng câu hỏi',
          outlined: true,
          onPressed: busy || items.length >= 200 ? null : pickFromBank,
        ),
      ]),
      const Muted(
        'Câu từ OCR có thể thiếu hoặc nhận sai đáp án. Kiểm tra từng câu trước khi giao bài có điểm.',
      ),
      for (final (i, item) in items.indexed)
        ClassTile(
          "Câu ${i + 1} · ${itemPreview(item).isEmpty ? 'Cần nội dung' : itemPreview(item)}",
          detail: item.str('correct_choice_id').isEmpty
              ? 'Chưa có đáp án'
              : item.str('answer_source') == 'user_confirmed'
              ? "Đã xác nhận: ${item.str('correct_choice_id')}"
              : "Đáp án nhận diện: ${item.str('correct_choice_id')}",
          onTap: busy ? null : () => editItem(i),
          extra: ActionGroup([
            IconButton(
              tooltip: 'Đưa câu lên',
              icon: const Icon(Icons.arrow_upward),
              onPressed: busy || i == 0
                  ? null
                  : () => setState(() {
                      items.insert(i - 1, items.removeAt(i));
                      dirty = true;
                    }),
            ),
            IconButton(
              tooltip: 'Đưa câu xuống',
              icon: const Icon(Icons.arrow_downward),
              onPressed: busy || i + 1 == items.length
                  ? null
                  : () => setState(() {
                      items.insert(i + 1, items.removeAt(i));
                      dirty = true;
                    }),
            ),
            IconButton(
              tooltip: 'Bỏ câu khỏi đề',
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: busy
                  ? null
                  : () => setState(() {
                      items.removeAt(i);
                      dirty = true;
                    }),
            ),
          ], spacing: 4),
        ),
      if (issue != null) InlineError(issue!),
      RecallButton(
        busy ? 'Đang lưu…' : 'Lưu đề',
        onPressed: busy ? null : save,
      ),
    ]),
  );
}

class _ExamItemEditor extends StatefulWidget {
  const _ExamItemEditor({this.item});
  final Data? item;
  @override
  State<_ExamItemEditor> createState() => _ExamItemEditorState();
}

class _ExamItemEditorState extends State<_ExamItemEditor> {
  late final stem = widget.item == null
      ? [ExamBlock(type: 'text')]
      : classBlocks(widget.item!);
  late final choices = widget.item == null
      ? List.generate(
          4,
          (i) => ImportedChoice('ABCD'[i], [ExamBlock(type: 'text')]),
        )
      : classChoices(widget.item!);
  late String answer = widget.item?.str('correct_choice_id') ?? '';
  late bool confirmed = widget.item?.str('answer_source') == 'user_confirmed';
  String? issue;

  List<Widget> editBlocks(String title, List<ExamBlock> blocks) => [
    for (final b in blocks)
      if (b.type == 'text' || b.type == 'math')
        RecallField(
          b.type == 'math' ? '$title · LaTeX' : title,
          key: ObjectKey(b),
          initial: b.text,
          lines: title == 'Nội dung câu' ? 3 : 1,
          onChanged: (value) => b.text = value,
        )
      else
        VStack([
          Muted(title),
          ExamContent([b]),
        ], gap: 6),
    if (blocks.isEmpty)
      TextButton(
        onPressed: () => setState(() => blocks.add(ExamBlock(type: 'text'))),
        child: Text('Thêm nội dung: $title'),
      ),
  ];

  void done() {
    final out = <String, dynamic>{
      ...?widget.item,
      'blocks': stem.map((b) => b.toJson()).toList(),
      'choices': choices.map((c) => c.toJson()).toList(),
      'correct_choice_id': answer.isEmpty ? null : answer,
      'answer_source': answer.isEmpty
          ? 'none'
          : confirmed
          ? 'user_confirmed'
          : 'printed_key',
    };
    if (!canAuthorSave(out)) {
      setState(() => issue = 'Điền đủ nội dung và ít nhất hai lựa chọn.');
      return;
    }
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) => VStack([
    ...editBlocks('Nội dung câu', stem),
    for (final c in choices) ...editBlocks('Lựa chọn ${c.id}', c.blocks),
    ActionGroup([
      TextButton(
        onPressed: choices.length >= 6
            ? null
            : () => setState(() {
                choices.add(
                  ImportedChoice('ABCDEF'[choices.length], [
                    ExamBlock(type: 'text'),
                  ]),
                );
              }),
        child: const Text('Thêm lựa chọn'),
      ),
      TextButton(
        onPressed: choices.length <= 2
            ? null
            : () => setState(() {
                if (choices.removeLast().id == answer) {
                  answer = '';
                  confirmed = false;
                }
              }),
        child: const Text('Bỏ lựa chọn cuối'),
      ),
    ]),
    const SectionTitle('Đáp án đúng'),
    ActionGroup([
      for (final id in ['', ...choices.map((c) => c.id)])
        ChoiceChip(
          label: Text(id.isEmpty ? 'Chưa đặt' : id),
          selected: id == answer,
          onSelected: (_) => setState(() {
            answer = id;
            confirmed = id.isNotEmpty;
          }),
        ),
    ], spacing: 6),
    if (answer.isNotEmpty && !confirmed)
      RecallButton(
        "Xác nhận đáp án $answer",
        outlined: true,
        onPressed: () => setState(() => confirmed = true),
      ),
    if (issue != null) InlineError(issue!),
    RecallButton('Dùng câu này', onPressed: done),
  ]);
}

class _PickBank extends StatefulWidget {
  const _PickBank({required this.api});
  final ClassroomApi api;
  @override
  State<_PickBank> createState() => _PickBankState();
}

class _PickBankState extends State<_PickBank> with ClassroomActions<_PickBank> {
  final selected = <String>{};
  int version = 0;
  String query = '';
  @override
  Widget build(BuildContext context) => VStack([
    RecallField('Tìm trong ngân hàng', onChanged: (v) => query = v.trim()),
    ActionGroup([
      RecallButton(
        'Tìm câu',
        outlined: true,
        onPressed: busy ? null : () => setState(() => version++),
      ),
      RecallButton(
        "Dùng ${selected.length} câu",
        onPressed: busy || selected.isEmpty
            ? null
            : () => action(() async {
                final rows = await Future.wait(
                  selected.map((id) => widget.api.get('/question-bank/$id')),
                );
                if (context.mounted) {
                  Navigator.pop(context, [
                    for (final row in rows)
                      importedExamItem(
                        ImportedQuestion.fromJson(row.object('question')),
                        row.str('source'),
                      ),
                  ]);
                }
              }),
      ),
    ]),
    if (issue != null) InlineError(issue!),
    LoadPane(
      key: ValueKey(version),
      fetch: () => widget.api.list(
        '/question-bank',
        query: {if (query.isNotEmpty) 'q': query},
      ),
      show: (context, rows, _) => VStack([
        if (rows.isEmpty) const Muted('Không có câu phù hợp.'),
        for (final row in rows)
          CheckboxListTile(
            title: Text(row.str('preview')),
            subtitle: Text(row.str('topic')),
            value: selected.contains(row.str('id')),
            onChanged: busy
                ? null
                : (yes) => setState(() {
                    if (yes == true) {
                      selected.add(row.str('id'));
                    } else {
                      selected.remove(row.str('id'));
                    }
                  }),
          ),
      ], gap: 4),
    ),
  ]);
}
