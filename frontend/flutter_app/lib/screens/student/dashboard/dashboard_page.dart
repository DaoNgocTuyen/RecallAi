part of '../student_screen.dart';

// UI and actions for this feature; navigation state is owned by the screen.
extension _StudentDashboardPageView on _StudentScreenState {
  Widget _dashboard(DemoStore s) => VStack([
    const Muted('Chào mừng trở lại! Hôm nay bạn muốn học gì?'),

    // ── Hero banner ───────────────────────────────────────────────────────
    _heroBanner(),

    _dashboardMetrics(s),

    _dashboardActions(s),

    // ── Row 1: Activity chart + Upcoming plan ─────────────────────────────
    // breakpoint=700: chart needs enough horizontal space; stacks on phone
    AdaptiveColumns(
      [
        const RecallCard(
          child: VStack([
            SectionTitle('Hoạt động học tập tuần này'),
            BarChart(),
            Muted('Phút học · Bộ dữ liệu mẫu 11/11/2026', small: true),
          ]),
        ),
        RecallCard(
          child: VStack([
            const SectionTitle('Sắp tới trong kế hoạch'),
            const _PlanItem(
              icon: Icons.event_note_rounded,
              label: '12/11 · Ôn SQL JOIN · 30 phút',
            ),
            _PlanItem(
              icon: Icons.school_rounded,
              label: '${dateLabel(s.examDate)} · Thi Cơ sở dữ liệu',
            ),
            RecallButton(
              'Xem kế hoạch ôn thi',
              secondary: true,
              onPressed: () => go(context, '/student/planner'),
            ),
          ]),
        ),
      ],
      flex: const [3, 2],
      breakpoint: 700,
      stretchWhenStacked: true,
    ),

    // ── Row 2: Continue learning + Due review ─────────────────────────────
    AdaptiveColumns([
      RecallCard(
        child: VStack([
          const SectionTitle('Tiếp tục học'),
          if (s.isDemo) ...[
            const Text('Cơ sở dữ liệu · Tiến độ 65%'),
            const LinearProgressIndicator(
              value: .65,
              minHeight: 8,
              borderRadius: BorderRadius.all(Radius.circular(8)),
              backgroundColor: RecallColors.mint,
              color: RecallColors.primaryDark,
            ),
            RecallButton(
              'Tiếp tục luyện tập',
              onPressed: () => go(context, '/student/generator'),
            ),
          ] else ...[
            const Muted('Chưa có tài liệu để học tiếp.'),
            RecallButton(
              'Nhập đề từ PDF / ảnh',
              onPressed: () => go(context, '/exam-import'),
            ),
          ],
        ]),
      ),
      RecallCard(
        child: VStack([
          const FigmaImage('imgBiuTngClock', width: 28),
          SectionTitle('${s.dueCount} thẻ cần ôn'),
          const Muted(
            'Một phiên ngắn giúp ghi nhớ bền vững.',
            small: true,
          ),
          RecallButton(
            'Ôn tập ngay',
            secondary: true,
            onPressed: () => go(context, '/student/review'),
          ),
        ]),
      ),
    ], stretchWhenStacked: true),

    // ── Row 3: Exam card + AI suggestion ──────────────────────────────────
    AdaptiveColumns([
      RecallCard(
        child: VStack([
          const SectionTitle('Kiểm tra chương 2 – SQL'),
          const Muted('20 câu · 30 phút · Hạn 20/11/2026', small: true),
          RecallButton(
            'Mở lớp học',
            secondary: true,
            onPressed: () => go(context, '/student/classes'),
          ),
        ]),
      ),
      RecallCard(
        color: RecallColors.mint,
        child: VStack([
          const FigmaImage('imgBiuTngSpark1', screen: 'S08', width: 24),
          const SectionTitle('Ưu tiên ôn SQL JOIN'),
          const Muted('Đề xuất dựa trên kết quả học tập mẫu.'),
          RecallButton(
            'Xem thống kê của bạn',
            outlined: true,
            onPressed: () => go(context, '/student/analytics'),
          ),
        ]),
      ),
    ], stretchWhenStacked: true),
  ], gap: 24);

  Widget _dashboardMetrics(DemoStore s) {
    const padding = 16.0;
    return _dashboardRows(
      gap: 16,
      children: [
        Metric(
          '${12 + (s.flashcards.isNotEmpty ? 1 : 0)}',
          'Bộ flashcard',
          padding: padding,
        ),
        Metric('${s.accuracy}%', 'Độ chính xác', padding: padding),
        Metric('${s.dueCount}', 'Thẻ cần ôn', padding: padding),
        const Metric('7', 'Ngày học liên tiếp', padding: padding),
      ],
    );
  }

  Widget _dashboardActions(DemoStore s) => _dashboardRows(
    gap: 16,
    children: [
      RecallButton(
        'Tải tài liệu',
        outlined: true,
        onPressed: () => go(context, '/student/upload'),
      ),
      RecallButton(
        'Tạo bài luyện tập',
        outlined: true,
        onPressed: () => go(
          context,
          s.isDemo ? '/student/generator' : '/exam-import',
        ),
      ),
      RecallButton(
        'Học Flashcard',
        outlined: true,
        onPressed: () => go(context, '/student/decks'),
      ),
      RecallButton(
        'Xem lịch ôn tập',
        outlined: true,
        onPressed: () => go(context, '/student/review'),
      ),
    ].map((button) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: button,
      );
    }).toList(),
  );

  Widget _dashboardRows({
    required double gap,
    required List<Widget> children,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final minCellWidth = 32 + scaler.scale(108);
      final width = constraints.maxWidth;
      final columns = width >= 4 * minCellWidth + 3 * gap
          ? 4
          : width >= 2 * minCellWidth + gap
          ? 2
          : 1;

      return VStack(
        [
          for (var i = 0; i < children.length; i += columns)
            EqualHeightRow(
              gap: gap,
              children: children.sublist(i, i + columns),
            ),
        ],
        gap: gap,
      );
    },
  );

  Widget _heroBanner() => Container(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [RecallColors.mint, RecallColors.cyan],
      ),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: RecallColors.border),
    ),
    padding: const EdgeInsets.all(24),
    child: Row(
      children: [
        Expanded(
          child: VStack([
            const SectionTitle('Học chủ động, nhớ lâu hơn', large: true),
            const Muted(
              'Tiếp tục hành trình học tập cùng trợ lý AI của bạn.',
            ),
            RecallButton(
              'Tạo bài học mới',
              onPressed: () => go(context, '/student/studio'),
            ),
          ]),
        ),
        const SizedBox(width: 16),
        const RecallRobot(size: 96),
      ],
    ),
  );
}

// Small plan item with leading icon
class _PlanItem extends StatelessWidget {
  const _PlanItem({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 15, color: RecallColors.muted),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(label, style: const TextStyle(fontSize: 13)),
      ),
    ],
  );
}
