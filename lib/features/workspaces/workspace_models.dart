import 'package:material_ui/material_ui.dart';

import '../tasks/personal_tasks.dart';

const maxMemberAliasesPerTarget = 5;

String normalizeMemberAlias(String raw) =>
    raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

enum WorkspaceKind {
  family('Family'),
  team('Team');

  const WorkspaceKind(this.label);
  final String label;

  static WorkspaceKind parse(String raw) => raw == 'family' ? family : team;
}

class Workspace {
  const Workspace({
    required this.id,
    required this.name,
    required this.kind,
    required this.ownerId,
    required this.createdAt,
    this.logoPath,
    this.logoMimeType,
    this.logoUpdatedAt,
  });

  final String id, name, ownerId;
  final WorkspaceKind kind;
  final DateTime createdAt;
  final String? logoPath;
  final String? logoMimeType;
  final DateTime? logoUpdatedAt;

  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return kind == WorkspaceKind.family ? 'FG' : 'TM';
    if (parts.length == 1) {
      final word = parts.first;
      return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  factory Workspace.fromRow(Map<String, dynamic> row) => Workspace(
    id: row['id'] as String,
    name: row['name'] as String,
    kind: WorkspaceKind.parse(row['kind'] as String),
    ownerId: row['owner_id'] as String,
    createdAt: DateTime.parse(row['created_at'] as String),
    logoPath: row['logo_path'] as String?,
    logoMimeType: row['logo_mime_type'] as String?,
    logoUpdatedAt: row['logo_updated_at'] == null
        ? null
        : DateTime.parse(row['logo_updated_at'] as String),
  );
}

class WorkspaceMember {
  const WorkspaceMember({
    required this.workspaceId,
    required this.userId,
    required this.role,
    required this.displayName,
    required this.handle,
  });

  final String workspaceId, userId, role, displayName, handle;
  bool get isOwner => role == 'owner';

  String get initials {
    final parts = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'M';
    if (parts.length == 1) {
      final w = parts.first;
      return w.substring(0, w.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  factory WorkspaceMember.fromRow(Map<String, dynamic> row) => WorkspaceMember(
    workspaceId: row['workspace_id'] as String,
    userId: row['user_id'] as String,
    role: row['role'] as String,
    displayName: row['display_name'] as String,
    handle: row['handle'] as String,
  );
}

class MemberAlias {
  const MemberAlias({
    required this.id,
    required this.workspaceId,
    required this.viewerId,
    required this.targetUserId,
    required this.alias,
    required this.normalizedAlias,
  });

  final String id, workspaceId, viewerId, targetUserId, alias, normalizedAlias;

  factory MemberAlias.fromRow(Map<String, dynamic> row) => MemberAlias(
    id: row['id'] as String,
    workspaceId: row['workspace_id'] as String,
    viewerId: row['viewer_id'] as String,
    targetUserId: row['target_user_id'] as String,
    alias: row['alias'] as String,
    normalizedAlias:
        (row['normalized_alias'] as String?) ??
        normalizeMemberAlias(row['alias'] as String),
  );
}

class DepartureConsequencePreview {
  const DepartureConsequencePreview({
    required this.workspaceId,
    required this.targetUserId,
    required this.isOwner,
    required this.unassignedTasksCount,
    required this.releasedClaimsCount,
    required this.closedRequestsCount,
    required this.removedAliasesCount,
    required this.digest,
  });

  final String workspaceId, targetUserId, digest;
  final bool isOwner;
  final int unassignedTasksCount;
  final int releasedClaimsCount;
  final int closedRequestsCount;
  final int removedAliasesCount;

  factory DepartureConsequencePreview.fromJson(Map<String, dynamic> json) =>
      DepartureConsequencePreview(
        workspaceId: json['workspace_id'] as String,
        targetUserId: json['target_user_id'] as String,
        isOwner: json['is_owner'] == true,
        unassignedTasksCount: (json['unassigned_tasks_count'] as int?) ?? 0,
        releasedClaimsCount: (json['released_claims_count'] as int?) ?? 0,
        closedRequestsCount: (json['closed_requests_count'] as int?) ?? 0,
        removedAliasesCount: (json['removed_aliases_count'] as int?) ?? 0,
        digest: (json['digest'] as String?) ?? '',
      );
}

class WorkspaceDeletionPreview {
  const WorkspaceDeletionPreview({
    required this.workspaceId,
    required this.memberCount,
    required this.sharedTasksCount,
    required this.checklistsCount,
    required this.activeInvitesCount,
    required this.hasLogo,
    this.logoPath,
  });

  final String workspaceId;
  final int memberCount;
  final int sharedTasksCount;
  final int checklistsCount;
  final int activeInvitesCount;
  final bool hasLogo;
  final String? logoPath;

  factory WorkspaceDeletionPreview.fromJson(Map<String, dynamic> json) =>
      WorkspaceDeletionPreview(
        workspaceId: json['workspace_id'] as String,
        memberCount: (json['member_count'] as int?) ?? 1,
        sharedTasksCount: (json['shared_tasks_count'] as int?) ?? 0,
        checklistsCount: (json['checklists_count'] as int?) ?? 0,
        activeInvitesCount: (json['active_invites_count'] as int?) ?? 0,
        hasLogo: json['has_logo'] == true,
        logoPath: json['logo_path'] as String?,
      );
}

enum OwnershipTransferStatus {
  pending,
  accepted,
  declined,
  cancelled,
  expired;

  static OwnershipTransferStatus parse(String raw) => values.firstWhere(
    (s) => s.name == raw,
    orElse: () => OwnershipTransferStatus.cancelled,
  );
}

class OwnershipTransfer {
  const OwnershipTransfer({
    required this.id,
    required this.workspaceId,
    required this.fromOwnerId,
    required this.toUserId,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
    this.resolvedAt,
  });

  final String id, workspaceId, fromOwnerId, toUserId;
  final OwnershipTransferStatus status;
  final DateTime createdAt, expiresAt;
  final DateTime? resolvedAt;

  bool isActivePending(DateTime now) =>
      status == OwnershipTransferStatus.pending && expiresAt.isAfter(now);

  bool isActionableFor(String userId, DateTime now) =>
      isActivePending(now) && toUserId == userId;

  factory OwnershipTransfer.fromRow(Map<String, dynamic> row) =>
      OwnershipTransfer(
        id: row['id'] as String,
        workspaceId: row['workspace_id'] as String,
        fromOwnerId: row['from_owner_id'] as String,
        toUserId: row['to_user_id'] as String,
        status: OwnershipTransferStatus.parse(row['status'] as String),
        createdAt: DateTime.parse(row['created_at'] as String),
        expiresAt: DateTime.parse(row['expires_at'] as String),
        resolvedAt: row['resolved_at'] == null
            ? null
            : DateTime.parse(row['resolved_at'] as String),
      );
}

class InvitePreview {
  const InvitePreview({
    required this.workspaceName,
    required this.kind,
    required this.status,
    required this.expiresAt,
  });

  final String workspaceName, status;
  final WorkspaceKind kind;
  final DateTime expiresAt;
  bool get isValid => status == 'active';

  factory InvitePreview.fromJson(Map<String, dynamic> json) => InvitePreview(
    workspaceName: json['workspace_name'] as String,
    kind: WorkspaceKind.parse(json['kind'] as String),
    status: json['status'] as String,
    expiresAt: DateTime.parse(json['expires_at'] as String),
  );
}

class CreatedInvite {
  const CreatedInvite({
    required this.id,
    required this.code,
    required this.expiresAt,
  });

  final String id, code;
  final DateTime expiresAt;
}

class WorkspaceInvitation {
  const WorkspaceInvitation({
    required this.id,
    required this.workspaceId,
    required this.status,
    required this.expiresAt,
  });

  final String id, workspaceId, status;
  final DateTime expiresAt;
  bool get isActive => status == 'active' && expiresAt.isAfter(DateTime.now());

  factory WorkspaceInvitation.fromRow(Map<String, dynamic> row) =>
      WorkspaceInvitation(
        id: row['id'] as String,
        workspaceId: row['workspace_id'] as String,
        status: row['status'] as String,
        expiresAt: DateTime.parse(row['expires_at'] as String),
      );
}

enum SharedTaskState {
  pending('Pending'),
  negotiating('New time suggested'),
  accepted('Accepted'),
  declined('Declined'),
  withdrawn('Withdrawn'),
  unassigned('Unassigned');

  const SharedTaskState(this.label);
  final String label;

  static SharedTaskState parse(String raw) => values.firstWhere(
    (s) => s.name == raw,
    orElse: () => throw StateError('Unexpected shared task state: $raw'),
  );
}

enum SharedTaskAction {
  accept,
  decline,
  propose,
  agree,
  rejectSuggestion('reject_suggestion'),
  withdraw;

  const SharedTaskAction([this._rpc]);
  final String? _rpc;
  String get rpcName => _rpc ?? name;
}

class SharedTask {
  const SharedTask({
    required this.id,
    required this.workspaceId,
    required this.senderId,
    required this.assigneeId,
    required this.title,
    required this.state,
    required this.isDone,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.notes,
    this.dueDate,
    this.dueAt,
    this.proposedDueDate,
    this.proposedDueAt,
  });

  final String id, workspaceId, senderId, title;
  final String? assigneeId;
  final String? notes, dueDate, proposedDueDate;
  final DateTime? dueAt, proposedDueAt;
  final SharedTaskState state;
  final bool isDone;
  final int revision;
  final DateTime createdAt, updatedAt;

  String? get day => dueAt == null ? dueDate : calendarDay(dueAt!.toLocal());
  TimeOfDay? get time =>
      dueAt == null ? null : TimeOfDay.fromDateTime(dueAt!.toLocal());

  /// True only when [ownerId] must act (incoming pending or sender deciding a proposal).
  /// Outgoing pending requests waiting on someone else do NOT count as actionable.
  bool isActionableFor(String ownerId) =>
      (state == SharedTaskState.pending && assigneeId == ownerId) ||
      (state == SharedTaskState.negotiating && senderId == ownerId);

  factory SharedTask.fromRow(Map<String, dynamic> row) => SharedTask(
    id: row['id'] as String,
    workspaceId: row['workspace_id'] as String,
    senderId: row['sender_id'] as String,
    assigneeId: row['assignee_id'] as String?,
    title: row['title'] as String,
    notes: row['notes'] as String?,
    dueDate: row['due_date'] as String?,
    dueAt: row['due_at'] == null
        ? null
        : DateTime.parse(row['due_at'] as String),
    proposedDueDate: row['proposed_due_date'] as String?,
    proposedDueAt: row['proposed_due_at'] == null
        ? null
        : DateTime.parse(row['proposed_due_at'] as String),
    state: SharedTaskState.parse(row['state'] as String),
    isDone: row['is_done'] == true,
    revision: row['revision'] as int,
    createdAt: DateTime.parse(row['created_at'] as String),
    updatedAt: DateTime.parse(row['updated_at'] as String),
  );
}

class SharedChecklist {
  const SharedChecklist({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.createdBy,
  });

  final String id, workspaceId, title, createdBy;

  factory SharedChecklist.fromRow(Map<String, dynamic> row) => SharedChecklist(
    id: row['id'] as String,
    workspaceId: row['workspace_id'] as String,
    title: row['title'] as String,
    createdBy: row['created_by'] as String,
  );
}

class SharedChecklistItem {
  const SharedChecklistItem({
    required this.id,
    required this.checklistId,
    required this.workspaceId,
    required this.title,
    required this.isDone,
    required this.revision,
    this.claimedBy,
  });

  final String id, checklistId, workspaceId, title;
  final String? claimedBy;
  final bool isDone;
  final int revision;

  factory SharedChecklistItem.fromRow(Map<String, dynamic> row) =>
      SharedChecklistItem(
        id: row['id'] as String,
        checklistId: row['checklist_id'] as String,
        workspaceId: row['workspace_id'] as String,
        title: row['title'] as String,
        claimedBy: row['claimed_by'] as String?,
        isDone: row['is_done'] == true,
        revision: row['revision'] as int,
      );
}

/// Derives a workspace-scoped `@handle` from a display name, adding an optional suffix.
String deriveHandle(String displayName, {String? suffix}) {
  final base = displayName
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final stem = base.isEmpty
      ? 'member'
      : (base.length > 20 ? base.substring(0, 20) : base);
  final full = suffix == null || suffix.isEmpty ? stem : '${stem}_$suffix';
  if (full.length < 2) return '${full}_1';
  return full.length > 32 ? full.substring(0, 32) : full;
}

/// Resolves `@handle`, viewer's private aliases (up to 5 per target), or display name
/// within current workspace members only. Preserves all matching candidates when
/// multiple members share an alias or substring so the UI can request disambiguation.
List<WorkspaceMember> resolveRecipients(
  String query,
  List<WorkspaceMember> members, {
  Map<String, List<String>> privateAliases = const {},
}) {
  final trimmed = normalizeMemberAlias(query);
  if (trimmed.isEmpty) return members;
  final bare = trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
  if (bare.isEmpty) return members;

  return members.where((member) {
    if (member.handle.toLowerCase() == bare) return true;
    final aliases = privateAliases[member.userId] ?? const [];
    for (final rawAlias in aliases) {
      final norm = normalizeMemberAlias(rawAlias);
      if (norm.isNotEmpty && norm.contains(bare)) return true;
    }
    return member.displayName.toLowerCase().contains(bare) ||
        member.handle.toLowerCase().contains(bare);
  }).toList();
}

/// Counts only confirmed requests (and incoming ownership transfers if supplied)
/// requiring [ownerId]'s response right now.
int actionableRequestCount(
  String ownerId,
  Iterable<SharedTask> tasks, {
  Iterable<OwnershipTransfer> transfers = const [],
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final taskCount = tasks.where((task) => task.isActionableFor(ownerId)).length;
  final transferCount = transfers
      .where((t) => t.isActionableFor(ownerId, clock))
      .length;
  return taskCount + transferCount;
}

/// Checks locally whether a personal schedule has a conflicting timed task near [target].
/// Returns only a boolean — personal task titles are NEVER shared.
bool hasLocalConflict(
  DateTime target,
  Iterable<PersonalTask> personalTasks, {
  Duration window = const Duration(minutes: 45),
}) => personalTasks.any((task) {
  final instant = task.draft.instant;
  if (task.done || instant == null) return false;
  return instant.difference(target).abs() <= window;
});
