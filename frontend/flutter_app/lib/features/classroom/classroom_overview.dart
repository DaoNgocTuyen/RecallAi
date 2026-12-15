import 'package:flutter/material.dart';

import '../../design/recall_theme.dart';
import '../../widgets/recall_widgets.dart';
import 'classroom_api.dart';
import 'classroom_widgets.dart';

class CollectionHeading extends StatelessWidget {
  const CollectionHeading(this.title, this.count, {super.key, this.reload});
  final String title;
  final int count;
  final VoidCallback? reload;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Row(
          children: [
            Flexible(child: SectionTitle(title)),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: RecallColors.mint,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                '$count',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF075B50),
                ),
              ),
            ),
          ],
        ),
      ),
      if (reload != null) ...[
        IconButton(
          onPressed: reload,
          tooltip: 'Tải lại',
          icon: const Icon(Icons.refresh_rounded, color: RecallColors.green),
        ),
      ],
    ],
  );
}

class ClassEntry extends StatelessWidget {
  const ClassEntry(
    this.room, {
    super.key,
    required this.teacher,
    required this.onTap,
  });
  final Data room;
  final bool teacher;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = room.str('name');
    final description = room.str('description').trim();
    final owner = room.str('owner_name');
    return RecallCard(
      onTap: onTap,
      padding: 16,
      minHeight: 0,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: teacher ? RecallColors.cyan : RecallColors.mint,
            ),
            child: Icon(
              teacher ? Icons.co_present_outlined : Icons.school_outlined,
              color: const Color(0xFF07695B),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: VStack([
              Text(
                name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              if (description.isNotEmpty)
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: RecallColors.muted,
                  ),
                ),
              if (!teacher && owner.isNotEmpty)
                Muted('Giáo viên: $owner', small: true),
              if (teacher && description.isEmpty)
                const Muted('Bài tập và thành viên', small: true),
            ], gap: 4),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: RecallColors.muted),
        ],
      ),
    );
  }
}

class AssignmentBadge extends StatelessWidget {
  const AssignmentBadge(this.row, {super.key, required this.teacher});
  final Data row;
  final bool teacher;

  @override
  Widget build(BuildContext context) {
    final state = teacher
        ? row.str('results_published_at').isNotEmpty
              ? 'released'
              : row.str('closed_at').isNotEmpty
              ? 'closed'
              : 'unpublished'
        : row.str('student_state');
    final label = switch (state) {
      'unpublished' => 'Chưa công bố',
      'closed' => 'Đã đóng bài',
      _ => assignmentState(state),
    };
    final (icon, background, ink) = switch (state) {
      'in_progress' => (
        Icons.edit_outlined,
        const Color(0xFFFFF1D3),
        const Color(0xFF794604),
      ),
      'released' => (
        Icons.fact_check_outlined,
        RecallColors.mint,
        const Color(0xFF065F50),
      ),
      'available' => (
        Icons.play_circle_outline,
        RecallColors.mint,
        const Color(0xFF065F50),
      ),
      'submitted' => (
        Icons.task_alt_rounded,
        const Color(0xFFE6F0FF),
        const Color(0xFF224F84),
      ),
      'expired' => (
        Icons.event_busy_outlined,
        const Color(0xFFFCEBE8),
        const Color(0xFF8B3626),
      ),
      _ => (
        Icons.schedule_outlined,
        const Color(0xFFEDF3F1),
        const Color(0xFF435C55),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: ink),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.4,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AssignmentEntry extends StatelessWidget {
  const AssignmentEntry(
    this.row, {
    super.key,
    required this.onTap,
    this.teacher = false,
  });
  final Data row;
  final VoidCallback onTap;
  final bool teacher;

  @override
  Widget build(BuildContext context) => RecallCard(
    padding: 16,
    minHeight: 0,
    onTap: onTap,
    child: VStack([
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AssignmentBadge(row, teacher: teacher),
          Muted(
            "${kindLabel(row)} · ${row.integer('question_count')} câu",
            small: true,
          ),
        ],
      ),
      Row(
        children: [
          Expanded(
            child: VStack([
              SectionTitle(row.str('title')),
              if (row.str('classroom_name').isNotEmpty)
                Muted(row.str('classroom_name')),
            ], gap: 2),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.arrow_forward_rounded,
            color: RecallColors.green,
            size: 21,
          ),
        ],
      ),
      Row(
        children: [
          const Icon(Icons.event_outlined, size: 16, color: RecallColors.muted),
          const SizedBox(width: 7),
          Expanded(
            child: Muted(
              "Hạn nộp: ${classDate(context, row.str('due_at'))}",
              small: true,
            ),
          ),
        ],
      ),
    ], gap: 10),
  );
}

class ClassroomEmpty extends StatelessWidget {
  const ClassroomEmpty(this.title, this.hint, this.icon, {super.key});
  final String title, hint;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 22),
    decoration: BoxDecoration(
      color: const Color(0xFFECF8F4),
      borderRadius: BorderRadius.circular(18),
    ),
    child: VStack(
      [
        Icon(icon, color: RecallColors.green, size: 34),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 350),
          child: Muted(hint, textAlign: TextAlign.center),
        ),
      ],
      gap: 8,
      crossAxisAlignment: CrossAxisAlignment.center,
    ),
  );
}

/// Keep all destinations visible even with classroom counts on a narrow phone.
class ClassroomTabs extends StatelessWidget {
  const ClassroomTabs({
    super.key,
    required this.assignments,
    required this.members,
    required this.invites,
    required this.current,
    required this.onSelected,
  });

  final int assignments, members, invites;
  final String current;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: const Color(0xFFEBF5F1),
      borderRadius: BorderRadius.circular(16),
    ),
    child: EqualHeightRow(
      gap: 2,
      flex: const [10, 12, 10, 8],
      children: [
        for (final (label, count) in [
          ('Tổng quan', null),
          ('Bài được giao', assignments),
          ('Thành viên', members),
          ('Lời mời', invites),
        ])
          Semantics(
            selected: current == label,
            button: true,
            child: Material(
              color: current == label ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: () => onSelected(label),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 8,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (count == null)
                        Icon(
                          Icons.insights_rounded,
                          size: 24,
                          color: current == label
                              ? RecallColors.green
                              : RecallColors.muted,
                        )
                      else
                        Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: current == label
                                ? RecallColors.green
                                : RecallColors.muted,
                          ),
                        ),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          fontWeight: current == label
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: current == label
                              ? RecallColors.ink
                              : RecallColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
