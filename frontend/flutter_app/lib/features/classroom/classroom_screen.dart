import 'package:flutter/material.dart';

import '../../widgets/recall_widgets.dart';
import 'assignment_screen.dart';
import 'classroom_api.dart';
import 'classroom_dashboard.dart';
import 'classroom_overview.dart';
import 'classroom_widgets.dart';
import 'learner_insights.dart';

mixin ClassroomActions<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? issue;

  Future<void> action(Future<void> Function() work) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      issue = null;
    });
    try {
      await work();
    } on Exception catch (e) {
      if (mounted) setState(() => issue = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class ClassroomScreen extends StatelessWidget {
  const ClassroomScreen({
    super.key,
    required this.api,
    required this.teacher,
    this.assignmentsOnly = false,
  });
  final ClassroomApi api;
  final bool teacher, assignmentsOnly;
  @override
  Widget build(BuildContext context) => AppShell(
    title: teacher
        ? 'Lớp học'
        : assignmentsOnly
        ? 'Bài được giao'
        : 'Lớp của tôi',
    teacher: teacher,
    child: _ClassroomList(
      api: api,
      teacher: teacher,
      assignmentsOnly: assignmentsOnly,
    ),
  );
}

class _ClassroomList extends StatefulWidget {
  const _ClassroomList({
    required this.api,
    required this.teacher,
    required this.assignmentsOnly,
  });
  final ClassroomApi api;
  final bool teacher, assignmentsOnly;
  @override
  State<_ClassroomList> createState() => _ClassroomListState();
}

class _ClassroomListState extends State<_ClassroomList>
    with ClassroomActions<_ClassroomList> {
  ClassroomApi get api => widget.api;

  Future<({List<Data> rooms, List<Data> invites, List<Data> assignments})>
  fetch() async {
    final rooms = await api.list('/classrooms');
    final invites = !widget.teacher && !widget.assignmentsOnly
        ? await api.list('/me/classroom-invitations')
        : <Data>[];
    final assignments = widget.assignmentsOnly
        ? (await Future.wait(
            rooms.map(
              (room) async => [
                for (final row in await api.list(
                  '/classrooms/${room.str('id')}/assignments',
                ))
                  {...row, 'classroom_name': room.str('name')},
              ],
            ),
          )).expand((rows) => rows).toList()
        : <Data>[];
    return (rooms: rooms, invites: invites, assignments: assignments);
  }

  Future<void> create(VoidCallback reload) async {
    final value = await promptFields(context, 'Tạo lớp học', [
      field('Tên lớp', max: 120),
      field('Mô tả', lines: 3, max: 1000, required: false),
    ], save: 'Tạo lớp');
    if (value == null) return;
    await action(() async {
      final room = await api.post('/classrooms', {
        'name': value[0],
        'description': value[1],
      });
      if (!mounted) return;
      reload();
      await openRoom(room);
    });
  }

  Future<void> openRoom(Data room) => openClassPage<void>(
    context,
    room.str('name'),
    ClassDetails(api: api, room: room, teacher: widget.teacher),
    maxWidth: widget.teacher ? 1120 : 900,
  );

  Future<void> respond(Data invite, bool accept, VoidCallback reload) async {
    final decision = await confirmClassAction(
      context,
      title: accept ? 'Tham gia lớp?' : 'Từ chối lời mời?',
      description: accept
          ? 'Bạn sẽ tham gia lớp ${invite.str('classroom_name')}.'
          : 'Lời mời vào lớp ${invite.str('classroom_name')} sẽ không còn dùng được.',
      action: accept ? 'Tham gia' : 'Từ chối',
      danger: !accept,
    );
    if (!mounted || !decision) return;
    await action(() async {
      final room = await api.post(
        "/me/classroom-invitations/${invite.str('id')}/${accept ? 'accept' : 'decline'}",
      );
      if (!mounted) return;
      reload();
      if (accept) await openRoom(room);
    });
  }

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: fetch,
    show: (context, value, reload) {
      final pending = value.invites
          .where((r) => r.str('status') == 'pending')
          .toList();
      final assignments = value.assignments;
      final actionable = assignments
          .where(
            (a) => const {
              'in_progress',
              'available',
            }.contains(a.str('student_state')),
          )
          .length;
      final asTeacher = widget.teacher;
      return VStack([
        if (issue != null) InlineError(issue!),
        if (widget.assignmentsOnly) ...[
          CollectionHeading(
            'Tất cả bài tập',
            assignments.length,
            reload: reload,
          ),
          if (assignments.isEmpty)
            const ClassroomEmpty(
              'Chưa có bài được giao',
              'Khi giáo viên giao bài cho bạn, bài sẽ xuất hiện ở đây.',
              Icons.assignment_outlined,
            )
          else ...[
            if (actionable > 0)
              Muted('Bạn còn $actionable bài có thể làm ngay.'),
            AdaptiveGrid(
              [
                for (final row in assignments)
                  AssignmentEntry(
                    row,
                    onTap: () async {
                      await openClassPage<void>(
                        context,
                        row.str('title'),
                        StudentAssignment(api: api, initial: row),
                      );
                      if (mounted) reload();
                    },
                  ),
              ],
              columns: 2,
              minWidth: 320,
              gap: 14,
            ),
          ],
        ] else ...[
          if (asTeacher)
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: RecallButton(
                      'Tạo lớp học',
                      leading: const Icon(Icons.add_rounded, size: 20),
                      onPressed: busy ? null : () => create(reload),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Tải lại',
                  onPressed: busy ? null : reload,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            )
          else ...[
            CollectionHeading(
              'Lời mời vào lớp',
              pending.length,
              reload: busy ? null : reload,
            ),
            if (pending.isEmpty) const Muted('Không có lời mời đang chờ.'),
            for (final invite in pending)
              RecallCard(
                minHeight: 0,
                padding: 16,
                child: VStack([
                  Row(
                    children: [
                      const Icon(Icons.mark_email_unread_outlined, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SectionTitle(invite.str('classroom_name')),
                      ),
                    ],
                  ),
                  if (invite.str('owner_name').isNotEmpty)
                    Text("Giáo viên: ${invite.str('owner_name')}"),
                  Muted(
                    "Hết hạn ${classDate(context, invite.str('expires_at'))}",
                    small: true,
                  ),
                  ActionGroup([
                    RecallButton(
                      'Chấp nhận',
                      leading: const Icon(Icons.check_rounded, size: 18),
                      onPressed: busy
                          ? null
                          : () => respond(invite, true, reload),
                    ),
                    RecallButton(
                      'Từ chối',
                      outlined: true,
                      onPressed: busy
                          ? null
                          : () => respond(invite, false, reload),
                    ),
                  ], spacing: 10),
                ], gap: 10),
              ),
          ],
          CollectionHeading(
            asTeacher ? 'Lớp đang quản lý' : 'Lớp đã tham gia',
            value.rooms.length,
          ),
          if (value.rooms.isEmpty)
            ClassroomEmpty(
              'Chưa có lớp học',
              asTeacher
                  ? 'Tạo lớp, sau đó mời học sinh bằng địa chỉ Gmail.'
                  : pending.isEmpty
                  ? 'Giáo viên cần mời đúng email tài khoản của bạn.'
                  : 'Chấp nhận lời mời ở trên để vào lớp và nhận bài tập.',
              Icons.school_outlined,
            )
          else
            AdaptiveGrid(
              [
                for (final room in value.rooms)
                  ClassEntry(
                    room,
                    teacher: asTeacher,
                    onTap: busy ? null : () => openRoom(room),
                  ),
              ],
              columns: 2,
              minWidth: 300,
              gap: 14,
            ),
        ],
      ], gap: 14);
    },
  );
}

class ClassDetails extends StatefulWidget {
  const ClassDetails({
    super.key,
    required this.api,
    required this.room,
    required this.teacher,
  });
  final ClassroomApi api;
  final Data room;
  final bool teacher;
  @override
  State<ClassDetails> createState() => _ClassDetailsState();
}

class _ClassDetailsState extends State<ClassDetails>
    with ClassroomActions<ClassDetails> {
  ClassroomApi get api => widget.api;
  String get path => "/classrooms/${widget.room.str('id')}";
  late String tab = widget.teacher ? 'Tổng quan' : 'Bài được giao';

  Future<({List<Data> assignments, List<Data> invited, List<Data> members})>
  fetch() async {
    final assignments = api.list('$path/assignments');
    final invited = widget.teacher
        ? api.list('$path/invitations')
        : Future.value(<Data>[]);
    final members = widget.teacher
        ? api.list('$path/members')
        : Future.value(<Data>[]);
    final all = await Future.wait([assignments, invited, members]);
    return (assignments: all[0], invited: all[1], members: all[2]);
  }

  Future<void> invite(VoidCallback reload) async {
    final value = await promptFields(
      context,
      'Mời bằng Gmail',
      [field('Gmail', max: 254)],
      save: 'Tạo lời mời',
      help:
          'RecallAI không gửi thư. Học sinh dùng đúng Gmail đã xác minh để thấy và chấp nhận lời mời.',
    );
    if (!mounted || value == null) return;
    if (!RegExp(
      r'^[^\s@]+@gmail\.com$',
      caseSensitive: false,
    ).hasMatch(value.single)) {
      setState(() => issue = 'Hãy nhập địa chỉ Gmail hợp lệ.');
      return;
    }
    await action(() async {
      await api.post('$path/invitations', {
        'email': value.single.toLowerCase(),
      });
      if (!mounted) return;
      setState(() => tab = 'Lời mời');
      reload();
    });
  }

  Future<void> revoke(Data row, VoidCallback reload) async {
    final ok = await confirmClassAction(
      context,
      title: 'Thu hồi lời mời?',
      description: "${row.str('email')} sẽ không thể dùng lời mời này.",
      action: 'Thu hồi',
      danger: true,
    );
    if (!mounted || !ok) return;
    await action(() async {
      await api.post("$path/invitations/${row.str('id')}/revoke");
      if (mounted) reload();
    });
  }

  @override
  Widget build(BuildContext context) => LoadPane(
    fetch: fetch,
    show: (context, value, reload) => VStack([
      if (!widget.teacher && widget.room.str('description').isNotEmpty)
        Muted(widget.room.str('description')),
      if (!widget.teacher && widget.room.str('owner_name').isNotEmpty)
        Muted("Giáo viên: ${widget.room.str('owner_name')}"),
      if (widget.teacher)
        ActionGroup([
          if (widget.room.str('description').isNotEmpty)
            Muted(widget.room.str('description')),
          RecallButton(
            'Giao bài',
            leading: const Icon(Icons.assignment_add, size: 19),
            onPressed: busy
                ? null
                : () async {
                    final assigned = await openClassPage<bool>(
                      context,
                      'Giao bài cho lớp',
                      AssignmentBuilder(
                        api: api,
                        room: widget.room,
                        chooseExam: true,
                      ),
                    );
                    if (mounted && assigned == true) reload();
                  },
          ),
          RecallButton(
            'Mời bằng Gmail',
            leading: const Icon(Icons.person_add_alt_1_outlined, size: 19),
            outlined: true,
            onPressed: busy ? null : () => invite(reload),
          ),
        ]),
      if (issue != null) InlineError(issue!),
      if (widget.teacher)
        ClassroomTabs(
          assignments: value.assignments.length,
          members: value.members.length,
          invites: value.invited.length,
          current: tab,
          onSelected: (name) => setState(() => tab = name),
        )
      else
        CollectionHeading(
          'Bài được giao',
          value.assignments.length,
          reload: reload,
        ),
      if (widget.teacher && tab == 'Tổng quan')
        ClassroomDashboard(api: api, room: widget.room),
      if (tab == 'Bài được giao') ...[
        if (value.assignments.isEmpty)
          ClassroomEmpty(
            'Chưa có bài được giao.',
            widget.teacher
                ? 'Chọn Giao bài để lấy câu hỏi từ ngân hàng đề.'
                : 'Bài tập và bài kiểm tra của lớp sẽ xuất hiện ở đây.',
            Icons.assignment_outlined,
          ),
        for (final a in value.assignments)
          AssignmentEntry(
            a,
            teacher: widget.teacher,
            onTap: () async {
              await openClassPage<void>(
                context,
                a.str('title'),
                widget.teacher
                    ? TeacherAssignment(api: api, initial: a, room: widget.room)
                    : StudentAssignment(api: api, initial: a),
              );
              if (mounted) reload();
            },
          ),
      ],
      if (widget.teacher && tab == 'Thành viên') ...[
        if (value.members.isEmpty) const Muted('Chưa có thành viên.'),
        if (value.members.any((m) => m.str('status') == 'active'))
          const Muted('Chọn học sinh để xem đánh giá và lịch sử làm bài.'),
        for (final member in value.members)
          ClassTile(
            member.str('full_name'),
            detail: member.str('status') == 'active'
                ? "Tham gia ${classDate(context, member.str('joined_at'))}"
                : 'Không còn trong lớp',
            onTap:
                member.str('status') != 'active' ||
                    member.str('student_id').isEmpty
                ? null
                : () => openLearnerInsights(
                    context,
                    api: api,
                    room: widget.room,
                    learner: member,
                  ),
          ),
      ],
      if (tab == 'Lời mời') ...[
        if (value.invited.isEmpty) const Muted('Chưa có lời mời.'),
        for (final row in value.invited)
          ClassTile(
            row.str('email'),
            detail: switch (row.str('status')) {
              'pending' =>
                "Đang chờ · Hết hạn ${classDate(context, row.str('expires_at'))}",
              'accepted' => 'Đã chấp nhận',
              'revoked' => 'Đã thu hồi',
              'declined' => 'Đã từ chối',
              'expired' => 'Đã hết hạn',
              _ => 'Không hoạt động',
            },
            extra: row.str('status') == 'pending'
                ? RecallButton(
                    'Thu hồi',
                    outlined: true,
                    onPressed: busy ? null : () => revoke(row, reload),
                  )
                : null,
          ),
      ],
    ]),
  );
}
