import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import 'classroom_api.dart';
import 'classroom_screen.dart';
import 'classroom_widgets.dart';
import 'flashcard_composer.dart';
import 'flashcard_generation.dart';

class FlashcardDeckScreen extends StatefulWidget {
  const FlashcardDeckScreen({super.key, required this.api});
  final ClassroomApi api;
  @override
  State<FlashcardDeckScreen> createState() => _FlashcardDeckScreenState();
}

class _FlashcardDeckScreenState extends State<FlashcardDeckScreen>
    with ClassroomActions<FlashcardDeckScreen> {
  int _revision = 0;
  void _refresh() => setState(() => _revision++);

  Future<void> _generate() async {
    final deck = await Navigator.of(context).push<Data>(
      MaterialPageRoute(builder: (_) => FlashcardComposer(api: widget.api)),
    );
    if (!mounted || deck == null) return;
    await open(deck);
    if (mounted) _refresh();
  }

  Future<void> create(VoidCallback reload) async {
    final value = await promptFields(context, 'Tạo bộ flashcard', [
      field('Tên bộ', max: 120),
    ], save: 'Tạo bộ');
    if (!mounted || value == null) return;
    await action(() async {
      final deck = await widget.api.post(flashcardDecksPath, {
        'name': value.single,
      });
      if (mounted) {
        reload();
        await open(deck);
      }
    });
  }

  Future<void> open(Data deck) => openClassPage<void>(
    context,
    deck.str('name'),
    FlashcardDeck(api: widget.api, deck: deck),
  );
  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Flashcard cá nhân',
    child: VStack([
      RecallCard(
        minHeight: 0,
        padding: 18,
        color: RecallColors.mint,
        onTap: busy ? null : _generate,
        child: Row(
          children: [
            Expanded(
              child: VStack([
                const SectionTitle('Tạo thẻ với AI'),
                const Muted(
                  'Biến chủ đề hoặc tài liệu thành tối đa 10 thẻ ôn tập.',
                ),
                Row(
                  children: [
                    Text(
                      'Bắt đầu',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: RecallColors.green,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: RecallColors.green,
                    ),
                  ],
                ),
              ], gap: 8),
            ),
            const SizedBox(width: 12),
            const FlashcardArt(),
          ],
        ),
      ),
      RecallButton(
        'Tạo bộ flashcard',
        outlined: true,
        leading: const Icon(Icons.add_rounded, size: 18),
        onPressed: busy ? null : () => create(_refresh),
      ),
      if (issue != null) InlineError(issue!),
      const SectionTitle('Bộ thẻ của tôi'),
      LoadPane(
        key: ValueKey(_revision),
        fetch: () => widget.api.list(flashcardDecksPath),
        show: (context, rows, reload) => VStack([
          if (rows.isEmpty)
            const Muted('Tạo thẻ bằng AI hoặc tự soạn để bắt đầu ôn tập.'),
          for (final row in rows)
            ClassTile(
              row.str('name'),
              onTap: busy
                  ? null
                  : () async {
                      await open(row);
                      if (mounted) reload();
                    },
            ),
        ]),
      ),
    ]),
  );
}

class FlashcardDeck extends StatefulWidget {
  const FlashcardDeck({super.key, required this.api, required this.deck});
  final ClassroomApi api;
  final Data deck;
  @override
  State<FlashcardDeck> createState() => _FlashcardDeckState();
}

class _FlashcardDeckState extends State<FlashcardDeck>
    with ClassroomActions<FlashcardDeck> {
  ClassroomApi get api => widget.api;
  String get path => "/me/flashcard-decks/${widget.deck.str('id')}";
  late String title = widget.deck.str('name');

  Future<void> rename() async {
    final value = await promptFields(context, 'Đổi tên bộ', [
      field('Tên bộ', initial: title, max: 120),
    ], save: 'Đổi tên');
    if (!mounted || value == null) return;
    await action(() async {
      final deck = await api.put(path, {'name': value.single});
      if (mounted) setState(() => title = deck.str('name', value.single));
    });
  }

  Future<void> editCard(Data? card, VoidCallback reload) async {
    final value = await promptFields(
      context,
      card == null ? 'Thêm thẻ' : 'Sửa thẻ',
      [
        field(
          'Mặt trước',
          initial: card?.str('front') ?? '',
          lines: 3,
          max: 2000,
        ),
        field('Mặt sau', initial: card?.str('back') ?? '', lines: 3, max: 2000),
      ],
      save: 'Lưu thẻ',
    );
    if (!mounted || value == null) return;
    await action(() async {
      final body = {'front': value[0], 'back': value[1]};
      if (card == null) {
        await api.post('$path/cards', body);
      } else {
        await api.put("$path/cards/${card.str('id')}", body);
      }
      if (mounted) reload();
    });
  }

  Future<void> remove(Data? card, VoidCallback reload) async {
    final deck = card == null;
    final ok = await confirmClassAction(
      context,
      title: deck ? 'Xóa bộ thẻ?' : 'Xóa thẻ?',
      description: deck
          ? 'Tất cả thẻ trong bộ này sẽ bị xóa.'
          : 'Thẻ này sẽ bị xóa khỏi bộ.',
      action: deck ? 'Xóa bộ' : 'Xóa thẻ',
      danger: true,
    );
    if (!mounted || !ok) return;
    await action(() async {
      await api.delete(deck ? path : "$path/cards/${card.str('id')}");
      if (!mounted) return;
      if (deck) {
        Navigator.pop(context);
      } else {
        reload();
      }
    });
  }

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: () => api.list('$path/cards'),
    show: (context, rows, reload) => VStack([
      SectionTitle(title, large: true),
      ActionGroup([
        RecallButton(
          'Thêm thẻ',
          onPressed: busy ? null : () => editCard(null, reload),
        ),
        if (rows.isNotEmpty)
          RecallButton(
            'Ôn bộ thẻ',
            outlined: true,
            onPressed: busy
                ? null
                : () {
                    openClassPage<void>(
                      context,
                      'Ôn flashcard',
                      _FlashcardStudy(rows: rows),
                    );
                  },
          ),
        TextButton(
          onPressed: busy ? null : rename,
          child: const Text('Đổi tên bộ'),
        ),
        TextButton(
          onPressed: busy ? null : () => remove(null, reload),
          child: const Text('Xóa bộ thẻ'),
        ),
      ]),
      if (issue != null) InlineError(issue!),
      if (rows.isEmpty) const Muted('Chưa có thẻ trong bộ.'),
      for (final card in rows)
        ClassTile(
          card.str('front'),
          detail: card.str('back'),
          extra: ActionGroup([
            TextButton(
              onPressed: busy ? null : () => editCard(card, reload),
              child: const Text('Sửa thẻ'),
            ),
            TextButton(
              onPressed: busy ? null : () => remove(card, reload),
              child: const Text('Xóa thẻ'),
            ),
          ]),
        ),
    ]),
  );
}

class _FlashcardStudy extends StatefulWidget {
  const _FlashcardStudy({required this.rows});
  final List<Data> rows;
  @override
  State<_FlashcardStudy> createState() => _FlashcardStudyState();
}

class _FlashcardStudyState extends State<_FlashcardStudy> {
  int index = 0;
  bool back = false;
  @override
  Widget build(BuildContext context) => VStack([
    Muted(
      "Thẻ ${index + 1} / ${widget.rows.length} · ${back ? 'Mặt sau' : 'Mặt trước'}",
    ),
    LinearProgressIndicator(
      value: (index + 1) / widget.rows.length,
      minHeight: 5,
      borderRadius: BorderRadius.circular(8),
      backgroundColor: RecallColors.mint,
    ),
    RecallCard(
      minHeight: 235,
      color: back ? RecallColors.mint : Colors.white,
      onTap: () => setState(() => back = !back),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Icon(
              back ? Icons.lightbulb_outline : Icons.quiz_outlined,
              color: RecallColors.green,
              size: 28,
            ),
            const SizedBox(height: 28),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Text(
                widget.rows[index].str(back ? 'back' : 'front'),
                key: ValueKey((index, back)),
                textAlign: TextAlign.center,
                style: back
                    ? Theme.of(context).textTheme.bodyLarge
                    : Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 32),
            const Muted('Chạm để lật thẻ', small: true),
          ],
        ),
      ),
    ),
    ActionGroup([
      RecallButton(
        back ? 'Về mặt trước' : 'Lật xem mặt sau',
        onPressed: () => setState(() => back = !back),
      ),
      RecallButton(
        'Thẻ trước',
        outlined: true,
        onPressed: index == 0
            ? null
            : () => setState(() {
                index--;
                back = false;
              }),
      ),
      RecallButton(
        'Thẻ tiếp theo',
        outlined: true,
        onPressed: index + 1 == widget.rows.length
            ? null
            : () => setState(() {
                index++;
                back = false;
              }),
      ),
    ]),
  ]);
}

class LearningInsightsScreen extends StatelessWidget {
  const LearningInsightsScreen({super.key, required this.api});
  final ClassroomApi api;
  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Chương cần ôn',
    subtitle: 'Chỉ dựa trên bài đã nộp và được giáo viên công bố.',
    child: LoadPane(
      fetch: () => api.get('/me/learning-insights'),
      show: (context, data, _) => VStack([
        if (data['enough_data'] != true)
          const EmptyPanel(
            'Chưa đủ dữ liệu',
            'Cần ít nhất 3 câu đã chấm trong một chương để đề xuất ôn.',
          ),
        for (final row in data.rows('items'))
          ClassTile(
            row.str('label'),
            detail:
                "${row.integer('correct_count')} đúng / ${row.integer('graded_count')} câu đã chấm",
            extra: row['needs_review'] == true
                ? const Pill('Nên xem lại chương')
                : null,
          ),
      ]),
    ),
  );
}
