import 'package:flutter/material.dart';

import '../../widgets/recall_widgets.dart';
import 'classroom_api.dart';
import 'classroom_screen.dart';
import 'classroom_widgets.dart';

class AssignmentBuilder extends StatefulWidget {
  const AssignmentBuilder({
    super.key,
    required this.api,
    this.room,
    this.examSummary,
    this.chooseExam = false,
    this.suggestedExamItemIds = const [],
  });
  final ClassroomApi api;
  final Data? room, examSummary;
  final bool chooseExam;
  final List<String> suggestedExamItemIds;

  @override
  State<AssignmentBuilder> createState() => _AssignmentBuilderState();
}

class _AssignmentBuilderState extends State<AssignmentBuilder>
    with ClassroomActions<AssignmentBuilder> {
  late String? roomId = widget.room?['id'] as String?;
  late String? examId = widget.examSummary?['id'] as String?;
  late String title = widget.examSummary?.str('title') ?? '';
  String kind = 'homework';
  DateTime? opens, due;
  bool reveal = false, subset = false;
  late final selected = widget.suggestedExamItemIds.toSet();
  Data? pending;
  String? pendingPath;

  @override
  void initState() {
    super.initState();
    subset = selected.isNotEmpty;
  }

  Future<void> chooseTime(bool opening) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(now.year + 3, now.month, now.day),
      initialDate: (opening ? opens : due) ?? now,
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime((opening ? opens : due) ?? now),
    );
    if (!mounted || time == null) return;
    final value = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (opening) {
        opens = value;
      } else {
        due = value;
      }
    });
  }

  Future<void> assign(Data exam) async {
    if (pending != null) {
      await send();
      return;
    }
    final items = exam
        .rows('items')
        .where((row) => !subset || selected.contains(row.str('id')))
        .toList();
    final clean = title.trim().isEmpty ? exam.str('title') : title.trim();
    if (roomId == null ||
        items.isEmpty ||
        clean.isEmpty ||
        clean.runes.length > 200 ||
        due == null ||
        !due!.isAfter(opens ?? DateTime.now())) {
      setState(
        () => issue =
            'Chọn lớp, ít nhất một câu và hạn nộp sau giờ mở bài. Tên bài tối đa 200 ký tự.',
      );
      return;
    }
    final missing = items
        .where((row) => row.str('correct_choice_id').isEmpty)
        .map((row) => row.integer('position'))
        .toList();
    if (missing.isNotEmpty) {
      setState(
        () => issue =
            "Câu ${missing.join(', ')} chưa có đáp án. Sửa đề hoặc bỏ chọn các câu này.",
      );
      return;
    }
    final classPath = '/classrooms/$roomId';
    final body = <String, dynamic>{
      'exam_id': exam.str('id'),
      'exam_revision': exam.integer('revision'),
      if (subset) 'exam_item_ids': [for (final row in items) row.str('id')],
      'title': clean,
      'kind': kind,
      if (opens != null) 'opens_at': opens!.toUtc().toIso8601String(),
      'due_at': due!.toUtc().toIso8601String(),
      'attempt_limit': 1,
      'answer_visibility': reveal ? 'after_close_and_publish' : 'never',
      'publish_key': publishKey(),
    };
    var approved = false;
    await action(() async {
      final classroom = widget.room ?? await widget.api.get(classPath);
      final members = await widget.api.list('$classPath/members');
      if (!mounted) return;
      final count = members
          .where((row) => row.str('status') == 'active')
          .length;
      if (count == 0) {
        setState(
          () => issue =
              'Lớp chưa có thành viên đã chấp nhận. Hãy chờ học sinh tham gia trước khi giao bài.',
        );
        return;
      }
      final deadline = classDate(context, body.str('due_at'));
      approved = await confirmClassAction(
        context,
        title: 'Giao bài cho lớp?',
        description:
            "Lớp: ${classroom.str('name')}\nBài giao: $clean · ${items.length} câu\nHạn nộp: $deadline\n\n"
            "$count thành viên đang hoạt động khi kiểm tra. Bài được giao cho thành viên hoạt động lúc xác nhận; lời mời chưa chấp nhận và học sinh vào lớp sau không nhận bài này.",
        action: 'Xác nhận giao bài',
      );
    });
    if (!mounted || !approved) return;
    pendingPath = '$classPath/assignments';
    pending = body;
    await send();
  }

  Future<void> send() => action(() async {
    try {
      await widget.api.post(pendingPath!, pending!);
    } on ClassroomFailure catch (e) {
      // An ambiguous transport/server error might have committed. Retry identical body.
      if (e.status >= 400 && e.status < 500) {
        pending = null;
        pendingPath = null;
      }
      rethrow;
    }
    if (mounted) Navigator.pop(context, true);
  });

  @override
  Widget build(BuildContext context) => VStack([
    if (widget.room == null)
      LoadPane(
        fetch: () => widget.api.list('/classrooms'),
        show: (context, rows, _) => VStack([
          if (rows.isEmpty) const Muted('Hãy tạo lớp và mời thành viên trước.'),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: roomId,
            decoration: const InputDecoration(labelText: 'Chọn lớp'),
            items: [
              for (final r in rows)
                DropdownMenuItem(
                  value: r.str('id'),
                  child: Text(r.str('name'), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: busy || pending != null
                ? null
                : (id) => setState(() => roomId = id),
          ),
        ]),
      ),
    if (widget.chooseExam)
      LoadPane(
        fetch: () => widget.api.list('/exams'),
        show: (context, rows, _) => VStack([
          if (rows.isEmpty)
            const Muted('Ngân hàng đề chưa có đề. Tạo đề trước khi giao bài.'),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: examId,
            decoration: const InputDecoration(labelText: 'Chọn đề'),
            items: [
              for (final r in rows)
                DropdownMenuItem(
                  value: r.str('id'),
                  child: Text(r.str('title'), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: busy || pending != null
                ? null
                : (id) => setState(() {
                    examId = id;
                    selected.clear();
                    subset = false;
                  }),
          ),
        ]),
      ),
    if (examId case final id?)
      LoadPane(
        key: ValueKey(id),
        fetch: () => widget.api.get('/exams/$id'),
        show: (context, exam, reload) => VStack([
          SectionTitle(exam.str('title')),
          RecallField(
            'Tên bài giao',
            hint: 'Để trống để dùng tên đề',
            initial: title,
            readOnly: busy || pending != null,
            onChanged: (value) => title = value,
          ),
          ActionGroup([
            for (final k in ['homework', 'quiz'])
              ChoiceChip(
                label: Text(k == 'homework' ? 'Bài tập' : 'Kiểm tra'),
                selected: kind == k,
                onSelected: busy || pending != null
                    ? null
                    : (_) => setState(() => kind = k),
              ),
          ]),
          ActionGroup([
            RecallButton(
              opens == null
                  ? 'Mở ngay khi giao'
                  : classDate(context, opens!.toIso8601String()),
              outlined: true,
              onPressed: busy || pending != null
                  ? null
                  : () => chooseTime(true),
            ),
            if (opens != null)
              TextButton(
                onPressed: busy || pending != null
                    ? null
                    : () => setState(() => opens = null),
                child: const Text('Mở ngay'),
              ),
            RecallButton(
              due == null
                  ? 'Chọn hạn nộp'
                  : "Hạn: ${classDate(context, due!.toIso8601String())}",
              outlined: true,
              onPressed: busy || pending != null
                  ? null
                  : () => chooseTime(false),
            ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Chỉ giao câu đã chọn'),
            value: subset,
            onChanged: busy || pending != null
                ? null
                : (value) => setState(() => subset = value),
          ),
          if (subset)
            for (final item in exam.rows('items'))
              CheckboxListTile(
                value: selected.contains(item.str('id')),
                title: Text(
                  "Câu ${item.integer('position')} · ${itemPreview(item)}",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  item.str('correct_choice_id').isEmpty
                      ? 'Chưa có đáp án'
                      : 'Có đáp án',
                ),
                onChanged: busy || pending != null
                    ? null
                    : (value) => setState(() {
                        final id = item.str('id');
                        if (value == true) {
                          selected.add(id);
                        } else {
                          selected.remove(id);
                        }
                      }),
              ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Cho xem đáp án sau khi đóng bài và công bố'),
            subtitle: const Text(
              'Mặc định chỉ hiện điểm và nhận xét sau công bố.',
            ),
            value: reveal,
            onChanged: busy || pending != null
                ? null
                : (value) => setState(() => reveal = value),
          ),
          if (issue != null) InlineError(issue!),
          RecallButton(
            busy
                ? 'Đang xử lý…'
                : pending == null
                ? 'Giao bài'
                : 'Thử lại cùng yêu cầu',
            onPressed: busy ? null : () => assign(exam),
          ),
          if (pending == null && !busy)
            RecallButton('Tải lại đề', outlined: true, onPressed: reload),
        ]),
      ),
  ]);
}
