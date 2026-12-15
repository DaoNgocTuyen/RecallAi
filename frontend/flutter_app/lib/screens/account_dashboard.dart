import 'package:flutter/material.dart';

import '../design/recall_theme.dart';
import '../widgets/recall_widgets.dart';

/// The signed-in home is a launch pad, never a sample student record.
class AccountDashboard extends StatelessWidget {
  const AccountDashboard({
    super.key,
    required this.teacher,
    required this.name,
  });

  final bool teacher;
  final String name;

  @override
  Widget build(BuildContext context) {
    final importExam = _Shortcut(
      Icons.document_scanner_outlined,
      'Nhập đề từ PDF / ảnh',
      teacher
          ? 'Đọc và kiểm tra câu hỏi trước khi lưu'
          : 'Tạo bài luyện từ đề có sẵn',
      '/exam-import',
    );
    final bank = _Shortcut(
      Icons.collections_bookmark_outlined,
      'Mở ngân hàng câu hỏi',
      teacher ? 'Tìm, sửa và bổ sung từng câu' : 'Luyện lại những câu đã lưu',
      teacher ? '/teacher/questions' : '/student/questions',
    );
    return AppShell(
      title: teacher ? 'Tổng quan' : 'Tổng quan học tập',
      teacher: teacher,
      child: VStack([
        _Welcome(name: name, teacher: teacher),
        if (teacher)
          _Shortcuts('Chuẩn bị bài giảng', [
            const _Shortcut(
              Icons.library_books_outlined,
              'Mở ngân hàng đề',
              'Soạn đề theo chương và giao cho lớp',
              '/teacher/exams',
            ),
            importExam,
            bank,
          ])
        else ...[
          const _Shortcuts('Việc trên lớp', [
            _Shortcut(
              Icons.assignment_outlined,
              'Xem bài được giao',
              'Hạn nộp, bài đang làm và kết quả',
              '/student/assignments',
            ),
            _Shortcut(
              Icons.groups_2_outlined,
              'Lớp và lời mời',
              'Tham gia lớp của giáo viên',
              '/student/classes',
            ),
          ]),
          _Shortcuts('Tự luyện', [
            const _Shortcut(
              Icons.insights_rounded,
              'Chương cần ôn',
              'Xem lại những phần còn sai',
              '/student/weak-topics',
            ),
            bank,
            importExam,
          ]),
        ],
      ], gap: 22),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.teacher, required this.name});
  final bool teacher;
  final String name;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final wide = bounds.maxWidth >= 640;
      final artSize = wide
          ? 144.0
          : bounds.maxWidth >= 330
          ? 86.0
          : 64.0;
      final showArt =
          bounds.maxWidth >= 280 &&
          (wide || MediaQuery.textScalerOf(context).scale(16) < 21);
      final intro = VStack([
        Text(
          name.trim().isEmpty ? 'Xin chào!' : 'Xin chào, ${name.trim()}',
          style: TextStyle(
            fontSize: wide ? 29 : 22,
            height: 1.25,
            letterSpacing: -.45,
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          teacher
              ? 'Mời học sinh, giao bài và nhận xét từng bài nộp.'
              : 'Tạo bộ thẻ từ tài liệu hoặc chủ đề bạn muốn ôn.',
          style: const TextStyle(color: Color(0xFFCEF4EA), height: 1.48),
        ),
      ], gap: 8);
      final action = FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          backgroundColor: const Color(0xFFA4F6D7),
          foregroundColor: RecallColors.ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        onPressed: () =>
            go(context, teacher ? '/teacher/classes' : '/student/flashcards'),
        icon: Icon(
          teacher ? Icons.school_outlined : Icons.auto_awesome_outlined,
          size: 20,
        ),
        label: Text(
          teacher ? 'Quản lý lớp' : 'Mở Flashcard AI',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      );
      final avatar = ExcludeSemantics(
        child: ClipOval(child: RecallRobot(size: artSize)),
      );
      return Container(
        padding: EdgeInsets.all(wide ? 30 : 20),
        decoration: BoxDecoration(
          color: teacher ? const Color(0xFF113C3A) : const Color(0xFF07554E),
          borderRadius: BorderRadius.circular(22),
        ),
        child: wide
            ? Row(
                children: [
                  Expanded(child: VStack([intro, action], gap: 20)),
                  const SizedBox(width: 24),
                  avatar,
                ],
              )
            : VStack([
                Row(
                  children: [
                    Expanded(child: intro),
                    if (showArt) ...[const SizedBox(width: 12), avatar],
                  ],
                ),
                action,
              ], gap: 18),
      );
    },
  );
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.icon, this.title, this.hint, this.path);
  final IconData icon;
  final String title, hint, path;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => go(context, path),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 14),
        child: Row(
          children: [
            Icon(icon, color: RecallColors.green, size: 24),
            const SizedBox(width: 14),
            Expanded(
              child: VStack([
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.36,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Muted(hint, small: true),
              ], gap: 3),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              color: RecallColors.muted,
              size: 21,
            ),
          ],
        ),
      ),
    ),
  );
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts(this.title, this.entries);
  final String title;
  final List<_Shortcut> entries;

  @override
  Widget build(BuildContext context) => VStack([
    SectionTitle(title),
    Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: RecallColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (final (i, entry) in entries.indexed) ...[
            if (i > 0)
              const Divider(
                height: 1,
                indent: 52,
                endIndent: 16,
                color: RecallColors.border,
              ),
            entry,
          ],
        ],
      ),
    ),
  ], gap: 10);
}
