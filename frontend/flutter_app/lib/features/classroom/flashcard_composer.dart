import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import 'classroom_api.dart';
import 'classroom_widgets.dart';
import 'flashcard_generation.dart';

const _pine = Color(0xFF064D42);
const _label = TextStyle(
  fontSize: 15,
  color: RecallColors.ink,
  fontWeight: FontWeight.w700,
);

class FlashcardComposer extends StatefulWidget {
  const FlashcardComposer({super.key, required this.api});
  final ClassroomApi api;

  @override
  State<FlashcardComposer> createState() => _FlashcardComposerState();
}

class _FlashcardComposerState extends State<FlashcardComposer> {
  final _description = TextEditingController();
  final _name = TextEditingController();
  int _count = 5;
  XFile? _file;
  int _size = 0;
  bool _busy = false;
  bool _picking = false;
  String? _error;
  String? _requestId;
  FlashcardPreview? _preview;
  bool get _locked => _busy || _picking;
  bool get _hasMaterial => _file != null || _description.text.trim().isNotEmpty;

  @override
  void dispose() {
    _description.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_locked) return;
    FocusScope.of(context).unfocus();
    setState(() => _picking = true);
    try {
      final selected = await openFile(acceptedTypeGroups: [flashcardMaterial]);
      if (!mounted || selected == null) return;
      final size = await checkStudyFile(selected);
      if (mounted) {
        setState(() {
          _file = selected;
          _size = size;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = flashcardError(e));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  String _defaultName() {
    final source = _file?.name
        .replaceFirst(RegExp(r'\.[^.]+$'), '')
        .replaceAll('_', ' ')
        .trim();
    final topic = _description.text.trim().split('\n').first;
    final title = source?.isNotEmpty == true ? source! : topic;
    if (title.isEmpty) return 'Bộ thẻ ôn tập';
    return title.runes.length > 60
        ? '${String.fromCharCodes(title.runes.take(57))}…'
        : title;
  }

  Future<void> _submit() async {
    if (_locked) return;
    FocusScope.of(context).unfocus();
    final preview = _preview;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (preview == null) {
        final result = await widget.api.generateFlashcards(
          description: _description.text,
          count: _count,
          file: _file,
        );
        if (!mounted) return;
        _name.text = _defaultName();
        _preview = result;
        _requestId = publishKey();
      } else {
        final result = await widget.api.saveFlashcardPreview(
          name: _name.text,
          cards: preview.cards,
          requestId: _requestId!,
        );
        if (mounted) Navigator.of(context).pop(result);
      }
    } catch (e) {
      if (mounted) _error = flashcardError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leavePreview() async {
    if (_locked || _preview == null) return;
    final discard = await confirmClassAction(
      context,
      title: 'Bỏ bản xem trước?',
      description:
          'Mô tả và tài liệu vẫn được giữ. Tạo lại sẽ dùng thêm một lượt AI.',
      action: 'Bỏ bản nháp',
      danger: true,
    );
    if (discard && mounted) {
      setState(() {
        _preview = null;
        _error = null;
      });
    }
  }

  Future<void> _edit(int index) async {
    final cards = _preview!.cards;
    final card = cards[index];
    final values = await promptFields(context, 'Sửa thẻ ${index + 1}', [
      field('Mặt trước', initial: card.front, lines: 3, max: 2000),
      field('Mặt sau', initial: card.back, lines: 3, max: 2000),
    ], save: 'Áp dụng');
    if (mounted && values != null) {
      setState(() {
        cards[index] = (front: values.first, back: values.last);
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final reviewing = preview != null;
    final canSubmit =
        !_locked &&
        (reviewing
            ? _name.text.trim().isNotEmpty &&
                  _name.text.trim().runes.length <= 120
            : _hasMaterial &&
                  _description.text.trim().runes.length <= descriptionLimit);
    return PopScope<Data>(
      canPop: !reviewing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && reviewing) _leavePreview();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F9F8),
        appBar: AppBar(
          title: Text(
            reviewing ? 'Xem trước' : 'Tạo flashcard',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 20),
              child: Muted(reviewing ? 'Bước 2/2' : 'Bước 1/2', small: true),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      key: ValueKey(reviewing),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(20),
                      child: preview == null ? _input() : _review(preview),
                    ),
                  ),
                  if (_error != null)
                    Flexible(
                      flex: 0,
                      child: Container(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * .16,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 4,
                        ),
                        child: SingleChildScrollView(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              _error!,
                              style: const TextStyle(
                                color: Color(0xFF9C3529),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _pine,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: canSubmit ? _submit : null,
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              reviewing
                                  ? Icons.bookmark_add_outlined
                                  : Icons.auto_awesome_rounded,
                              size: 20,
                            ),
                      label: Text(
                        _busy
                            ? (reviewing ? 'Đang lưu…' : 'Đang tạo thẻ…')
                            : (reviewing
                                  ? 'Lưu bộ ${_preview!.cards.length} thẻ'
                                  : 'Tạo $_count thẻ với AI'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _input() => VStack([
    Row(
      children: [
        Expanded(
          child: VStack([
            Text(
              'Bạn muốn ôn gì?',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -.7,
              ),
            ),
            const Muted('Nhập chủ đề, chọn tài liệu hoặc kết hợp cả hai.'),
          ], gap: 4),
        ),
        const SizedBox(width: 8),
        const FlashcardArt(),
      ],
    ),
    TextField(
      controller: _description,
      enabled: !_locked,
      minLines: 3,
      maxLines: 6,
      maxLength: descriptionLimit,
      onChanged: (_) => setState(() => _error = null),
      style: const TextStyle(fontSize: 15, height: 1.5),
      decoration: const InputDecoration(
        hintText: 'Ví dụ: Phân biệt INNER JOIN và LEFT JOIN trong SQL.',
        hintMaxLines: 3,
        contentPadding: EdgeInsets.all(16),
      ),
    ),
    _materialTile(),
    const Text('Số thẻ muốn ôn', style: _label),
    VStack([
      for (int start = 1; start <= flashcardLimit; start += 5)
        Row(
          children: [
            for (int i = start; i < start + 5; i++) ...[
              if (i != start) const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  selected: i == _count,
                  label: '$i thẻ',
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 48),
                      side: BorderSide(
                        color: i == _count
                            ? RecallColors.green
                            : RecallColors.border,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      foregroundColor: i == _count
                          ? Colors.white
                          : RecallColors.ink,
                      backgroundColor: i == _count
                          ? RecallColors.green
                          : Colors.white,
                    ),
                    onPressed: _locked
                        ? null
                        : () {
                            FocusScope.of(context).unfocus();
                            setState(() {
                              _count = i;
                              _error = null;
                            });
                          },
                    child: ExcludeSemantics(
                      child: Text(
                        '$i',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
    ], gap: 8),
    const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.privacy_tip_outlined, size: 17, color: RecallColors.muted),
        SizedBox(width: 8),
        Expanded(
          child: Muted(
            'Groq nhận mô tả và trích đoạn. Datalab đọc ảnh hoặc 6 trang đầu của PDF. Tránh gửi thông tin cá nhân.',
            small: true,
          ),
        ),
      ],
    ),
  ], crossAxisAlignment: CrossAxisAlignment.stretch);

  Widget _materialTile() {
    final file = _file;
    final size = _size >= 1024 * 1024
        ? '${(_size / (1024 * 1024)).toStringAsFixed(1)} MB'
        : '${(_size / 1024).ceil()} KB';
    return Material(
      color: file == null ? const Color(0xFFE2F5EF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFB8E5D6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _locked ? null : _pick,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
          child: Row(
            children: [
              Icon(
                file == null
                    ? Icons.upload_file_rounded
                    : Icons.description_outlined,
                color: RecallColors.green,
                size: 27,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: VStack([
                  Text(
                    file?.name ?? (_picking ? 'Đang mở…' : 'Chọn tài liệu'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _label,
                  ),
                  Muted(
                    file == null
                        ? 'PDF, TXT, JPG, PNG, WebP · ≤ 10 MB'
                        : '$size · Nhấn để đổi tệp',
                    small: true,
                  ),
                ], gap: 3),
              ),
              if (file == null)
                const Icon(Icons.add_rounded, color: RecallColors.green)
              else
                IconButton(
                  tooltip: 'Bỏ tài liệu',
                  onPressed: _locked
                      ? null
                      : () => setState(() {
                          _file = null;
                          _error = null;
                        }),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _review(FlashcardPreview preview) => VStack([
    TextField(
      controller: _name,
      enabled: !_busy,
      maxLength: 120,
      onChanged: (_) => setState(() => _error = null),
      decoration: const InputDecoration(
        labelText: 'Tên bộ thẻ',
        prefixIcon: Icon(Icons.style_outlined),
      ),
    ),
    if (preview.truncated)
      const Muted('Tài liệu dài nên AI chỉ sử dụng một phần nội dung.'),
    const Muted('Đọc lại hai mặt của từng thẻ. Bạn có thể sửa trước khi lưu.'),
    for (final (index, card) in preview.cards.indexed)
      RecallCard(
        padding: 16,
        minHeight: 0,
        child: VStack([
          Row(
            children: [
              Expanded(
                child: Text(
                  'Thẻ ${index + 1} / ${preview.cards.length}',
                  style: const TextStyle(
                    color: RecallColors.green,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Sửa thẻ ${index + 1}',
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: _busy ? null : () => _edit(index),
              ),
            ],
          ),
          Text(card.front, style: _label),
          const Divider(color: RecallColors.border),
          Text(card.back),
        ], gap: 8),
      ),
  ], crossAxisAlignment: CrossAxisAlignment.stretch);
}

/// The same two fanned cards identify the AI entry point and its composer.
class FlashcardArt extends StatelessWidget {
  const FlashcardArt({super.key});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: 86,
      height: 78,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final top in [false, true])
            Transform.translate(
              offset: top ? const Offset(8, 6) : const Offset(-7, -4),
              child: Transform.rotate(
                angle: top ? .15 : -.21,
                child: Container(
                  width: 54,
                  height: 61,
                  decoration: BoxDecoration(
                    color: top ? _pine : const Color(0xFF76E2BE),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(width: 1.5, color: Colors.white),
                  ),
                  child: top
                      ? const Icon(
                          Icons.auto_awesome_rounded,
                          color: Color(0xFFE1F89C),
                          size: 29,
                        )
                      : null,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
