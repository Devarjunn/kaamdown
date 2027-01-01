import 'dart:typed_data';

import 'package:supabase/supabase.dart';

import 'workspace_errors.dart';
import 'workspace_logo_storage.dart';
import 'workspace_models.dart';

abstract interface class WorkspaceRepository {
  String get ownerId;

  Future<List<Workspace>> listWorkspaces();
  Future<Workspace> createWorkspace({
    required String name,
    required WorkspaceKind kind,
    required String displayName,
    required String handle,
  });
  Future<List<WorkspaceMember>> listMembers(String workspaceId);
  Future<void> removeMember(String workspaceId, String userId);
  Future<void> deleteWorkspace(String workspaceId);

  Future<Uint8List?> downloadLogo(String workspaceId, String path);
  Future<Workspace> replaceLogo(
    String workspaceId,
    Uint8List bytes,
    String mimeType, {
    String? previousPath,
  });
  Future<Workspace> removeLogo(String workspaceId, {String? path});

  Future<List<MemberAlias>> listAliases(String workspaceId);
  Future<MemberAlias> addAlias(
    String workspaceId,
    String targetUserId,
    String alias,
  );
  Future<MemberAlias> updateAlias(String aliasId, String alias);
  Future<void> deleteAlias(String aliasId);

  Future<SharedTask> claimUnassignedTask(SharedTask task);
  Future<SharedTask> reassignUnassignedTask(SharedTask task, String assigneeId);

  Future<DepartureConsequencePreview> previewDeparture(
    String workspaceId, {
    String? targetUserId,
  });
  Future<DepartureConsequencePreview> leaveOrRemoveMember(
    String workspaceId, {
    String? targetUserId,
    String? expectedDigest,
  });
  Future<WorkspaceDeletionPreview> previewDeletion(String workspaceId);

  Future<List<OwnershipTransfer>> listTransfers(String workspaceId);
  Future<List<OwnershipTransfer>> listIncomingTransfers();
  Future<OwnershipTransfer> requestTransfer(
    String workspaceId,
    String toUserId,
  );
  Future<OwnershipTransfer> cancelTransfer(String transferId);
  Future<OwnershipTransfer> respondTransfer(String transferId, bool accept);

  Future<CreatedInvite> createInvite(String workspaceId, {int ttlHours = 168});
  Future<List<WorkspaceInvitation>> listInvites(String workspaceId);
  Future<InvitePreview> previewInvite(String code);
  Future<String?> respondInvite({
    required String code,
    required bool accept,
    required String displayName,
    required String handle,
  });
  Future<void> revokeInvite(String inviteId);

  Future<List<SharedTask>> listTasks(String workspaceId);
  Future<SharedTask> sendTask({
    required String workspaceId,
    required String? assigneeId,
    required String title,
    String? notes,
    String? dueDate,
    DateTime? dueAt,
  });
  Future<SharedTask> respondTask(
    SharedTask task,
    SharedTaskAction action, {
    String? dueDate,
    DateTime? dueAt,
  });
  Future<SharedTask> setTaskDone(SharedTask task, bool done);

  Future<List<SharedChecklist>> listChecklists(String workspaceId);
  Future<SharedChecklist> createChecklist(String workspaceId, String title);
  Future<List<SharedChecklistItem>> listChecklistItems(String checklistId);
  Future<SharedChecklistItem> addChecklistItem({
    required String workspaceId,
    required String checklistId,
    required String title,
  });
  Future<SharedChecklistItem> claimItem(String itemId);
  Future<SharedChecklistItem> releaseItem(String itemId);
  Future<SharedChecklistItem> setItemDone(String itemId, bool done);
}

class SupabaseWorkspaceRepository
    implements WorkspaceRepository, WorkspaceSchemaAware {
  SupabaseWorkspaceRepository(this._client, this._owner, this._active)
    : _logoStorage = SupabaseWorkspaceLogoStorage(_client, _owner, _active);

  final SupabaseClient _client;
  final String _owner;
  final bool Function() _active;
  final SupabaseWorkspaceLogoStorage _logoStorage;

  bool _schemaUpdateNeeded = false;

  @override
  bool get schemaUpdateNeeded => _schemaUpdateNeeded;

  @override
  String get ownerId => _owner;

  void _checkSession() {
    if (!_active() || _client.auth.currentUser?.id != _owner) {
      throw StateError('Signed out');
    }
  }

  Never _fail(Object error, String fallback) {
    final classified = classifyWorkspaceError(error, fallback: fallback);
    if (classified.kind == WorkspaceErrorKind.missingMigration) {
      _schemaUpdateNeeded = true;
    }
    throw classified;
  }

  @override
  Future<List<Workspace>> listWorkspaces() async {
    _checkSession();
    _schemaUpdateNeeded = false;
    try {
      final rows = await _client
          .from('workspaces')
          .select(
            'id,name,kind,owner_id,created_at,logo_path,logo_mime_type,logo_updated_at',
          )
          .order('created_at', ascending: true);
      _checkSession();
      return [for (final row in rows) Workspace.fromRow(row)];
    } catch (error) {
      if (isMissingColumnError(
        error,
        columnHints: const ['logo_path', 'logo_mime_type', 'logo_updated_at'],
      )) {
        _schemaUpdateNeeded = true;
        try {
          final rows = await _client
              .from('workspaces')
              .select('id,name,kind,owner_id,created_at')
              .order('created_at', ascending: true);
          _checkSession();
          return [for (final row in rows) Workspace.fromRow(row)];
        } catch (retryError) {
          _fail(retryError, 'Could not load groups. Please try again.');
        }
      }
      _fail(error, 'Could not load groups. Please try again.');
    }
  }

  @override
  Future<Workspace> createWorkspace({
    required String name,
    required WorkspaceKind kind,
    required String displayName,
    required String handle,
  }) async {
    _checkSession();
    final row = await _client.rpc<Map<String, dynamic>>(
      'create_workspace',
      params: {
        'p_name': name.trim(),
        'p_kind': kind.name,
        'p_display_name': displayName.trim(),
        'p_handle': handle.trim().toLowerCase(),
      },
    );
    _checkSession();
    return Workspace.fromRow(row);
  }

  @override
  Future<List<WorkspaceMember>> listMembers(String workspaceId) async {
    _checkSession();
    final rows = await _client
        .from('workspace_members')
        .select('workspace_id,user_id,role,display_name,handle')
        .eq('workspace_id', workspaceId)
        .order('display_name', ascending: true);
    _checkSession();
    return [for (final row in rows) WorkspaceMember.fromRow(row)];
  }

  @override
  Future<void> removeMember(String workspaceId, String userId) async {
    _checkSession();
    await _client.rpc<void>(
      'remove_workspace_member',
      params: {'p_workspace_id': workspaceId, 'p_user_id': userId},
    );
    _checkSession();
  }

  @override
  Future<void> deleteWorkspace(String workspaceId) async {
    _checkSession();
    await _client.rpc<void>(
      'delete_workspace',
      params: {'p_workspace_id': workspaceId},
    );
    _checkSession();
  }

  @override
  Future<Uint8List?> downloadLogo(String workspaceId, String path) =>
      _logoStorage.download(workspaceId, path);

  @override
  Future<Workspace> replaceLogo(
    String workspaceId,
    Uint8List bytes,
    String mimeType, {
    String? previousPath,
  }) async {
    try {
      return await _logoStorage.replace(
        workspaceId,
        bytes,
        mimeType,
        previousPath: previousPath,
      );
    } catch (error) {
      _fail(error, 'Could not update group logo.');
    }
  }

  @override
  Future<Workspace> removeLogo(String workspaceId, {String? path}) async {
    try {
      return await _logoStorage.remove(workspaceId, path: path);
    } catch (error) {
      _fail(error, 'Could not remove group logo.');
    }
  }

  @override
  Future<List<MemberAlias>> listAliases(String workspaceId) async {
    _checkSession();
    try {
      final rows = await _client
          .from('workspace_member_aliases')
          .select(
            'id,workspace_id,viewer_id,target_user_id,alias,normalized_alias',
          )
          .eq('workspace_id', workspaceId)
          .eq('viewer_id', _owner)
          .order('created_at', ascending: true);
      _checkSession();
      return [for (final row in rows) MemberAlias.fromRow(row)];
    } catch (error) {
      if (isMissingRelationOrRpcError(error)) {
        _schemaUpdateNeeded = true;
        return const [];
      }
      _fail(error, 'Could not load private aliases.');
    }
  }

  @override
  Future<MemberAlias> addAlias(
    String workspaceId,
    String targetUserId,
    String alias,
  ) async {
    _checkSession();
    final clean = alias.trim();
    try {
      final row = await _client
          .from('workspace_member_aliases')
          .insert({
            'workspace_id': workspaceId,
            'viewer_id': _owner,
            'target_user_id': targetUserId,
            'alias': clean,
            'normalized_alias': normalizeMemberAlias(clean),
          })
          .select(
            'id,workspace_id,viewer_id,target_user_id,alias,normalized_alias',
          )
          .single();
      _checkSession();
      return MemberAlias.fromRow(row);
    } catch (error) {
      _fail(error, 'Could not save private alias.');
    }
  }

  @override
  Future<MemberAlias> updateAlias(String aliasId, String alias) async {
    _checkSession();
    try {
      final row = await _client
          .from('workspace_member_aliases')
          .update({'alias': alias.trim()})
          .eq('id', aliasId)
          .eq('viewer_id', _owner)
          .select(
            'id,workspace_id,viewer_id,target_user_id,alias,normalized_alias',
          )
          .single();
      _checkSession();
      return MemberAlias.fromRow(row);
    } catch (error) {
      _fail(error, 'Could not update private alias.');
    }
  }

  @override
  Future<void> deleteAlias(String aliasId) async {
    _checkSession();
    try {
      await _client
          .from('workspace_member_aliases')
          .delete()
          .eq('id', aliasId)
          .eq('viewer_id', _owner);
      _checkSession();
    } catch (error) {
      _fail(error, 'Could not delete private alias.');
    }
  }

  @override
  Future<SharedTask> claimUnassignedTask(SharedTask task) async {
    _checkSession();
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'claim_unassigned_task',
        params: {'p_task_id': task.id, 'p_expected_revision': task.revision},
      );
      _checkSession();
      return SharedTask.fromRow(row);
    } catch (error) {
      _fail(error, 'Could not claim this unassigned task.');
    }
  }

  @override
  Future<SharedTask> reassignUnassignedTask(
    SharedTask task,
    String assigneeId,
  ) async {
    _checkSession();
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'reassign_unassigned_task',
        params: {
          'p_task_id': task.id,
          'p_expected_revision': task.revision,
          'p_assignee_id': assigneeId,
        },
      );
      _checkSession();
      return SharedTask.fromRow(row);
    } catch (error) {
      _fail(error, 'Could not reassign this unassigned task.');
    }
  }

  @override
  Future<DepartureConsequencePreview> previewDeparture(
    String workspaceId, {
    String? targetUserId,
  }) async {
    _checkSession();
    try {
      final json = await _client.rpc<Map<String, dynamic>>(
        'preview_workspace_departure',
        params: {
          'p_workspace_id': workspaceId,
          'p_target_user_id': targetUserId ?? _owner,
        },
      );
      _checkSession();
      return DepartureConsequencePreview.fromJson(json);
    } catch (error) {
      _fail(error, 'Could not load departure preview.');
    }
  }

  @override
  Future<DepartureConsequencePreview> leaveOrRemoveMember(
    String workspaceId, {
    String? targetUserId,
    String? expectedDigest,
  }) async {
    _checkSession();
    try {
      final json = await _client.rpc<Map<String, dynamic>>(
        'leave_or_remove_workspace_member',
        params: {
          'p_workspace_id': workspaceId,
          'p_user_id': targetUserId ?? _owner,
          'p_expected_digest': ?expectedDigest,
        },
      );
      _checkSession();
      return DepartureConsequencePreview.fromJson(json);
    } catch (error) {
      _fail(error, 'Could not update group membership.');
    }
  }

  @override
  Future<WorkspaceDeletionPreview> previewDeletion(String workspaceId) async {
    _checkSession();
    try {
      final json = await _client.rpc<Map<String, dynamic>>(
        'preview_workspace_deletion',
        params: {'p_workspace_id': workspaceId},
      );
      _checkSession();
      return WorkspaceDeletionPreview.fromJson(json);
    } catch (error) {
      _fail(error, 'Could not load group deletion preview.');
    }
  }

  @override
  Future<List<OwnershipTransfer>> listTransfers(String workspaceId) async {
    _checkSession();
    try {
      final rows = await _client
          .from('workspace_ownership_transfers')
          .select(
            'id,workspace_id,from_owner_id,to_user_id,status,created_at,expires_at,resolved_at',
          )
          .eq('workspace_id', workspaceId)
          .order('created_at', ascending: false);
      _checkSession();
      return [for (final row in rows) OwnershipTransfer.fromRow(row)];
    } catch (error) {
      if (isMissingRelationOrRpcError(error)) {
        _schemaUpdateNeeded = true;
        return const [];
      }
      _fail(error, 'Could not load ownership transfers.');
    }
  }

  @override
  Future<List<OwnershipTransfer>> listIncomingTransfers() async {
    _checkSession();
    try {
      final rows = await _client
          .from('workspace_ownership_transfers')
          .select(
            'id,workspace_id,from_owner_id,to_user_id,status,created_at,expires_at,resolved_at',
          )
          .eq('to_user_id', _owner)
          .eq('status', 'pending')
          .order('created_at', ascending: false);
      _checkSession();
      return [for (final row in rows) OwnershipTransfer.fromRow(row)];
    } catch (error) {
      if (isMissingRelationOrRpcError(error)) {
        _schemaUpdateNeeded = true;
        return const [];
      }
      _fail(error, 'Could not load ownership transfer invitations.');
    }
  }

  @override
  Future<OwnershipTransfer> requestTransfer(
    String workspaceId,
    String toUserId,
  ) async {
    _checkSession();
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'request_ownership_transfer',
        params: {'p_workspace_id': workspaceId, 'p_to_user_id': toUserId},
      );
      _checkSession();
      return OwnershipTransfer.fromRow(row);
    } catch (error) {
      _fail(error, 'Could not start ownership transfer.');
    }
  }

  @override
  Future<OwnershipTransfer> cancelTransfer(String transferId) async {
    _checkSession();
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'cancel_ownership_transfer',
        params: {'p_transfer_id': transferId},
      );
      _checkSession();
      return OwnershipTransfer.fromRow(row);
    } catch (error) {
      _fail(error, 'Could not cancel ownership transfer.');
    }
  }

  @override
  Future<OwnershipTransfer> respondTransfer(
    String transferId,
    bool accept,
  ) async {
    _checkSession();
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'respond_ownership_transfer',
        params: {'p_transfer_id': transferId, 'p_accept': accept},
      );
      _checkSession();
      return OwnershipTransfer.fromRow(row);
    } catch (error) {
      _fail(error, 'Could not respond to ownership transfer.');
    }
  }

  @override
  Future<CreatedInvite> createInvite(
    String workspaceId, {
    int ttlHours = 168,
  }) async {
    _checkSession();
    final json = await _client.rpc<Map<String, dynamic>>(
      'create_workspace_invite',
      params: {'p_workspace_id': workspaceId, 'p_ttl_hours': ttlHours},
    );
    _checkSession();
    return CreatedInvite(
      id: json['id'] as String,
      code: json['code'] as String,
      expiresAt: DateTime.parse(json['expires_at'] as String),
    );
  }

  @override
  Future<List<WorkspaceInvitation>> listInvites(String workspaceId) async {
    _checkSession();
    final rows = await _client
        .from('workspace_invitations')
        .select('id,workspace_id,status,expires_at')
        .eq('workspace_id', workspaceId)
        .order('created_at', ascending: false);
    _checkSession();
    return [for (final row in rows) WorkspaceInvitation.fromRow(row)];
  }

  @override
  Future<InvitePreview> previewInvite(String code) async {
    _checkSession();
    final json = await _client.rpc<Map<String, dynamic>>(
      'preview_workspace_invite',
      params: {'p_code': code.trim()},
    );
    _checkSession();
    return InvitePreview.fromJson(json);
  }

  @override
  Future<String?> respondInvite({
    required String code,
    required bool accept,
    required String displayName,
    required String handle,
  }) async {
    _checkSession();
    final json = await _client.rpc<Map<String, dynamic>>(
      'respond_workspace_invite',
      params: {
        'p_code': code.trim(),
        'p_accept': accept,
        'p_display_name': displayName.trim(),
        'p_handle': handle.trim().toLowerCase(),
      },
    );
    _checkSession();
    return json['workspace_id'] as String?;
  }

  @override
  Future<void> revokeInvite(String inviteId) async {
    _checkSession();
    await _client.rpc<void>(
      'revoke_workspace_invite',
      params: {'p_invite_id': inviteId},
    );
    _checkSession();
  }

  @override
  Future<List<SharedTask>> listTasks(String workspaceId) async {
    _checkSession();
    final rows = await _client
        .from('shared_tasks')
        .select(
          'id,workspace_id,sender_id,assignee_id,title,notes,due_date,due_at,'
          'proposed_due_date,proposed_due_at,state,is_done,revision,created_at,updated_at',
        )
        .eq('workspace_id', workspaceId)
        .order('created_at', ascending: true);
    _checkSession();
    return [for (final row in rows) SharedTask.fromRow(row)];
  }

  @override
  Future<SharedTask> sendTask({
    required String workspaceId,
    required String? assigneeId,
    required String title,
    String? notes,
    String? dueDate,
    DateTime? dueAt,
  }) async {
    _checkSession();
    final isOpenPool = assigneeId == null;
    final row = await _client
        .from('shared_tasks')
        .insert({
          'workspace_id': workspaceId,
          'sender_id': _owner,
          'assignee_id': assigneeId,
          'state': isOpenPool ? 'unassigned' : 'pending',
          'title': title.trim(),
          'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
          'due_date': dueDate,
          'due_at': dueAt?.toUtc().toIso8601String(),
        })
        .select(
          'id,workspace_id,sender_id,assignee_id,title,notes,due_date,due_at,'
          'proposed_due_date,proposed_due_at,state,is_done,revision,created_at,updated_at',
        )
        .single();
    _checkSession();
    return SharedTask.fromRow(row);
  }

  @override
  Future<SharedTask> respondTask(
    SharedTask task,
    SharedTaskAction action, {
    String? dueDate,
    DateTime? dueAt,
  }) async {
    _checkSession();
    final row = await _client.rpc<Map<String, dynamic>>(
      'respond_shared_task',
      params: {
        'p_task_id': task.id,
        'p_expected_revision': task.revision,
        'p_action': action.rpcName,
        'p_due_date': dueDate,
        'p_due_at': dueAt?.toUtc().toIso8601String(),
      },
    );
    _checkSession();
    return SharedTask.fromRow(row);
  }

  @override
  Future<SharedTask> setTaskDone(SharedTask task, bool done) async {
    _checkSession();
    final row = await _client.rpc<Map<String, dynamic>>(
      'set_shared_task_done',
      params: {
        'p_task_id': task.id,
        'p_expected_revision': task.revision,
        'p_done': done,
      },
    );
    _checkSession();
    return SharedTask.fromRow(row);
  }

  @override
  Future<List<SharedChecklist>> listChecklists(String workspaceId) async {
    _checkSession();
    final rows = await _client
        .from('shared_checklists')
        .select('id,workspace_id,title,created_by')
        .eq('workspace_id', workspaceId)
        .order('created_at', ascending: true);
    _checkSession();
    return [for (final row in rows) SharedChecklist.fromRow(row)];
  }

  @override
  Future<SharedChecklist> createChecklist(
    String workspaceId,
    String title,
  ) async {
    _checkSession();
    final row = await _client
        .from('shared_checklists')
        .insert({
          'workspace_id': workspaceId,
          'title': title.trim(),
          'created_by': _owner,
        })
        .select('id,workspace_id,title,created_by')
        .single();
    _checkSession();
    return SharedChecklist.fromRow(row);
  }

  @override
  Future<List<SharedChecklistItem>> listChecklistItems(
    String checklistId,
  ) async {
    _checkSession();
    final rows = await _client
        .from('shared_checklist_items')
        .select(
          'id,checklist_id,workspace_id,title,claimed_by,is_done,revision',
        )
        .eq('checklist_id', checklistId)
        .order('created_at', ascending: true);
    _checkSession();
    return [for (final row in rows) SharedChecklistItem.fromRow(row)];
  }

  @override
  Future<SharedChecklistItem> addChecklistItem({
    required String workspaceId,
    required String checklistId,
    required String title,
  }) async {
    _checkSession();
    final row = await _client
        .from('shared_checklist_items')
        .insert({
          'workspace_id': workspaceId,
          'checklist_id': checklistId,
          'title': title.trim(),
        })
        .select(
          'id,checklist_id,workspace_id,title,claimed_by,is_done,revision',
        )
        .single();
    _checkSession();
    return SharedChecklistItem.fromRow(row);
  }

  @override
  Future<SharedChecklistItem> claimItem(String itemId) async {
    _checkSession();
    final row = await _client.rpc<Map<String, dynamic>>(
      'claim_checklist_item',
      params: {'p_item_id': itemId},
    );
    _checkSession();
    return SharedChecklistItem.fromRow(row);
  }

  @override
  Future<SharedChecklistItem> releaseItem(String itemId) async {
    _checkSession();
    final row = await _client.rpc<Map<String, dynamic>>(
      'release_checklist_item',
      params: {'p_item_id': itemId},
    );
    _checkSession();
    return SharedChecklistItem.fromRow(row);
  }

  @override
  Future<SharedChecklistItem> setItemDone(String itemId, bool done) async {
    _checkSession();
    final row = await _client.rpc<Map<String, dynamic>>(
      'set_checklist_item_done',
      params: {'p_item_id': itemId, 'p_done': done},
    );
    _checkSession();
    return SharedChecklistItem.fromRow(row);
  }
}
