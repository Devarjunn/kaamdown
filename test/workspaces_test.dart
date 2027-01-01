import 'dart:typed_data';

import 'test_channels.dart';
import 'test_settle.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/kaamdown_app.dart';
import 'package:kaamdown/app/navigation/wind_up_menu.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/tasks/personal_schedule.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/workspaces/shared_reminders.dart';
import 'package:kaamdown/features/workspaces/workspace_models.dart';
import 'package:kaamdown/features/workspaces/workspace_repository.dart';
import 'package:kaamdown/features/workspaces/workspace_scope.dart';
import 'package:kaamdown/features/workspaces/workspaces_page.dart';
import 'package:material_ui/material_ui.dart';

class _FakeWorkspaceRepo implements WorkspaceRepository {
  _FakeWorkspaceRepo(this.ownerId);
  @override
  final String ownerId;

  final workspaces = <Workspace>[];
  final members = <String, List<WorkspaceMember>>{};
  final invites = <String, List<WorkspaceInvitation>>{};
  final inviteCodes = <String, String>{};
  final tasks = <String, List<SharedTask>>{};
  final checklists = <String, List<SharedChecklist>>{};
  final checklistItems = <String, List<SharedChecklistItem>>{};
  int _seq = 0;
  String _id(String prefix) => '$prefix-${++_seq}';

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
      id: _id('ws'),
      name: name,
      kind: kind,
      ownerId: ownerId,
      createdAt: DateTime.now().toUtc(),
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
    members[workspaceId]?.removeWhere((m) => m.userId == userId);
  }

  @override
  Future<void> deleteWorkspace(String workspaceId) async {
    workspaces.removeWhere((w) => w.id == workspaceId);
    members.remove(workspaceId);
    invites.remove(workspaceId);
    tasks.remove(workspaceId);
    checklists.remove(workspaceId);
    checklistItems.clear();
    inviteCodes.removeWhere((_, id) => id == workspaceId);
  }

  @override
  Future<CreatedInvite> createInvite(
    String workspaceId, {
    int ttlHours = 168,
  }) async {
    final id = _id('inv');
    final code = 'CODE${_seq.toString().padLeft(4, '0')}';
    final exp = DateTime.now().add(Duration(hours: ttlHours));
    inviteCodes[code] = workspaceId;
    invites
        .putIfAbsent(workspaceId, () => [])
        .add(
          WorkspaceInvitation(
            id: id,
            workspaceId: workspaceId,
            status: 'active',
            expiresAt: exp,
          ),
        );
    return CreatedInvite(id: id, code: code, expiresAt: exp);
  }

  @override
  Future<List<WorkspaceInvitation>> listInvites(String workspaceId) async => [
    ...?invites[workspaceId],
  ];

  @override
  Future<InvitePreview> previewInvite(String code) async {
    final wsId = inviteCodes[code.toUpperCase()];
    if (wsId == null) throw StateError('not found');
    final ws = workspaces.firstWhere((w) => w.id == wsId);
    return InvitePreview(
      workspaceName: ws.name,
      kind: ws.kind,
      status: 'active',
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    );
  }

  @override
  Future<String?> respondInvite({
    required String code,
    required bool accept,
    required String displayName,
    required String handle,
  }) async {
    final wsId = inviteCodes[code.toUpperCase()];
    if (wsId == null) throw StateError('not found');
    if (!accept) return null;
    members
        .putIfAbsent(wsId, () => [])
        .add(
          WorkspaceMember(
            workspaceId: wsId,
            userId: ownerId,
            role: 'member',
            displayName: displayName,
            handle: handle,
          ),
        );
    return wsId;
  }

  @override
  Future<void> revokeInvite(String inviteId) async {
    for (final list in invites.values) {
      for (var i = 0; i < list.length; i++) {
        if (list[i].id == inviteId) {
          list[i] = WorkspaceInvitation(
            id: list[i].id,
            workspaceId: list[i].workspaceId,
            status: 'revoked',
            expiresAt: list[i].expiresAt,
          );
        }
      }
    }
  }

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
    final now = DateTime.now().toUtc();
    final task = SharedTask(
      id: _id('task'),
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
      createdAt: now,
      updatedAt: now,
    );
    tasks.putIfAbsent(workspaceId, () => []).add(task);
    return task;
  }

  @override
  Future<SharedTask> respondTask(
    SharedTask task,
    SharedTaskAction action, {
    String? dueDate,
    DateTime? dueAt,
  }) async {
    final nextState = switch (action) {
      SharedTaskAction.accept => SharedTaskState.accepted,
      SharedTaskAction.decline => SharedTaskState.declined,
      SharedTaskAction.propose => SharedTaskState.negotiating,
      SharedTaskAction.agree => SharedTaskState.accepted,
      SharedTaskAction.rejectSuggestion => SharedTaskState.pending,
      SharedTaskAction.withdraw => SharedTaskState.withdrawn,
    };
    final updated = SharedTask(
      id: task.id,
      workspaceId: task.workspaceId,
      senderId: task.senderId,
      assigneeId: task.assigneeId,
      title: task.title,
      notes: task.notes,
      dueDate: action == SharedTaskAction.agree
          ? task.proposedDueDate
          : task.dueDate,
      dueAt: action == SharedTaskAction.agree ? task.proposedDueAt : task.dueAt,
      proposedDueDate: action == SharedTaskAction.propose ? dueDate : null,
      proposedDueAt: action == SharedTaskAction.propose ? dueAt : null,
      state: nextState,
      isDone: task.isDone,
      revision: task.revision + 1,
      createdAt: task.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );
    final list = tasks[task.workspaceId]!;
    list[list.indexWhere((t) => t.id == task.id)] = updated;
    return updated;
  }

  @override
  Future<SharedTask> setTaskDone(SharedTask task, bool done) async {
    final updated = SharedTask(
      id: task.id,
      workspaceId: task.workspaceId,
      senderId: task.senderId,
      assigneeId: task.assigneeId,
      title: task.title,
      notes: task.notes,
      dueDate: task.dueDate,
      dueAt: task.dueAt,
      state: task.state,
      isDone: done,
      revision: task.revision + 1,
      createdAt: task.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );
    final list = tasks[task.workspaceId]!;
    list[list.indexWhere((t) => t.id == task.id)] = updated;
    return updated;
  }

  @override
  Future<List<SharedChecklist>> listChecklists(String workspaceId) async => [
    ...?checklists[workspaceId],
  ];

  @override
  Future<SharedChecklist> createChecklist(
    String workspaceId,
    String title,
  ) async {
    final list = SharedChecklist(
      id: _id('list'),
      workspaceId: workspaceId,
      title: title,
      createdBy: ownerId,
    );
    checklists.putIfAbsent(workspaceId, () => []).add(list);
    checklistItems[list.id] = [];
    return list;
  }

  @override
  Future<List<SharedChecklistItem>> listChecklistItems(
    String checklistId,
  ) async => [...?checklistItems[checklistId]];

  @override
  Future<SharedChecklistItem> addChecklistItem({
    required String workspaceId,
    required String checklistId,
    required String title,
  }) async {
    final item = SharedChecklistItem(
      id: _id('item'),
      checklistId: checklistId,
      workspaceId: workspaceId,
      title: title,
      isDone: false,
      revision: 1,
    );
    checklistItems.putIfAbsent(checklistId, () => []).add(item);
    return item;
  }

  @override
  Future<SharedChecklistItem> claimItem(String itemId) async {
    for (final list in checklistItems.values) {
      final idx = list.indexWhere((i) => i.id == itemId);
      if (idx == -1) continue;
      if (list[idx].claimedBy != null) {
        throw StateError('Already claimed by another member');
      }
      final updated = SharedChecklistItem(
        id: list[idx].id,
        checklistId: list[idx].checklistId,
        workspaceId: list[idx].workspaceId,
        title: list[idx].title,
        claimedBy: ownerId,
        isDone: list[idx].isDone,
        revision: list[idx].revision + 1,
      );
      list[idx] = updated;
      return updated;
    }
    throw StateError('missing');
  }

  @override
  Future<SharedChecklistItem> releaseItem(String itemId) async {
    for (final list in checklistItems.values) {
      final idx = list.indexWhere((i) => i.id == itemId);
      if (idx == -1) continue;
      final updated = SharedChecklistItem(
        id: list[idx].id,
        checklistId: list[idx].checklistId,
        workspaceId: list[idx].workspaceId,
        title: list[idx].title,
        claimedBy: null,
        isDone: false,
        revision: list[idx].revision + 1,
      );
      list[idx] = updated;
      return updated;
    }
    throw StateError('missing');
  }

  @override
  Future<SharedChecklistItem> setItemDone(String itemId, bool done) async {
    for (final list in checklistItems.values) {
      final idx = list.indexWhere((i) => i.id == itemId);
      if (idx == -1) continue;
      final updated = SharedChecklistItem(
        id: list[idx].id,
        checklistId: list[idx].checklistId,
        workspaceId: list[idx].workspaceId,
        title: list[idx].title,
        claimedBy: list[idx].claimedBy,
        isDone: done,
        revision: list[idx].revision + 1,
      );
      list[idx] = updated;
      return updated;
    }
    throw StateError('missing');
  }

  final aliases = <MemberAlias>[];
  final transfers = <OwnershipTransfer>[];
  final logos = <String, Uint8List>{};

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
      logoPath: '$workspaceId/logo_${++_seq}.webp',
      logoMimeType: mimeType,
      logoUpdatedAt: DateTime.now().toUtc(),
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
    final existing = aliases
        .where(
          (a) =>
              a.workspaceId == workspaceId &&
              a.viewerId == ownerId &&
              a.targetUserId == targetUserId,
        )
        .toList();
    if (existing.length >= maxMemberAliasesPerTarget) {
      throw StateError('max 5 aliases');
    }
    if (existing.any((a) => a.normalizedAlias == norm)) {
      throw StateError('duplicate alias');
    }
    final created = MemberAlias(
      id: _id('al'),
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
    if (list[idx].state != SharedTaskState.unassigned ||
        list[idx].revision != task.revision) {
      throw StateError('conflict');
    }
    final updated = SharedTask(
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
      updatedAt: DateTime.now().toUtc(),
    );
    list[idx] = updated;
    return updated;
  }

  @override
  Future<SharedTask> reassignUnassignedTask(
    SharedTask task,
    String assigneeId,
  ) async {
    final list = tasks[task.workspaceId]!;
    final idx = list.indexWhere((t) => t.id == task.id);
    final updated = SharedTask(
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
      updatedAt: DateTime.now().toUtc(),
    );
    list[idx] = updated;
    return updated;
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
      digest: 'fake-${list.length}-${items.length}',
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
    final list = tasks[workspaceId] ?? <SharedTask>[];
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
          updatedAt: DateTime.now().toUtc(),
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
          updatedAt: DateTime.now().toUtc(),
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
          notes: t.notes,
          dueDate: t.dueDate,
          dueAt: t.dueAt,
          state: SharedTaskState.unassigned,
          isDone: false,
          revision: t.revision + 1,
          createdAt: t.createdAt,
          updatedAt: DateTime.now().toUtc(),
        );
      }
    }
    for (final c in checklists[workspaceId] ?? const <SharedChecklist>[]) {
      final items = checklistItems[c.id] ?? <SharedChecklistItem>[];
      for (var i = 0; i < items.length; i++) {
        if (items[i].claimedBy == uid && !items[i].isDone) {
          items[i] = SharedChecklistItem(
            id: items[i].id,
            checklistId: items[i].checklistId,
            workspaceId: items[i].workspaceId,
            title: items[i].title,
            isDone: false,
            revision: items[i].revision + 1,
          );
        }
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
        memberCount: members[workspaceId]?.length ?? 0,
        sharedTasksCount: tasks[workspaceId]?.length ?? 0,
        checklistsCount: checklists[workspaceId]?.length ?? 0,
        activeInvitesCount:
            invites[workspaceId]?.where((i) => i.isActive).length ?? 0,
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
      id: _id('tr'),
      workspaceId: workspaceId,
      fromOwnerId: ownerId,
      toUserId: toUserId,
      status: OwnershipTransferStatus.pending,
      createdAt: DateTime.now().toUtc(),
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
    transfers.add(tr);
    return tr;
  }

  @override
  Future<OwnershipTransfer> cancelTransfer(String transferId) async {
    final idx = transfers.indexWhere((t) => t.id == transferId);
    final old = transfers[idx];
    final updated = OwnershipTransfer(
      id: old.id,
      workspaceId: old.workspaceId,
      fromOwnerId: old.fromOwnerId,
      toUserId: old.toUserId,
      status: OwnershipTransferStatus.cancelled,
      createdAt: old.createdAt,
      expiresAt: old.expiresAt,
      resolvedAt: DateTime.now().toUtc(),
    );
    transfers[idx] = updated;
    return updated;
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
      resolvedAt: DateTime.now().toUtc(),
    );
    transfers[idx] = updated;
    return updated;
  }
}

void main() {
  test('V2-12 handles, disambiguation and local-only conflict detection', () {
    expect(deriveHandle('Demouser Sharma'), 'demouser_sharma');
    expect(deriveHandle('राहुल', suffix: '12'), 'member_12');
    const members = [
      WorkspaceMember(
        workspaceId: 'ws-1',
        userId: 'u-1',
        role: 'member',
        displayName: 'Rahul',
        handle: 'rahul_a',
      ),
      WorkspaceMember(
        workspaceId: 'ws-1',
        userId: 'u-2',
        role: 'member',
        displayName: 'Rahul',
        handle: 'rahul_b',
      ),
    ];
    expect(resolveRecipients('Rahul', members), hasLength(2));
    expect(resolveRecipients('@rahul_b', members).single.userId, 'u-2');
    expect(
      resolveRecipients(
        'Dad',
        members,
        privateAliases: {
          'u-1': ['Dad'],
        },
      ).single.userId,
      'u-1',
    );
    final sixPm = DateTime(2026, 12, 23, 18, 0);
    final privateTasks = [
      PersonalTask(
        'p1',
        '1',
        TaskDraft(
          'Secret doctor',
          instant: sixPm.add(const Duration(minutes: 20)),
        ),
        createdAt: sixPm,
        done: false,
      ),
    ];
    expect(hasLocalConflict(sixPm, privateTasks), isTrue);
    expect(
      hasLocalConflict(sixPm.add(const Duration(hours: 3)), privateTasks),
      isFalse,
    );
  });

  test(
    'V2-16 only future accepted tasks assigned to owner become reminders',
    () {
      final now = DateTime(2026, 12, 23, 12);
      final future = now.add(const Duration(hours: 2));
      final past = now.subtract(const Duration(hours: 1));
      SharedTask mk(
        String id,
        SharedTaskState state,
        String assignee,
        DateTime? due, {
        bool done = false,
      }) => SharedTask(
        id: id,
        workspaceId: 'ws-1',
        senderId: 'mom',
        assigneeId: assignee,
        title: id,
        state: state,
        isDone: done,
        revision: 1,
        dueAt: due,
        createdAt: now,
        updatedAt: now,
      );
      final result = eligibleSharedReminders(
        ownerId: 'me',
        now: now,
        tasks: [
          mk('ok', SharedTaskState.accepted, 'me', future),
          mk('pending', SharedTaskState.pending, 'me', future),
          mk('other', SharedTaskState.accepted, 'mom', future),
          mk('done', SharedTaskState.accepted, 'me', future, done: true),
          mk('past', SharedTaskState.accepted, 'me', past),
          mk('undated', SharedTaskState.accepted, 'me', null),
        ],
      );
      expect(result.map((e) => e.id).toList(), ['ws:ws-1:task:ok']);
    },
  );

  setUp(installOptionalChannelMocks);
  tearDown(clearOptionalChannelMocks);

  testWidgets(
    'UI-02 wind-up menu shows Up next Now and 4 ordered destinations (Search first, Settings fourth)',
    (tester) async {
      final now = DateTime(2026, 12, 23, 17, 0);
      final schedule = PersonalSchedule(clock: () => now)
        ..replace([
          PersonalTask(
            'now-task',
            '1',
            TaskDraft('Bring milk', instant: now),
            createdAt: now,
            done: false,
          ),
        ]);
      final profile = DeviceProfile('me', name: 'Demouser')..ready = true;
      final repo = _FakeWorkspaceRepo('me');
      PersonalTask? opened;
      var insightsOpened = false;
      var searchOpened = false;
      addTearDown(schedule.dispose);
      addTearDown(profile.dispose);

      await tester.pumpWidget(
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: WorkspaceScope(
            repository: repo,
            child: KaamdownApp(
              home: PersonalScope(
                schedule: schedule,
                openTasks: () {},
                openInsights: () => insightsOpened = true,
                openSearch: () => searchOpened = true,
                openTask: (task) => opened = task,
                child: const Scaffold(body: Center(child: WindUpMenu())),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(WindUpMenu));
      await settleFrames(tester);

      expect(find.textContaining('Up next · Personal:'), findsOneWidget);
      expect(find.textContaining('Bring milk'), findsOneWidget);
      expect(find.textContaining('Now'), findsOneWidget);

      final searchTop = tester.getRect(find.text('Search')).top;
      final insightsTop = tester.getRect(find.text('Insights')).top;
      final profileTop = tester.getRect(find.text('Profile')).top;
      final settingsTop = tester.getRect(find.text('Settings')).top;
      expect(searchTop, lessThan(insightsTop));
      expect(insightsTop, lessThan(profileTop));
      expect(profileTop, lessThan(settingsTop));

      await tester.tap(find.textContaining('Bring milk'));
      await settleFrames(tester);
      expect(opened?.id, 'now-task');

      await tester.tap(find.byType(WindUpMenu));
      await settleFrames(tester);
      await tester.tap(find.text('Search'));
      await settleFrames(tester);
      expect(searchOpened, isTrue);

      await tester.tap(find.byType(WindUpMenu));
      await settleFrames(tester);
      await tester.tap(find.text('Insights'));
      await settleFrames(tester);
      expect(insightsOpened, isTrue);
    },
  );

  test('UI-06 actionableRequestCount excludes outgoing pending requests', () {
    final now = DateTime(2026, 12, 28, 12);
    SharedTask mk(
      String id,
      SharedTaskState state,
      String sender,
      String assignee,
    ) => SharedTask(
      id: id,
      workspaceId: 'ws-1',
      senderId: sender,
      assigneeId: assignee,
      title: id,
      state: state,
      isDone: false,
      revision: 1,
      createdAt: now,
      updatedAt: now,
    );
    final tasks = [
      mk('incoming', SharedTaskState.pending, 'mom', 'me'),
      mk('outgoing', SharedTaskState.pending, 'me', 'mom'),
      mk('sender-decides', SharedTaskState.negotiating, 'me', 'mom'),
      mk('other-decides', SharedTaskState.negotiating, 'mom', 'me'),
      mk('accepted', SharedTaskState.accepted, 'mom', 'me'),
      mk('declined', SharedTaskState.declined, 'mom', 'me'),
    ];
    expect(actionableRequestCount('me', tasks), 2);
  });

  testWidgets('UI-06 create group, invite, checklist, badge and delete', (
    tester,
  ) async {
    final repo = _FakeWorkspaceRepo('me');
    final profile = DeviceProfile('me', name: 'Demouser')..ready = true;
    final badge = ValueNotifier<int>(0);
    addTearDown(profile.dispose);
    addTearDown(badge.dispose);

    await tester.pumpWidget(
      ProfileScope(
        profile: profile,
        onSignOut: () {},
        child: KaamdownApp(
          home: WorkspacesPage(
            repository: repo,
            profile: profile,
            badgeNotifier: badge,
          ),
        ),
      ),
    );
    await settleFrames(tester);
    expect(find.text('No shared groups yet'), findsOneWidget);

    await tester.ensureVisible(find.text('Create group'));
    await tester.tap(find.text('Create group'));
    await settleFrames(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Group name'),
      'Family',
    );
    await tester.tap(find.text('Create'));
    await settleFrames(tester);
    expect(find.byKey(const ValueKey('group_filter_button')), findsOneWidget);
    expect(find.text('Checklists'), findsOneWidget);
    expect(find.byKey(const ValueKey('group_members_button')), findsOneWidget);

    // Open Members page -> create & revoke invite code (with V2.5-03 confirmations).
    await tester.tap(find.byKey(const ValueKey('group_members_button')));
    await settleFrames(tester);
    await tester.scrollUntilVisible(
      find.text('Create invite code'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Create invite code'));
    await settleFrames(tester);
    await tester.tap(find.text('Create invite code'));
    await settleFrames(tester);
    expect(find.text('Create code'), findsOneWidget);
    await tester.tap(find.text('Create code'));
    await settleFrames(tester);
    expect(find.textContaining('Share this code once:'), findsOneWidget);
    await tester.ensureVisible(find.text('Revoke'));
    await tester.tap(find.text('Revoke'));
    await settleFrames(tester);
    await tester.tap(find.text('Revoke invite'));
    await settleFrames(tester);
    expect(find.text('Revoke'), findsNothing);
    await tester.binding.handlePopRoute();
    await settleFrames(tester);

    // Post an open-pool task using the one-tap "Anyone (All)" chip.
    await tester.tap(find.byKey(const ValueKey('group_add_task_button')));
    await settleFrames(tester);
    expect(find.byKey(const ValueKey('assign_anyone_chip')), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Task title'),
      'Bring spare batteries',
    );
    await tester.scrollUntilVisible(
      find.text('Post to Family'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Post to Family'));
    await settleFrames(tester);
    await tester.tap(find.text('Post to Family'));
    await settleFrames(tester);
    expect(find.text('UP FOR GRABS (ANYONE)'), findsOneWidget);
    expect(find.text('Bring spare batteries'), findsOneWidget);
    expect(find.text("I'll take it"), findsOneWidget);

    // Open Checklists -> Manage checklists -> create list, add & claim item.
    await tester.tap(find.text('Checklists'));
    await settleFrames(tester);
    await tester.ensureVisible(find.text('Manage checklists'));
    await tester.tap(find.text('Manage checklists'));
    await settleFrames(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'New checklist name'),
      'Market',
    );
    await tester.ensureVisible(find.text('Create list'));
    await tester.tap(find.text('Create list'));
    await settleFrames(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Add item'), 'Milk');
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await settleFrames(tester);
    await tester.ensureVisible(find.text("I'll do it"));
    await tester.tap(find.text("I'll do it"));
    await settleFrames(tester);
    expect(find.textContaining('Claimed by Demouser'), findsOneWidget);
    await tester.ensureVisible(find.text('Release'));
    await tester.tap(find.text('Release'));
    await settleFrames(tester);
    expect(find.text('Available'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleFrames(tester);

    // Delete the family group from Members.
    await tester.tap(find.byKey(const ValueKey('group_members_button')));
    await settleFrames(tester);
    await tester.scrollUntilVisible(
      find.text('Delete family group'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Delete family group'));
    await settleFrames(tester);
    await tester.tap(find.text('Delete family group'));
    await settleFrames(tester);
    await tester.tap(find.text('Delete permanently'));
    await settleFrames(tester);
    expect(find.text('No shared groups yet'), findsOneWidget);
    expect(repo.workspaces, isEmpty);
    expect(badge.value, 0);
  });
}
