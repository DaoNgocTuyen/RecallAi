part of '../student_screen.dart';

// UI and actions for this feature; navigation state is owned by the screen.
extension _StudentReviewCalendarPageView on _StudentScreenState {
  Widget _review(DemoStore s) => VStack([
    const Muted('Ôn đúng thời điểm để ghi nhớ lâu hơn.'),
    AdaptiveGrid([
      Metric('${s.dueCount} thẻ', 'Thẻ cần ôn hôm nay'),
      Metric(
        '${15 + s.flashcards.where((c) => c.due.isAfter(s.now)).length}',
        'Thẻ sắp đến hạn · 7 ngày',
      ),
      Metric('${156 + s.reviewEvents}', 'Tổng thẻ đã ôn'),
    ]),
    _reviewCalendar(s),
    RecallCard(
      child: VStack([
        const SectionTitle('Buổi ôn theo môn học'),
        for (final (title, detail) in [
          ('Cơ sở dữ liệu', '20 thẻ trong phiên · Khóa và SQL'),
          ('Lập trình C#', '3 thẻ đến hạn · Khái niệm cơ bản'),
          ('REST API', '1 thẻ đến hạn · HTTP và tài nguyên'),
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            subtitle: Text(detail),
            trailing: RecallButton(
              'Ôn tập',
              outlined: true,
              onPressed: () => go(context, '/student/flashcards'),
            ),
          ),
      ]),
    ),
    if (s.flashcards.isEmpty)
      EmptyPanel(
        'Chưa có thẻ từ câu cần ôn',
        'Mở một câu sai, biên tập flashcard rồi lưu để bắt đầu lịch ôn.',
        action: RecallButton(
          'Xem phân tích lỗi',
          secondary: true,
          onPressed: () => go(context, '/student/results'),
        ),
      ),
    for (final c in s.flashcards)
      RecallCard(
        child: VStack([
          SectionTitle(c.front),
          Muted(
            s.isDemo
                ? '${c.id} · ${c.question.topic} · DOC-CSDL-001'
                : '${c.id} · ${c.question.topic}',
            small: true,
          ),
          Text(
            'Ôn tiếp: ${timeLabel(c.due)}',
            style: const TextStyle(
              color: RecallColors.green,
              fontWeight: FontWeight.w600,
            ),
          ),
          Pill(c.rating == null ? 'Đến hạn · Chưa ôn' : 'Đã ôn · ${c.rating}'),
          ActionGroup([
            RecallButton(
              'Ôn thẻ',
              secondary: true,
              onPressed: () {
                s.cardIndex = s.flashcards.indexOf(c);
                s.update();
                go(context, '/student/flashcards');
              },
            ),
            RecallButton(
              'Đến lượt ôn (mô phỏng)',
              outlined: true,
              onPressed: () {
                s.reviewAgain(c);
                go(context, '/student/flashcards');
              },
            ),
          ]),
        ]),
      ),
    const Muted(
      'Lịch mô phỏng: Học lại +1 phút · Khó +10 phút · Tốt +1 ngày · Dễ +4 ngày. Chưa sử dụng thuật toán hay thông báo sản xuất.',
      small: true,
    ),
  ], gap: 24);

  Widget _reviewCalendar(DemoStore s) {
    final today = DateUtils.dateOnly(s.now);
    final monthStart = DateTime(today.year, today.month);
    final firstDay = monthly ? monthStart : today;
    final firstMonday = DateTime(
      firstDay.year,
      firstDay.month,
      firstDay.day - firstDay.weekday + DateTime.monday,
    );
    final daysInMonth = DateUtils.getDaysInMonth(today.year, today.month);
    final rows = monthly ? (daysInMonth + monthStart.weekday + 5) ~/ 7 : 1;

    return RecallCard(
      minHeight: 0,
      padding: 16,
      child: VStack([
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SectionTitle('Tháng ${today.month}, ${today.year}', large: true),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Theo tuần')),
                ButtonSegment(value: true, label: Text('Theo tháng')),
              ],
              selected: {monthly},
              onSelectionChanged: (selection) =>
                  _refresh(() => monthly = selection.single),
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                foregroundColor: RecallColors.ink,
                selectedForegroundColor: RecallColors.green,
                selectedBackgroundColor: RecallColors.mint,
                side: const BorderSide(color: RecallColors.border),
              ),
            ),
          ],
        ),
        Row(
          children: [
            for (final label in const ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'])
              Expanded(
                child: Center(child: Muted(label, small: true)),
              ),
          ],
        ),
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var column = 0; column < DateTime.daysPerWeek; column++)
                Expanded(
                  child: _calendarDay(
                    s,
                    today,
                    DateTime(
                      firstMonday.year,
                      firstMonday.month,
                      firstMonday.day + row * DateTime.daysPerWeek + column,
                    ),
                  ),
                ),
            ],
          ),
        const Divider(height: 1),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Muted(
              'Hôm nay, ${dateLabel(today)} · ${s.dueCount} thẻ cần ôn',
              small: true,
            ),
            RecallButton(
              'Bắt đầu ôn tập',
              onPressed: () => go(context, '/student/flashcards'),
            ),
          ],
        ),
      ], gap: 8, crossAxisAlignment: CrossAxisAlignment.stretch),
    );
  }

  Widget _calendarDay(DemoStore s, DateTime today, DateTime date) {
    if (monthly && date.month != today.month) return const SizedBox.shrink();

    final isToday = DateUtils.isSameDay(date, today);
    final count = isToday
        ? s.dueCount
        : switch ((date.year, date.month, date.day)) {
            (2026, 11, 13) => 10,
            (2026, 11, 15) => 2,
            _ => 0,
          };
    final textColor = isToday ? Colors.white : RecallColors.ink;
    return Semantics(
      label: '${isToday ? 'Hôm nay, ' : ''}${dateLabel(date)} · $count thẻ',
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        constraints: BoxConstraints(
          minHeight: math.max(
            52.0,
            MediaQuery.textScalerOf(context).scale(36) + 12,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        decoration: BoxDecoration(
          color: isToday
              ? RecallColors.green
              : count > 0
              ? RecallColors.mint
              : RecallColors.background,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: VStack([
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${date.day}',
                style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
              ),
            ),
            if (count > 0)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$count',
                  style: TextStyle(
                    color: isToday ? Colors.white : RecallColors.green,
                    fontSize: 11,
                  ),
                ),
              ),
          ], gap: 1, crossAxisAlignment: CrossAxisAlignment.center),
        ),
      ),
    );
  }
}
