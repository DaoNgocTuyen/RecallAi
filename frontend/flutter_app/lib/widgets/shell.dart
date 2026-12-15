import 'package:flutter/material.dart';
import '../design/recall_theme.dart';
import '../models/demo_store.dart';
import 'helpers.dart';
import 'inputs.dart';
import 'layout.dart';

// Navigation data ─────────────────────────────────────────────────────────────

const studentNav = [
  ('Tổng quan', 'home', '/student/dashboard'),
  ('Tài liệu', 'file', '/student/documents'),
  ('Luyện tập AI', 'spark', '/student/studio'),
  ('Flashcard', 'cards', '/student/decks'),
  ('Lịch ôn tập', 'calendar', '/student/review'),
  ('Thống kê', 'chart', '/student/analytics'),
  ('Kế hoạch ôn thi', 'clock', '/student/planner'),
  ('Lớp học', 'cap', '/student/classes'),
  ('Cài đặt', 'settings', '/settings'),
];

const teacherNav = [
  ('Tổng quan', 'home', '/teacher/dashboard'),
  ('Lớp học', 'cap', '/teacher/classes'),
  ('Ngân hàng câu hỏi', 'book', '/teacher/questions'),
  ('Bài kiểm tra', 'file', '/teacher/quizzes'),
  ('Chấm điểm', 'check', '/teacher/grading'),
  ('Thống kê', 'chart', '/teacher/analytics'),
  ('Đề xuất ôn tập', 'spark', '/teacher/recommendations'),
  ('Cài đặt', 'settings', '/settings'),
];

// The signed-in workspace exposes only features backed by the MVP.
List<(String, String, String)> _accountNav(bool teacher) => [
  ('Tổng quan', 'home', teacher ? '/teacher/dashboard' : '/student/dashboard'),
  ('Lớp học', 'cap', teacher ? '/teacher/classes' : '/student/classes'),
  if (teacher)
    ('Ngân hàng đề', 'exams', '/teacher/exams')
  else
    ('Bài được giao', 'exams', '/student/assignments'),
  (
    'Ngân hàng câu hỏi',
    'book',
    teacher ? '/teacher/questions' : '/student/questions',
  ),
  ('Nhập đề', 'file', '/exam-import'),
  if (!teacher) ...[
    ('Flashcard cá nhân', 'cards', '/student/flashcards'),
    ('Chương cần ôn', 'chart', '/student/weak-topics'),
  ],
  ('Cài đặt', 'settings', '/settings'),
];

// AppShell ────────────────────────────────────────────────────────────────────

/// Full-page scaffold with collapsible sidebar (desktop) or drawer + bottom
/// navigation (mobile). Used by both student and teacher flows.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.title,
    required this.child,
    this.teacher = false,
    this.active = 0,
    this.subtitle,
  });
  final String title;
  final Widget child;
  final bool teacher;
  final int active;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final store = DemoScope.of(context);
    final desktop = MediaQuery.sizeOf(context).width >= 1000;
    final nav = !store.isDemo
        ? _accountNav(teacher)
        : teacher
        ? teacherNav
        : studentNav;
    final route = ModalRoute.of(context)?.settings.name;
    final routeSection = route?.split('/').last;
    final accountRoute = switch (routeSection) {
      'edit' ||
      'studio' => teacher ? '/teacher/questions' : '/student/questions',
      'classroom' ||
      'join' ||
      'grading' ||
      'assign' ||
      'recommendations' => teacher ? '/teacher/classes' : '/student/classes',
      'quizzes' || 'builder' || 'editor' when teacher => '/teacher/exams',
      'assigned-quiz' ||
      'assigned-results' when !teacher => '/student/assignments',
      'decks' when !teacher => '/student/flashcards',
      'analytics' when !teacher => '/student/weak-topics',
      _ => route,
    };
    final accountActive = nav.indexWhere((item) => item.$3 == accountRoute);
    final mobileNav = nav
        .where(
          (item) => const {
            'home',
            'cap',
            'exams',
            'settings',
            'cards',
          }.contains(item.$2),
        )
        .toList();
    final mobileActive = mobileNav.indexWhere(
      (item) => item.$3 == accountRoute,
    );
    final sidebarActive = store.isDemo ? active : accountActive;
    final teacherScreen =
        const {
          'dashboard': 'T01',
          'classes': 'T02',
          'classroom': 'T03',
          'generate': 'T04',
          'questions': 'T05',
          'edit': 'T06',
          'builder': 'T07',
          'assign': 'T08',
          'quizzes': 'T09',
          'grading': 'T10',
          'analytics': 'T11',
          'recommendations': 'T12',
        }[routeSection] ??
        'T01';

    Widget navIcon(String icon, {String screen = 'S01'}) {
      final builtIn = !store.isDemo
          ? switch (icon) {
              'book' => Icons.menu_book_outlined,
              'cap' => Icons.school_outlined,
              'exams' => Icons.assignment_outlined,
              'cards' => Icons.style_outlined,
              'chart' => Icons.bar_chart_outlined,
              _ => null,
            }
          : null;
      return builtIn == null
          ? FigmaImage(
              'imgBiuTng${icon[0].toUpperCase()}${icon.substring(1)}',
              screen: screen,
            )
          : Icon(builtIn, size: 20, color: RecallColors.green);
    }

    Widget sidebar({bool drawer = false}) => SizedBox(
      width: drawer || !store.sidebarCollapsed ? 248 : 80,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(right: BorderSide(color: RecallColors.border)),
        ),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: drawer || !store.sidebarCollapsed ? 24 : 16,
              vertical: 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Logo ──
                Row(
                  children: [
                    const RecallRobot(size: 24),
                    if (drawer || !store.sidebarCollapsed) ...[
                      const SizedBox(width: 8),
                      const Text(
                        'RecallAI',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
                if (drawer || !store.sidebarCollapsed)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      teacher ? 'KHÔNG GIAN GIÁO VIÊN' : 'KHÔNG GIAN HỌC TẬP',
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall!.copyWith(fontSize: 10),
                    ),
                  ),
                const SizedBox(height: 32),
                // ── Nav items ──
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      for (var i = 0; i < nav.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Material(
                            color: i == sidebarActive
                                ? RecallColors.mint
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                if (drawer) Navigator.pop(context);
                                go(context, nav[i].$3);
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    navIcon(
                                      nav[i].$2,
                                      screen: teacher ? teacherScreen : 'S01',
                                    ),
                                    if (drawer || !store.sidebarCollapsed) ...[
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          nav[i].$1,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: teacher && i != sidebarActive
                                                ? RecallColors.muted
                                                : RecallColors.green,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // ── User card ──
                if (drawer || !store.sidebarCollapsed)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: RecallColors.background,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: VStack([
                      Text(
                        store.isDemo && teacher ? 'Nguyễn Văn A' : store.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Muted(
                        store.isDemo
                            ? 'Dữ liệu mẫu'
                            : teacher
                            ? 'Giáo viên'
                            : 'Sinh viên',
                        small: true,
                      ),
                    ], gap: 8),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      drawer: desktop ? null : Drawer(child: sidebar(drawer: true)),
      bottomNavigationBar: desktop
          ? null
          : !store.isDemo
          ? NavigationBar(
              height: 72,
              selectedIndex: mobileActive < 0 ? 0 : mobileActive,
              onDestinationSelected: (i) => go(context, mobileNav[i].$3),
              backgroundColor: Colors.white,
              indicatorColor: RecallColors.mint,
              destinations: [
                for (final (label, icon, _) in mobileNav)
                  NavigationDestination(
                    icon: navIcon(icon),
                    label: switch (icon) {
                      'exams' => teacher ? 'Ngân hàng đề' : 'Bài tập',
                      'cards' =>
                        MediaQuery.sizeOf(context).width < 375
                            ? 'Thẻ ôn'
                            : 'Flashcard',
                      'home'
                          when !teacher &&
                              MediaQuery.sizeOf(context).width < 375 =>
                        'Trang chủ',
                      _ => label,
                    },
                  ),
              ],
            )
          : teacher
          ? null
          : NavigationBar(
              height: 72,
              selectedIndex: active == 0
                  ? 0
                  : active == 1
                  ? 1
                  : active == 2
                  ? 2
                  : active == 3 || active == 4
                  ? 3
                  : 4,
              onDestinationSelected: (i) => go(
                context,
                [
                  '/student/dashboard',
                  '/student/documents',
                  '/student/studio',
                  '/student/review',
                  '/settings',
                ][i],
              ),
              backgroundColor: Colors.white,
              indicatorColor: RecallColors.mint,
              destinations: const [
                NavigationDestination(
                  icon: FigmaImage('imgBiuTngHome'),
                  label: 'Tổng quan',
                ),
                NavigationDestination(
                  icon: FigmaImage('imgBiuTngFile'),
                  label: 'Tài liệu',
                ),
                NavigationDestination(
                  icon: FigmaImage('imgBiuTngSpark'),
                  label: 'Luyện tập',
                ),
                NavigationDestination(
                  icon: FigmaImage('imgBiuTngClock'),
                  label: 'Ôn tập',
                ),
                NavigationDestination(
                  icon: FigmaImage('imgBiuTngSettings'),
                  label: 'Cá nhân',
                ),
              ],
            ),
      body: Row(
        children: [
          if (desktop) sidebar(),
          Expanded(
            child: Column(
              children: [
                // ── Top bar ──
                Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      bottom: BorderSide(color: RecallColors.border),
                    ),
                  ),
                  padding: EdgeInsets.symmetric(horizontal: desktop ? 24 : 12),
                  child: SafeArea(
                    bottom: false,
                    child: SizedBox(
                      height: desktop ? 80 : 64,
                      child: Row(
                        children: [
                          Builder(
                            builder: (ctx) => IconButton(
                              tooltip: 'Menu',
                              onPressed: () {
                                if (desktop) {
                                  store.sidebarCollapsed =
                                      !store.sidebarCollapsed;
                                  store.update();
                                } else {
                                  Scaffold.of(ctx).openDrawer();
                                }
                              },
                              icon: const Icon(Icons.menu, size: 20),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              desktop
                                  ? '${teacher ? 'Không gian giáo viên' : 'Sinh viên'} / $title'
                                  : title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: desktop ? 14 : 16,
                                color: desktop
                                    ? RecallColors.muted
                                    : RecallColors.ink,
                                fontWeight: desktop
                                    ? FontWeight.w400
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (desktop && store.isDemo)
                            SizedBox(
                              width: 340,
                              child: InkWell(
                                onTap: () => _search(context),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: RecallColors.background,
                                    border: Border.all(
                                      color: RecallColors.border,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Row(
                                    children: [
                                      FigmaImage('imgBiuTngSearch'),
                                      SizedBox(width: 12),
                                      Flexible(
                                        child: Muted(
                                          'Tìm tài liệu, thẻ ghi nhớ…',
                                          small: true,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 16),
                          IconButton(
                            tooltip: 'Thông báo',
                            onPressed: () => recallDialog(
                              context,
                              'Thông báo',
                              store.isDemo
                                  ? const VStack([
                                      Pill('24 thẻ cần ôn hôm nay'),
                                      Text(
                                        'Giáo viên nhắc ôn SQL JOIN trước bài kiểm tra.',
                                      ),
                                    ])
                                  : const Muted('Chưa có thông báo.'),
                            ),
                            icon: FigmaImage(
                              'imgBiuTngBell',
                              screen: teacher ? teacherScreen : 'S01',
                              width: teacher ? 24 : 20,
                            ),
                          ),
                          _AccountMenu(store: store, teacher: teacher),
                        ],
                      ),
                    ),
                  ),
                ),
                // ── Page content ──
                Expanded(
                  child: SingleChildScrollView(
                    key: PageStorageKey(title),
                    padding: EdgeInsets.all(desktop ? 32 : 16),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1128),
                        child: SizedBox(
                          width: double.infinity,
                          child: VStack([
                            if (desktop)
                              Text(
                                title,
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineLarge,
                              ),
                            if (subtitle != null) Muted(subtitle!),
                            child,
                          ], gap: 24),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _search(BuildContext context) => recallDialog(
    context,
    'Tìm trong không gian học tập',
    VStack([
      const RecallField('Từ khóa', hint: 'Tìm tài liệu, bộ thẻ…'),
      for (final (label, route) in const [
        ('Cơ sở dữ liệu.pdf', '/student/pdf'),
        ('Thuật ngữ Cơ sở dữ liệu', '/student/decks'),
        ('Kiểm tra chương 2 – SQL', '/student/classes'),
      ])
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          trailing: const Icon(Icons.arrow_forward, size: 18),
          onTap: () {
            Navigator.pop(context);
            go(context, route);
          },
        ),
    ]),
  );
}

enum _AccountAction { settings, student, teacher, signOut }

class _AccountMenu extends StatelessWidget {
  const _AccountMenu({required this.store, required this.teacher});

  final DemoStore store;
  final bool teacher;

  @override
  Widget build(BuildContext context) {
    final name =
        (store.authSession?.fullName ?? (teacher ? 'Nguyễn Văn A' : store.name))
            .trim();
    final words = name.split(RegExp(r'\s+'));
    final initials = words
        .skip(words.length > 2 ? words.length - 2 : 0)
        .where((word) => word.isNotEmpty)
        .map((word) => word.characters.first)
        .join()
        .toUpperCase();
    final textTheme = Theme.of(context).textTheme;
    final avatar = CircleAvatar(
      radius: 18,
      backgroundColor: RecallColors.mint,
      foregroundColor: RecallColors.green,
      child: initials.isEmpty
          ? const Icon(Icons.person_outline, size: 20)
          : Text(
              initials,
              style: textTheme.labelLarge?.copyWith(color: RecallColors.green),
            ),
    );

    return PopupMenuButton<_AccountAction>(
      tooltip: 'Tài khoản',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      constraints: const BoxConstraints(minWidth: 256, maxWidth: 280),
      menuPadding: const EdgeInsets.all(8),
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: RecallColors.ink.withValues(alpha: .18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: RecallColors.border),
      ),
      onSelected: (action) {
        switch (action) {
          case _AccountAction.settings:
            go(context, '/settings');
          case _AccountAction.student:
            store.setRole(false);
            go(context, '/student/dashboard');
          case _AccountAction.teacher:
            store.setRole(true);
            go(context, '/teacher/dashboard');
          case _AccountAction.signOut:
            signOut(context);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<_AccountAction>(
          enabled: false,
          padding: EdgeInsets.zero,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: RecallColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                avatar,
                const SizedBox(width: 10),
                Expanded(
                  child: VStack([
                    Text(
                      name.isEmpty ? 'Tài khoản' : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelLarge,
                    ),
                    Muted(teacher ? 'Giáo viên' : 'Sinh viên', small: true),
                  ], gap: 2),
                ),
              ],
            ),
          ),
        ),
        const PopupMenuDivider(height: 12),
        _item(
          _AccountAction.settings,
          Icons.settings_outlined,
          'Cài đặt tài khoản',
        ),
        if (store.authSession == null) ...[
          _item(
            _AccountAction.student,
            Icons.school_outlined,
            'Giao diện sinh viên',
            selected: !teacher,
          ),
          _item(
            _AccountAction.teacher,
            Icons.co_present_outlined,
            'Giao diện giáo viên',
            selected: teacher,
          ),
        ],
        const PopupMenuDivider(height: 12),
        _item(
          _AccountAction.signOut,
          Icons.logout_rounded,
          'Đăng xuất',
          color: const Color(0xFF9F3939),
        ),
      ],
      child: SizedBox.square(dimension: 48, child: Center(child: avatar)),
    );
  }

  PopupMenuItem<_AccountAction> _item(
    _AccountAction action,
    IconData icon,
    String label, {
    bool selected = false,
    Color color = RecallColors.ink,
  }) {
    return PopupMenuItem(
      value: action,
      padding: EdgeInsets.zero,
      child: Semantics(
        selected: selected,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? RecallColors.mint : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: selected ? RecallColors.green : color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                const Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: RecallColors.green,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
