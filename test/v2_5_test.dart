import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/navigation/planner_shell.dart';
import 'package:kaamdown/app/navigation/planner_tabs.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/ask/ask_models.dart';
import 'package:kaamdown/features/ask/ask_page.dart';
import 'package:kaamdown/features/mascot/mascot_widget.dart';
import 'package:kaamdown/features/settings/alarm_ringing_view.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/settings/reminder_control.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/today/models/today_task.dart';
import 'package:kaamdown/features/today/screens/today_screen.dart';
import 'package:kaamdown/features/today/widgets/voice_handover_hero.dart';
import 'package:kaamdown/features/workspaces/workspace_members_page.dart';
import 'package:kaamdown/features/workspaces/workspace_models.dart';
import 'package:kaamdown/features/workspaces/workspace_repository.dart';
import 'package:kaamdown/features/workspaces/workspace_scope.dart';
import 'package:kaamdown/features/workspaces/workspaces_page.dart';
import 'package:material_ui/material_ui.dart';

import 'test_channels.dart';
import 'test_settle.dart';

const _previewDir = String.fromEnvironment('PREVIEW_DIR');

class _MemoryWorkspaceRepo implements WorkspaceRepository {
  _MemoryWorkspaceRepo(this.ownerId);

  @override
  final String ownerId;

  final List<Workspace> workspaces = [];
  final Map<String, List<WorkspaceMember>> members = {};
  final Map<String, List<WorkspaceInvitation>> invites = {};
  final Map<String, List<SharedTask>> tasks = {};
  final Map<String, List<SharedChecklist>> checklists = {};
  final Map<String, List<SharedChecklistItem>> checklistItems = {};
  final List<MemberAlias> aliases = [];
  final List<OwnershipTransfer> transfers = [];
  final Map<String, Uint8List> logos = {};
  int _seq = 0;

  String _next(String prefix) => '$prefix-${++_seq}';

  @override
  Future<List<Workspace>> listWorkspaces() async => [...workspaces];

  @override
  Future<Workspace> createWorkspace({
    required String name,
    required WorkspaceKind kind,
    required String displayName,
    required String handle,
  }) async {
    final ws = Workspace(
      id: _next('ws'),
      name: name,
      kind: kind,
      ownerId: ownerId,
      createdAt: DateTime.utc(2026, 12, 28, 12),
    );
    workspaces.add(ws);
    members[ws.id] = [
      WorkspaceMember(
        workspaceId: ws.id,
        userId: ownerId,
        role: 'owner',
        displayName: displayName,
        handle: handle,
      ),
    ];
    tasks[ws.id] = [];
    checklists[ws.id] = [];
    invites[ws.id] = [];
    return ws;
  }

  @override
  Future<List<WorkspaceMember>> listMembers(String workspaceId) async => [
    ...?members[workspaceId],
  ];

  @override
  Future<void> removeMember(String workspaceId, String userId) async {
    await leaveOrRemoveMember(workspaceId, targetUserId: userId);
  }

  @override
  Future<void> deleteWorkspace(String workspaceId) async {
    workspaces.removeWhere((w) => w.id == workspaceId);
    members.remove(workspaceId);
    tasks.remove(workspaceId);
    invites.remove(workspaceId);
    checklists.remove(workspaceId);
  }

  @override
  Future<CreatedInvite> createInvite(
    String workspaceId, {
    int ttlHours = 168,
  }) async => CreatedInvite(
    id: _next('inv'),
    code: 'JOIN2026',
    expiresAt: DateTime.utc(2027, 1, 4),
  );

  @override
  Future<List<WorkspaceInvitation>> listInvites(String workspaceId) async => [
    ...?invites[workspaceId],
  ];

  @override
  Future<InvitePreview> previewInvite(String code) =>
      throw UnimplementedError();

  @override
  Future<String?> respondInvite({
    required String code,
    required bool accept,
    required String displayName,
    required String handle,
  }) => throw UnimplementedError();

  @override
  Future<void> revokeInvite(String inviteId) async {}

  @override
  Future<List<SharedTask>> listTasks(String workspaceId) async => [
    ...?tasks[workspaceId],
  ];

  @override
  Future<SharedTask> sendTask({
    required String workspaceId,
    required String? assigneeId,
    required String title,
    String? notes,
    String? dueDate,
    DateTime? dueAt,
  }) async {
    final created = SharedTask(
      id: _next('st'),
      workspaceId: workspaceId,
      senderId: ownerId,
      assigneeId: assigneeId,
      title: title,
      notes: notes,
      dueDate: dueDate,
      dueAt: dueAt,
      state: assigneeId == null
          ? SharedTaskState.unassigned
          : SharedTaskState.pending,
      isDone: false,
      revision: 1,
      createdAt: DateTime.utc(2026, 12, 28, 12),
      updatedAt: DateTime.utc(2026, 12, 28, 12),
    );
    tasks.putIfAbsent(workspaceId, () => []).add(created);
    return created;
  }

  @override
  Future<SharedTask> respondTask(
    SharedTask task,
    SharedTaskAction action, {
    String? dueDate,
    DateTime? dueAt,
  }) async => task;

  @override
  Future<SharedTask> setTaskDone(SharedTask task, bool done) async => task;

  @override
  Future<List<SharedChecklist>> listChecklists(String workspaceId) async => [
    ...?checklists[workspaceId],
  ];

  @override
  Future<SharedChecklist> createChecklist(String workspaceId, String title) =>
      throw UnimplementedError();

  @override
  Future<List<SharedChecklistItem>> listChecklistItems(
    String checklistId,
  ) async => [...?checklistItems[checklistId]];

  @override
  Future<SharedChecklistItem> addChecklistItem({
    required String workspaceId,
    required String checklistId,
    required String title,
  }) => throw UnimplementedError();

  @override
  Future<SharedChecklistItem> claimItem(String itemId) =>
      throw UnimplementedError();

  @override
  Future<SharedChecklistItem> releaseItem(String itemId) =>
      throw UnimplementedError();

  @override
  Future<SharedChecklistItem> setItemDone(String itemId, bool done) =>
      throw UnimplementedError();

  @override
  Future<Uint8List?> downloadLogo(String workspaceId, String path) async =>
      logos[workspaceId];

  @override
  Future<Workspace> replaceLogo(
    String workspaceId,
    Uint8List bytes,
    String mimeType, {
    String? previousPath,
  }) async {
    logos[workspaceId] = bytes;
    final idx = workspaces.indexWhere((w) => w.id == workspaceId);
    final old = workspaces[idx];
    final updated = Workspace(
      id: old.id,
      name: old.name,
      kind: old.kind,
      ownerId: old.ownerId,
      createdAt: old.createdAt,
      logoPath: '$workspaceId/logo_${++_seq}.png',
      logoMimeType: mimeType,
      logoUpdatedAt: DateTime.utc(2026, 12, 28, 12),
    );
    workspaces[idx] = updated;
    return updated;
  }

  @override
  Future<Workspace> removeLogo(String workspaceId, {String? path}) async {
    logos.remove(workspaceId);
    final idx = workspaces.indexWhere((w) => w.id == workspaceId);
    final old = workspaces[idx];
    final updated = Workspace(
      id: old.id,
      name: old.name,
      kind: old.kind,
      ownerId: old.ownerId,
      createdAt: old.createdAt,
    );
    workspaces[idx] = updated;
    return updated;
  }

  @override
  Future<List<MemberAlias>> listAliases(String workspaceId) async => aliases
      .where((a) => a.workspaceId == workspaceId && a.viewerId == ownerId)
      .toList();

  @override
  Future<MemberAlias> addAlias(
    String workspaceId,
    String targetUserId,
    String alias,
  ) async {
    final norm = normalizeMemberAlias(alias);
    final current = aliases
        .where(
          (a) =>
              a.workspaceId == workspaceId &&
              a.viewerId == ownerId &&
              a.targetUserId == targetUserId,
        )
        .toList();
    if (current.length >= maxMemberAliasesPerTarget) {
      throw StateError('Max 5 aliases per member');
    }
    if (current.any((a) => a.normalizedAlias == norm)) {
      throw StateError('Duplicate alias');
    }
    final created = MemberAlias(
      id: _next('al'),
      workspaceId: workspaceId,
      viewerId: ownerId,
      targetUserId: targetUserId,
      alias: alias.trim(),
      normalizedAlias: norm,
    );
    aliases.add(created);
    return created;
  }

  @override
  Future<MemberAlias> updateAlias(String aliasId, String alias) async {
    final idx = aliases.indexWhere((a) => a.id == aliasId);
    final old = aliases[idx];
    final updated = MemberAlias(
      id: old.id,
      workspaceId: old.workspaceId,
      viewerId: old.viewerId,
      targetUserId: old.targetUserId,
      alias: alias.trim(),
      normalizedAlias: normalizeMemberAlias(alias),
    );
    aliases[idx] = updated;
    return updated;
  }

  @override
  Future<void> deleteAlias(String aliasId) async {
    aliases.removeWhere((a) => a.id == aliasId);
  }

  @override
  Future<SharedTask> claimUnassignedTask(SharedTask task) async {
    final list = tasks[task.workspaceId]!;
    final idx = list.indexWhere((t) => t.id == task.id);
    if (list[idx].state != SharedTaskState.unassigned) {
      throw StateError('Already claimed');
    }
    final claimed = SharedTask(
      id: task.id,
      workspaceId: task.workspaceId,
      senderId: task.senderId,
      assigneeId: ownerId,
      title: task.title,
      notes: task.notes,
      dueDate: task.dueDate,
      dueAt: task.dueAt,
      state: SharedTaskState.accepted,
      isDone: false,
      revision: task.revision + 1,
      createdAt: task.createdAt,
      updatedAt: DateTime.utc(2026, 12, 28, 12),
    );
    list[idx] = claimed;
    return claimed;
  }

  @override
  Future<SharedTask> reassignUnassignedTask(
    SharedTask task,
    String assigneeId,
  ) async {
    final list = tasks[task.workspaceId]!;
    final idx = list.indexWhere((t) => t.id == task.id);
    final reassigned = SharedTask(
      id: task.id,
      workspaceId: task.workspaceId,
      senderId: ownerId,
      assigneeId: assigneeId,
      title: task.title,
      notes: task.notes,
      dueDate: task.dueDate,
      dueAt: task.dueAt,
      state: SharedTaskState.pending,
      isDone: false,
      revision: task.revision + 1,
      createdAt: task.createdAt,
      updatedAt: DateTime.utc(2026, 12, 28, 12),
    );
    list[idx] = reassigned;
    return reassigned;
  }

  @override
  Future<DepartureConsequencePreview> previewDeparture(
    String workspaceId, {
    String? targetUserId,
  }) async {
    final uid = targetUserId ?? ownerId;
    final list = tasks[workspaceId] ?? const <SharedTask>[];
    final items = [
      for (final c in checklists[workspaceId] ?? const <SharedChecklist>[])
        ...?checklistItems[c.id],
    ];
    final ws = workspaces.firstWhere((w) => w.id == workspaceId);
    return DepartureConsequencePreview(
      workspaceId: workspaceId,
      targetUserId: uid,
      isOwner: ws.ownerId == uid,
      unassignedTasksCount: list
          .where(
            (t) =>
                t.state == SharedTaskState.accepted &&
                t.assigneeId == uid &&
                !t.isDone,
          )
          .length,
      releasedClaimsCount: items
          .where((i) => i.claimedBy == uid && !i.isDone)
          .length,
      closedRequestsCount: list
          .where(
            (t) =>
                (t.state == SharedTaskState.pending ||
                    t.state == SharedTaskState.negotiating) &&
                (t.assigneeId == uid || t.senderId == uid),
          )
          .length,
      removedAliasesCount: aliases
          .where(
            (a) =>
                a.workspaceId == workspaceId &&
                (a.viewerId == uid || a.targetUserId == uid),
          )
          .length,
      digest: 'digest-$uid-${list.length}',
    );
  }

  @override
  Future<DepartureConsequencePreview> leaveOrRemoveMember(
    String workspaceId, {
    String? targetUserId,
    String? expectedDigest,
  }) async {
    final uid = targetUserId ?? ownerId;
    final preview = await previewDeparture(workspaceId, targetUserId: uid);
    final list = tasks[workspaceId] ?? [];
    for (var i = 0; i < list.length; i++) {
      final t = list[i];
      if ((t.state == SharedTaskState.pending ||
              t.state == SharedTaskState.negotiating) &&
          t.assigneeId == uid) {
        list[i] = SharedTask(
          id: t.id,
          workspaceId: t.workspaceId,
          senderId: t.senderId,
          assigneeId: t.assigneeId,
          title: t.title,
          state: SharedTaskState.declined,
          isDone: t.isDone,
          revision: t.revision + 1,
          createdAt: t.createdAt,
          updatedAt: t.updatedAt,
        );
      } else if ((t.state == SharedTaskState.pending ||
              t.state == SharedTaskState.negotiating) &&
          t.senderId == uid) {
        list[i] = SharedTask(
          id: t.id,
          workspaceId: t.workspaceId,
          senderId: t.senderId,
          assigneeId: t.assigneeId,
          title: t.title,
          state: SharedTaskState.withdrawn,
          isDone: t.isDone,
          revision: t.revision + 1,
          createdAt: t.createdAt,
          updatedAt: t.updatedAt,
        );
      } else if (t.state == SharedTaskState.accepted &&
          t.assigneeId == uid &&
          !t.isDone) {
        list[i] = SharedTask(
          id: t.id,
          workspaceId: t.workspaceId,
          senderId: t.senderId,
          assigneeId: null,
          title: t.title,
          dueDate: t.dueDate,
          dueAt: t.dueAt,
          state: SharedTaskState.unassigned,
          isDone: false,
          revision: t.revision + 1,
          createdAt: t.createdAt,
          updatedAt: t.updatedAt,
        );
      }
    }
    aliases.removeWhere(
      (a) =>
          a.workspaceId == workspaceId &&
          (a.viewerId == uid || a.targetUserId == uid),
    );
    members[workspaceId]?.removeWhere((m) => m.userId == uid);
    return preview;
  }

  @override
  Future<WorkspaceDeletionPreview> previewDeletion(String workspaceId) async =>
      WorkspaceDeletionPreview(
        workspaceId: workspaceId,
        memberCount: members[workspaceId]?.length ?? 1,
        sharedTasksCount: tasks[workspaceId]?.length ?? 0,
        checklistsCount: checklists[workspaceId]?.length ?? 0,
        activeInvitesCount: invites[workspaceId]?.length ?? 0,
        hasLogo: logos.containsKey(workspaceId),
      );

  @override
  Future<List<OwnershipTransfer>> listTransfers(String workspaceId) async =>
      transfers.where((t) => t.workspaceId == workspaceId).toList();

  @override
  Future<List<OwnershipTransfer>> listIncomingTransfers() async => transfers
      .where(
        (t) =>
            t.toUserId == ownerId &&
            t.status == OwnershipTransferStatus.pending,
      )
      .toList();

  @override
  Future<OwnershipTransfer> requestTransfer(
    String workspaceId,
    String toUserId,
  ) async {
    final tr = OwnershipTransfer(
      id: _next('tr'),
      workspaceId: workspaceId,
      fromOwnerId: ownerId,
      toUserId: toUserId,
      status: OwnershipTransferStatus.pending,
      createdAt: DateTime.utc(2026, 12, 28, 12),
      expiresAt: DateTime.utc(2027, 1, 4, 12),
    );
    transfers.add(tr);
    return tr;
  }

  @override
  Future<OwnershipTransfer> cancelTransfer(String transferId) async {
    final idx = transfers.indexWhere((t) => t.id == transferId);
    final old = transfers[idx];
    final cancelled = OwnershipTransfer(
      id: old.id,
      workspaceId: old.workspaceId,
      fromOwnerId: old.fromOwnerId,
      toUserId: old.toUserId,
      status: OwnershipTransferStatus.cancelled,
      createdAt: old.createdAt,
      expiresAt: old.expiresAt,
      resolvedAt: DateTime.utc(2026, 12, 28, 13),
    );
    transfers[idx] = cancelled;
    return cancelled;
  }

  @override
  Future<OwnershipTransfer> respondTransfer(
    String transferId,
    bool accept,
  ) async {
    final idx = transfers.indexWhere((t) => t.id == transferId);
    final old = transfers[idx];
    if (accept) {
      final wIdx = workspaces.indexWhere((w) => w.id == old.workspaceId);
      final w = workspaces[wIdx];
      workspaces[wIdx] = Workspace(
        id: w.id,
        name: w.name,
        kind: w.kind,
        ownerId: old.toUserId,
        createdAt: w.createdAt,
      );
      final mems = members[old.workspaceId]!;
      for (var i = 0; i < mems.length; i++) {
        mems[i] = WorkspaceMember(
          workspaceId: mems[i].workspaceId,
          userId: mems[i].userId,
          role: mems[i].userId == old.toUserId ? 'owner' : 'member',
          displayName: mems[i].displayName,
          handle: mems[i].handle,
        );
      }
    }
    final updated = OwnershipTransfer(
      id: old.id,
      workspaceId: old.workspaceId,
      fromOwnerId: old.fromOwnerId,
      toUserId: old.toUserId,
      status: accept
          ? OwnershipTransferStatus.accepted
          : OwnershipTransferStatus.declined,
      createdAt: old.createdAt,
      expiresAt: old.expiresAt,
      resolvedAt: DateTime.utc(2026, 12, 28, 13),
    );
    transfers[idx] = updated;
    return updated;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadTestFonts);
  setUp(installOptionalChannelMocks);
  tearDown(clearOptionalChannelMocks);

  final now = DateTime(2026, 12, 28, 14, 30);

  Future<void> savePreview(WidgetTester tester, String name) async {
    if (_previewDir.isEmpty) return;
    final root = tester.view;
    final boundary = find.byType(RepaintBoundary).first;
    final ro = tester.renderObject(boundary) as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await ro.toImage(pixelRatio: root.devicePixelRatio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      final dir = Directory(_previewDir);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(data.buffer.asUint8List(), flush: true);
    });
  }

  Widget wrap(
    Widget child, {
    ThemeMode mode = ThemeMode.light,
    Size size = const Size(390, 844),
    double textScale = 1.0,
    bool disableAnimations = false,
  }) => MediaQuery(
    data: MediaQueryData(
      size: size,
      textScaler: TextScaler.linear(textScale),
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: HoneyPot.theme,
      darkTheme: HoneyPot.darkTheme,
      themeMode: mode,
      home: RepaintBoundary(child: child),
    ),
  );

  testWidgets(
    'V2.5-01 Voice-first Today handover, scroll shortcut & supportive mascot',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      var voiceCalls = 0;
      var addCalls = 0;
      final micKey = GlobalKey();

      final manyTasks = [
        for (var i = 0; i < 18; i++)
          TodayTask(
            i == 0 ? 'Collect printouts' : 'Task item $i',
            time: i == 0 ? const TimeOfDay(hour: 17, minute: 30) : null,
            done: false,
          ),
      ];

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: TodayScreen(
              tasks: manyTasks,
              name: 'Demouser',
              fixedTime: now,
              onViewAll: () {},
              onVoice: () => voiceCalls++,
              onAdd: () => addCalls++,
            ),
          ),
        ),
      );
      await settleFrames(tester);

      expect(find.byType(VoiceHandoverHero), findsOneWidget);
      expect(find.text('What’s on your mind?'), findsOneWidget);
      expect(find.text('Type instead'), findsOneWidget);
      expect(find.text('Collect printouts'), findsOneWidget);
      expect(find.text('Tap to talk shortcut'), findsNothing);

      await savePreview(tester, 'v25_01_today_voice_handover');

      // Verify large honey mic size lies in 88-104 dp range.
      final micRect = tester.getRect(find.bySemanticsLabel('Tap to talk'));
      expect(micRect.width, inInclusiveRange(88, 104));
      expect(micRect.height, inInclusiveRange(88, 104));

      // Rapid double tap guards duplicate launches; launches immediately.
      await tester.tap(find.bySemanticsLabel('Tap to talk'));
      await tester.tap(find.bySemanticsLabel('Tap to talk'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(voiceCalls, 1);

      await tester.tap(find.text('Type instead'));
      await settleFrames(tester);
      expect(addCalls, 1);

      // Scroll far past hero mic -> floating shortcut appears cleanly, never simultaneously!
      await tester.scrollUntilVisible(
        find.text('Task item 17'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settleFrames(tester);
      expect(find.byKey(const Key('today_floating_mic')), findsOneWidget);
      expect(find.bySemanticsLabel('Tap to talk shortcut'), findsOneWidget);
      await savePreview(tester, 'v25_03_today_scrolled_fab');

      // Verify dark mode & 200% text scale at 360x760 (fresh un-scrolled Today -> no floating mic).
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.binding.setSurfaceSize(const Size(360, 760));
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: TodayScreen(
              tasks: manyTasks.take(3).toList(),
              name: 'Demouser',
              fixedTime: now,
              onViewAll: () {},
              onVoice: () {},
              onAdd: () {},
            ),
          ),
          mode: ThemeMode.dark,
          size: const Size(360, 760),
        ),
      );
      await settleFrames(tester);
      expect(find.byKey(const Key('today_floating_mic')), findsNothing);
      await savePreview(tester, 'v25_02_today_dark');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: TodayScreen(
              tasks: manyTasks.take(2).toList(),
              name: 'Demouser',
              fixedTime: now,
              onViewAll: () {},
              onVoice: () {},
              onAdd: () {},
            ),
          ),
          size: const Size(360, 760),
          textScale: 2.0,
          disableAnimations: true,
        ),
      );
      await settleFrames(tester);
      expect(find.byKey(const Key('today_floating_mic')), findsNothing);
      await savePreview(tester, 'v25_04_today_compact_200');
      expect(tester.takeException(), isNull);
      expect(micKey.currentContext, isNull);

      await tester.pumpWidget(
        wrap(
          const Scaffold(
            body: Center(
              child: MascotWidget(
                state: MascotState.supportive,
                size: 108,
                interactive: false,
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await settleFrames(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('V2.5-02 Four-destination PlannerShell & Ask assistant states', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    var captureCalls = 0;

    await tester.pumpWidget(
      wrap(
        PlannerShell(
          name: 'Demouser',
          fixedTime: now,
          sharedBadgeCount: 3,
          onAdd: () => captureCalls++,
          onVoice: () {},
        ),
      ),
    );
    await settleFrames(tester);

    expect(PlannerTab.values.map((t) => t.label), [
      'Today',
      'Ask',
      'Tasks',
      'Shared',
    ]);
    expect(PlannerTab.visibleTabs.map((t) => t.label), [
      'Today',
      'Ask',
      'Tasks',
    ]);
    expect(find.text('Ask'), findsOneWidget);

    await tester.tap(find.text('Ask'));
    await settleFrames(tester);
    expect(find.text('What can I help you with?'), findsOneWidget);
    expect(find.text('Plan my day'), findsOneWidget);
    expect(find.text("What's overdue?"), findsOneWidget);
    expect(find.text('Summarise today'), findsOneWidget);
    await savePreview(tester, 'v25_05_ask_welcome');

    await tester.tap(find.text('Add a task instead'));
    await settleFrames(tester);
    expect(captureCalls, 1);

    // Unconfigured Ask composer stays honest without swallowing messages.
    await tester.enterText(find.byType(TextField), 'Call Rahul');
    await tester.tap(find.byKey(const ValueKey('ask_send_button')));
    await settleFrames(tester);
    expect(find.textContaining('AI service is not connected yet'), findsWidgets);

    // Dark mode Ask
    await tester.pumpWidget(
      wrap(const Scaffold(body: AskPage()), mode: ThemeMode.dark),
    );
    await settleFrames(tester);
    await savePreview(tester, 'v25_07_ask_dark');

    // Synthetic V3 component previews: conversation, clarification, task-change preview, error
    var confirmed = false;
    var retried = false;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: AskPage(
            preview: const AskPreviewState(
              messages: [
                AskMessage(
                  id: '1',
                  role: AskRole.user,
                  text: 'Move my dentist appointment to tomorrow morning',
                ),
                AskMessage(
                  id: '2',
                  role: AskRole.assistant,
                  text:
                      'Here is the proposed change before anything is updated:',
                ),
              ],
              clarification: AskClarification(
                prompt: 'Which morning time works best?',
                options: ['9:00 AM', '10:30 AM'],
                selectedOption: '10:30 AM',
              ),
              proposal: AskTaskProposal(
                id: 'p1',
                actionLabel: 'RESCHEDULE',
                taskTitle: 'Call dentist clinic',
                scheduleLabel: 'Tomorrow · 10:30 AM',
                notes: 'Bring previous x-ray referral',
              ),
              errorMessage: 'Network paused — review changes locally or retry.',
            ),
            onConfirmPreview: () => confirmed = true,
            onRetryPreview: () => retried = true,
          ),
        ),
      ),
    );
    await settleFrames(tester);
    await savePreview(tester, 'v25_06_ask_preview_conversation');
    await tester.tap(find.text('Confirm change'));
    await tester.pump();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(confirmed, isTrue);
    expect(retried, isTrue);
  });

  test('V2.5-04/05 Private aliases max 5, disambiguation, departure & transfer rules', () async {
    final repo = _MemoryWorkspaceRepo('owner-1');
    final ws = await repo.createWorkspace(
      name: 'Home Circle',
      kind: WorkspaceKind.family,
      displayName: 'Arjun',
      handle: 'arjun',
    );
    final memDad1 = const WorkspaceMember(
      workspaceId: 'ws-1',
      userId: 'dad-1',
      role: 'member',
      displayName: 'Rajesh',
      handle: 'rajesh_1',
    );
    final memDad2 = const WorkspaceMember(
      workspaceId: 'ws-1',
      userId: 'dad-2',
      role: 'member',
      displayName: 'Samir',
      handle: 'samir_2',
    );
    repo.members[ws.id]!.addAll([memDad1, memDad2]);

    for (final a in ['Dad', 'Papa', 'Baba', 'Daddy', 'Sam']) {
      await repo.addAlias(ws.id, 'dad-1', a);
    }
    expect(await repo.listAliases(ws.id), hasLength(5));
    await expectLater(repo.addAlias(ws.id, 'dad-1', 'Abba'), throwsStateError);
    await repo.addAlias(ws.id, 'dad-2', 'Sam');

    final aliasesList = await repo.listAliases(ws.id);
    final map = <String, List<String>>{};
    for (final a in aliasesList) {
      map.putIfAbsent(a.targetUserId, () => []).add(a.alias);
    }
    expect(
      resolveRecipients('Baba', [
        memDad1,
        memDad2,
      ], privateAliases: map).single.userId,
      'dad-1',
    );
    // Two members share the alias 'Sam' -> explicit disambiguation preserved.
    expect(
      resolveRecipients('Sam', [memDad1, memDad2], privateAliases: map),
      hasLength(2),
    );

    // Seed tasks & verify departure consequence returns unfinished task to unassigned
    repo.tasks[ws.id]!.addAll([
      SharedTask(
        id: 't-acc',
        workspaceId: ws.id,
        senderId: 'owner-1',
        assigneeId: 'dad-1',
        title: 'Buy milk',
        state: SharedTaskState.accepted,
        isDone: false,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      ),
      SharedTask(
        id: 't-pend',
        workspaceId: ws.id,
        senderId: 'owner-1',
        assigneeId: 'dad-1',
        title: 'Water plants',
        state: SharedTaskState.pending,
        isDone: false,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      ),
    ]);

    final preview = await repo.previewDeparture(ws.id, targetUserId: 'dad-1');
    expect(preview.unassignedTasksCount, 1);
    expect(preview.closedRequestsCount, 1);
    expect(preview.removedAliasesCount, 5);

    await repo.leaveOrRemoveMember(ws.id, targetUserId: 'dad-1');
    final after = await repo.listTasks(ws.id);
    expect(
      after.firstWhere((t) => t.id == 't-acc').state,
      SharedTaskState.unassigned,
    );
    expect(after.firstWhere((t) => t.id == 't-acc').assigneeId, isNull);
    expect(
      after.firstWhere((t) => t.id == 't-pend').state,
      SharedTaskState.declined,
    );

    // Voluntary claim + owner transfer
    final claimed = await repo.claimUnassignedTask(
      after.firstWhere((t) => t.id == 't-acc'),
    );
    expect(claimed.state, SharedTaskState.accepted);
    expect(claimed.assigneeId, 'owner-1');

    final tr = await repo.requestTransfer(ws.id, 'dad-2');
    expect(tr.status, OwnershipTransferStatus.pending);
    final accepted = await repo.respondTransfer(tr.id, true);
    expect(accepted.status, OwnershipTransferStatus.accepted);
    expect(repo.workspaces.single.ownerId, 'dad-2');
  });

  testWidgets(
    'V2.5-03/04/05 Shared landing transfer, Unassigned & Members permission UI',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final repo = _MemoryWorkspaceRepo('member-2');
      final ws = Workspace(
        id: 'ws-fam',
        name: 'Home Circle',
        kind: WorkspaceKind.family,
        ownerId: 'owner-1',
        createdAt: now,
      );
      repo.workspaces.add(ws);
      repo.members[ws.id] = [
        const WorkspaceMember(
          workspaceId: 'ws-fam',
          userId: 'owner-1',
          role: 'owner',
          displayName: 'Arjun',
          handle: 'arjun',
        ),
        const WorkspaceMember(
          workspaceId: 'ws-fam',
          userId: 'member-2',
          role: 'member',
          displayName: 'Priya',
          handle: 'priya',
        ),
      ];
      repo.tasks[ws.id] = [
        SharedTask(
          id: 't-un',
          workspaceId: ws.id,
          senderId: 'owner-1',
          assigneeId: null,
          title: 'Pickup birthday cake',
          state: SharedTaskState.unassigned,
          isDone: false,
          revision: 1,
          createdAt: now,
          updatedAt: now,
        ),
      ];
      repo.transfers.add(
        OwnershipTransfer(
          id: 'tr-1',
          workspaceId: ws.id,
          fromOwnerId: 'owner-1',
          toUserId: 'member-2',
          status: OwnershipTransferStatus.pending,
          createdAt: now,
          expiresAt: now.add(const Duration(days: 7)),
        ),
      );
      await repo.addAlias(ws.id, 'owner-1', 'Arj');

      final badge = ValueNotifier<int>(0);
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: WorkspaceScope(
              repository: repo,
              sharedBadge: badge,
              child: WorkspacesPage(
                repository: repo,
                badgeNotifier: badge,
                embedded: true,
              ),
            ),
          ),
        ),
      );
      await settleFrames(tester);
      expect(find.text('Ownership transfer · Home Circle'), findsOneWidget);
      expect(badge.value, 1);
      await savePreview(tester, 'v25_08_shared_landing_transfer');

      // Open Home Circle -> UP FOR GRABS section & one-tap "I'll take it" button visible directly.
      await tester.tap(find.text('Home Circle'));
      await settleFrames(tester);
      expect(find.text('UP FOR GRABS (ANYONE)'), findsOneWidget);
      expect(find.text('Pickup birthday cake'), findsOneWidget);
      expect(find.text("I'll take it"), findsOneWidget);
      await savePreview(tester, 'v25_09_shared_unassigned');

      // Open Members as non-owner: Delete hidden, Leave visible, aliases editable
      await tester.tap(find.byKey(const ValueKey('group_members_button')));
      await settleFrames(tester);
      expect(find.text('Leave family group'), findsOneWidget);
      expect(find.text('Delete family group'), findsNothing);
      expect(find.text('Create invite code'), findsNothing);
      await savePreview(tester, 'v25_11_members_leave_member');

      // Now inspect Members as Owner: Upload logo + Create invite + Transfer ownership + Delete visible
      await tester.pumpWidget(const SizedBox.shrink());
      final ownerRepo = _MemoryWorkspaceRepo('owner-1')
        ..workspaces.add(ws)
        ..members[ws.id] = repo.members[ws.id]!
        ..aliases.addAll(repo.aliases);
      await tester.pumpWidget(
        wrap(
          WorkspaceMembersPage(
            workspace: ws,
            repository: ownerRepo,
            initialMembers: ownerRepo.members[ws.id]!,
            initialInvites: const [],
            initialAliases: const [],
            initialTransfers: const [],
            onInviteCreated: (_) {},
            onChanged: () async {},
          ),
        ),
      );
      await settleFrames(tester);
      expect(find.text('Upload logo'), findsOneWidget);
      expect(find.text('Transfer ownership'), findsOneWidget);
      expect(find.text('Create invite code'), findsOneWidget);
      expect(find.text('Leave family group'), findsNothing);
      await savePreview(tester, 'v25_10_members_aliases_owner');
      badge.dispose();
    },
  );

  testWidgets(
    'V2.5-06 Alarm-style reminder settings, quiet hours, sync & ringing view',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final channelCalls = <Map<String, dynamic>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('kaamdown/reminders'), (
            call,
          ) async {
            if (call.method == 'open') {
              return jsonEncode({
                'language': 'English',
                'start': 22 * 60,
                'end': 7 * 60,
                'enabled': true,
                'discreet': false,
                'allowed': true,
                'exactAllowed': false,
                'entries': <String, dynamic>{},
              });
            }
            if (call.method == 'alarmSounds') {
              return [
                {'uri': '', 'title': 'Device default'},
                {
                  'uri': 'content://media/alarm/chime',
                  'title': 'Morning Chime',
                },
              ];
            }
            if (call.method == 'sync') {
              channelCalls.add(
                jsonDecode((call.arguments as Map)['data'] as String)
                    as Map<String, dynamic>,
              );
              return jsonEncode({'allowed': true, 'exactAllowed': false});
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('kaamdown/reminders'),
              null,
            ),
      );

      final profile = DeviceProfile('local:test');
      await profile.open();
      final taskAt = DateTime(2099, 5, 10, 23, 0);
      profile.updateTasks([
        PersonalTask(
          't-alarm',
          '1',
          TaskDraft('Take evening medicine', instant: taskAt),
          createdAt: now,
          done: false,
        ),
      ]);
      var activeCfg = ReminderConfig(
        at: taskAt,
        mode: ReminderAlertType.alarm,
        soundUri: 'content://media/alarm/chime',
        soundLabel: 'Morning Chime',
        vibrate: true,
        snoozeMinutes: 10,
      );
      profile.chooseConfig('t-alarm', activeCfg);
      await profile.sync();

      expect(channelCalls.last['entries']['t-alarm']['mode'], 'alarm');
      expect(channelCalls.last['entries']['t-alarm']['snoozeMinutes'], 10);
      expect(
        afterQuietHours(taskAt, 22 * 60, 7 * 60),
        DateTime(2099, 5, 11, 7, 0),
      );

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ProfileScope(
                profile: profile,
                onSignOut: () {},
                child: StatefulBuilder(
                  builder: (context, setState) => ReminderControl(
                    day: '2099-05-10',
                    time: const TimeOfDay(hour: 23, minute: 0),
                    custom: true,
                    selected: TimeOfDay.fromDateTime(activeCfg.at),
                    config: activeCfg,
                    onConfigChange: (next) {
                      if (next != null) setState(() => activeCfg = next);
                    },
                    onChange: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await settleFrames(tester);

      expect(find.text('Alarm'), findsOneWidget);
      expect(find.text('Morning Chime'), findsOneWidget);
      expect(find.text('10 minutes'), findsOneWidget);
      expect(find.textContaining('Allow exact alarms'), findsOneWidget);
      expect(find.textContaining('Alerts wait until'), findsOneWidget);
      await savePreview(tester, 'v25_12_reminder_alarm_control');

      // Ringing screen normal + discreet previews
      var snoozed = false;
      var dismissed = false;
      await tester.pumpWidget(
        wrap(
          AlarmRingingView(
            timeLabel: '6:30 PM',
            taskTitle: 'Collect printouts',
            snoozeMinutes: 10,
            onSnooze: () => snoozed = true,
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await settleFrames(tester);
      expect(find.text('Collect printouts'), findsOneWidget);
      expect(find.text('Snooze 10 minutes'), findsOneWidget);
      await savePreview(tester, 'v25_13_alarm_ringing_light_task');

      await tester.tap(find.text('Snooze 10 minutes'));
      await tester.tap(find.text('Dismiss'));
      expect(snoozed, isTrue);
      expect(dismissed, isTrue);

      await tester.pumpWidget(
        wrap(
          const AlarmRingingView(
            timeLabel: '6:30 PM',
            taskTitle: 'Private title hidden',
            discreet: true,
            snoozeMinutes: 5,
          ),
        ),
      );
      await settleFrames(tester);
      expect(find.text('Private title hidden'), findsNothing);
      expect(find.text('Alarm reminder from Kaamdown'), findsOneWidget);
      await savePreview(tester, 'v25_14_alarm_ringing_discreet');

      profile.dispose();
    },
  );
}
