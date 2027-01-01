import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/app_snackbar.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/paper_page.dart';
import '../../shared/writing_direction.dart';
import '../settings/avatar_crop_page.dart';
import '../settings/profile_media.dart';
import '../tasks/personal_tasks.dart';
import 'workspace_dialogs.dart';
import 'workspace_errors.dart';
import 'workspace_logo_storage.dart';
import 'workspace_models.dart';
import 'workspace_repository.dart';

enum MembersExitOutcome { unchanged, leftGroup, deletedGroup }

/// Dedicated Group Identity, Members, Aliases, Logos, Departure & Ownership
/// Transfer page (V2.5-03 / V2.5-04 / V2.5-05).
class WorkspaceMembersPage extends StatefulWidget {
  const WorkspaceMembersPage({
    required this.workspace,
    required this.repository,
    required this.initialMembers,
    required this.initialInvites,
    required this.initialAliases,
    required this.initialTransfers,
    required this.onInviteCreated,
    required this.onChanged,
    this.initialLogoBytes,
    this.initialCreatedInvite,
    this.avatarPicker = const AndroidAvatarPicker(),
    super.key,
  });

  final Workspace workspace;
  final WorkspaceRepository repository;
  final List<WorkspaceMember> initialMembers;
  final List<WorkspaceInvitation> initialInvites;
  final List<MemberAlias> initialAliases;
  final List<OwnershipTransfer> initialTransfers;
  final Uint8List? initialLogoBytes;
  final CreatedInvite? initialCreatedInvite;
  final ValueChanged<CreatedInvite> onInviteCreated;
  final Future<void> Function() onChanged;
  final AvatarPicker avatarPicker;

  @override
  State<WorkspaceMembersPage> createState() => _WorkspaceMembersPageState();
}

class _WorkspaceMembersPageState extends State<WorkspaceMembersPage> {
  late Workspace _workspace = widget.workspace;
  late List<WorkspaceMember> _members = widget.initialMembers;
  late List<WorkspaceInvitation> _invites = widget.initialInvites;
  late List<MemberAlias> _aliases = widget.initialAliases;
  late List<OwnershipTransfer> _transfers = widget.initialTransfers;
  late Uint8List? _logoBytes = widget.initialLogoBytes;
  late CreatedInvite? _lastInvite = widget.initialCreatedInvite;
  final _searchCtrl = TextEditingController();
  bool _busy = false;
  String? _error;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _noticeController;

  void _showNotice(String message) {
    _noticeController = showKaamdownSnackBar(
      context,
      message: message,
      previous: _noticeController,
    );
  }

  void _clearNotice() {
    closeKaamdownSnackBar(_noticeController);
    _noticeController = null;
  }

  @override
  void dispose() {
    _clearNotice();
    _searchCtrl.dispose();
    super.dispose();
  }

  Map<String, List<MemberAlias>> _aliasesByTarget() {
    final map = <String, List<MemberAlias>>{};
    for (final alias in _aliases) {
      map.putIfAbsent(alias.targetUserId, () => []).add(alias);
    }
    return map;
  }

  Future<void> _reload() async {
    try {
      final workspaces = await widget.repository.listWorkspaces();
      final currentWs = workspaces
          .where((w) => w.id == _workspace.id)
          .firstOrNull;
      final members = await widget.repository.listMembers(_workspace.id);
      final aliases = await widget.repository.listAliases(_workspace.id);
      final transfers = await widget.repository.listTransfers(_workspace.id);
      final isOwner = members.any(
        (m) => m.userId == widget.repository.ownerId && m.isOwner,
      );
      final invites = isOwner
          ? await widget.repository.listInvites(_workspace.id)
          : const <WorkspaceInvitation>[];
      Uint8List? nextLogo = _logoBytes;
      if (currentWs?.logoPath == null) {
        nextLogo = null;
      } else if (currentWs!.logoPath != _workspace.logoPath) {
        try {
          nextLogo = await widget.repository.downloadLogo(
            currentWs.id,
            currentWs.logoPath!,
          );
        } catch (_) {
          // Preserve existing fallback if logo download fails offline.
        }
      }
      if (!mounted) return;
      setState(() {
        if (currentWs != null) _workspace = currentWs;
        _members = members;
        _invites = invites;
        _aliases = aliases;
        _transfers = transfers;
        _logoBytes = nextLogo;
      });
      await widget.onChanged();
    } catch (error) {
      if (!mounted) return;
      final issue = classifyWorkspaceError(
        error,
        fallback: 'Could not refresh members.',
      );
      setState(() => _error = issue.message);
    }
  }

  Future<void> _pickAndSaveLogo() async {
    if (_busy) return;
    setState(() => _error = null);
    _clearNotice();
    try {
      final picked = await widget.avatarPicker.pick();
      if (picked == null || !mounted) return;
      final cropped = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute<Uint8List>(
          builder: (_) => AvatarCropPage(bytes: picked.bytes),
        ),
      );
      if (cropped == null || !mounted) return;
      final confirmed = await confirmWorkspaceAction(
        context,
        title: _workspace.logoPath == null
            ? 'Set group logo?'
            : 'Replace group logo?',
        body: 'Current members of ${_workspace.name} will see the new logo.',
        confirmLabel: _workspace.logoPath == null ? 'Set logo' : 'Replace logo',
      );
      if (!confirmed || !mounted) return;
      setState(() => _busy = true);
      final checkedMime = validateAvatarBytes(cropped);
      final updated = await widget.repository.replaceLogo(
        _workspace.id,
        cropped,
        checkedMime,
        previousPath: _workspace.logoPath,
      );
      if (!mounted) return;
      setState(() {
        _workspace = updated;
        _logoBytes = cropped;
      });
      _showNotice('Group logo saved.');
      await widget.onChanged();
    } on AvatarValidationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save the logo. Previous logo kept.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeLogo() async {
    if (_busy || _workspace.logoPath == null) return;
    final confirmed = await confirmWorkspaceAction(
      context,
      title: 'Remove group logo?',
      body: '${_workspace.name} will switch back to its initials badge.',
      confirmLabel: 'Remove logo',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      final updated = await widget.repository.removeLogo(
        _workspace.id,
        path: _workspace.logoPath,
      );
      if (!mounted) return;
      setState(() {
        _workspace = updated;
        _logoBytes = null;
      });
      _showNotice('Group logo removed.');
      await widget.onChanged();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not remove group logo.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showAliasDialog(
    WorkspaceMember member, {
    MemberAlias? existing,
  }) async {
    final current = _aliasesByTarget()[member.userId] ?? const [];
    if (existing == null && current.length >= maxMemberAliasesPerTarget) {
      setState(
        () => _error =
            'Up to $maxMemberAliasesPerTarget private aliases allowed per member.',
      );
      return;
    }
    final ctrl = TextEditingController(text: existing?.alias ?? '');
    String? dialogError;
    final saved = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          actionsAlignment: MainAxisAlignment.center,
          title: Text(
            existing == null
                ? 'Private alias for ${member.displayName}'
                : 'Edit alias for ${member.displayName}',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                'Private aliases are visible only to you across your devices (${current.length}/$maxMemberAliasesPerTarget used).',
                style: HoneyPot.type(
                  13,
                  550,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              PaperField(
                'Alias (e.g. Dad, Papa)',
                ctrl,
                enabled: true,
                autoDirection: true,
              ),
              if (dialogError != null)
                Text(
                  dialogError!,
                  style: HoneyPot.type(
                    13,
                    700,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
            ],
          ),
          actions: [
            PaperButton(
              'Cancel',
              onPressed: () => Navigator.pop(dialogContext),
            ),
            PaperButton(
              existing == null ? 'Add alias' : 'Save',
              highlighted: true,
              onPressed: () {
                final clean = ctrl.text.trim();
                final norm = normalizeMemberAlias(clean);
                if (clean.isEmpty) {
                  setDialogState(
                    () => dialogError = 'Enter a non-empty alias.',
                  );
                  return;
                }
                final duplicate = current.any(
                  (a) => a.id != existing?.id && a.normalizedAlias == norm,
                );
                if (duplicate) {
                  setDialogState(
                    () => dialogError =
                        'That alias is already saved for ${member.displayName}.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, clean);
              },
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (saved == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      if (existing == null) {
        await widget.repository.addAlias(_workspace.id, member.userId, saved);
      } else {
        await widget.repository.updateAlias(existing.id, saved);
      }
      await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save private alias.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAlias(MemberAlias alias) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      await widget.repository.deleteAlias(alias.id);
      await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not remove alias.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _executeDeparture(
    WorkspaceMember target, {
    required bool isSelfLeaving,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      final preview = await widget.repository.previewDeparture(
        _workspace.id,
        targetUserId: target.userId,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      final confirmed = await confirmDepartureConsequences(
        context,
        workspace: _workspace,
        target: target,
        preview: preview,
        isSelfLeaving: isSelfLeaving,
      );
      if (!confirmed || !mounted) return;
      setState(() => _busy = true);
      await widget.repository.leaveOrRemoveMember(
        _workspace.id,
        targetUserId: target.userId,
        expectedDigest: preview.digest,
      );
      if (!mounted) return;
      if (isSelfLeaving) {
        Navigator.pop(context, MembersExitOutcome.leftGroup);
        return;
      }
      _showNotice('${target.displayName} removed.');
      await _reload();
    } catch (e) {
      if (!mounted) return;
      final text = e.toString().toLowerCase();
      if (text.contains('changed') || text.contains('40001')) {
        setState(
          () => _error =
              'Group activity changed while confirming. Please review again.',
        );
        await _reload();
      } else {
        setState(
          () => _error = isSelfLeaving
              ? 'Could not leave this group.'
              : 'Could not remove ${target.displayName}.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createInviteConfirmed() async {
    if (_busy) return;
    final confirmed = await confirmWorkspaceAction(
      context,
      title: 'Create a 7-day invite code?',
      body:
          'Anyone you share this single code with can preview and ask to join ${_workspace.name}.',
      confirmLabel: 'Create code',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      final created = await widget.repository.createInvite(_workspace.id);
      widget.onInviteCreated(created);
      if (mounted) setState(() => _lastInvite = created);
      await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not create invite code.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeInviteConfirmed(WorkspaceInvitation inv) async {
    if (_busy) return;
    final confirmed = await confirmWorkspaceAction(
      context,
      title: 'Revoke this invite code?',
      body: 'This invite code will stop working immediately.',
      confirmLabel: 'Revoke invite',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.revokeInvite(inv.id);
      await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not revoke invitation.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startTransferDialog() async {
    final myId = widget.repository.ownerId;
    final candidates = _members.where((m) => m.userId != myId).toList();
    if (candidates.isEmpty) return;
    WorkspaceMember? chosen = candidates.first;
    final picked = await showDialog<WorkspaceMember>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          actionsAlignment: MainAxisAlignment.center,
          title: const Text('Transfer ownership'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                'Choose a current member to become the new owner of ${_workspace.name}. Ownership stays unchanged until they accept within 7 days.',
                style: HoneyPot.type(14, 500),
              ),
              for (final m in candidates)
                Material(
                  color: chosen?.userId == m.userId
                      ? HoneyPot.honey.withValues(alpha: 0.35)
                      : HoneyPot.groupSurface(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: HoneyPot.outlineSoft(context),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setDialogState(() => chosen = m),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${m.displayName} (@${m.handle})',
                              style: HoneyPot.type(15, 700),
                            ),
                          ),
                          if (chosen?.userId == m.userId)
                            Icon(
                              Icons.check_circle,
                              color: HoneyPot.ink(context),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          actions: [
            PaperButton(
              'Cancel',
              onPressed: () => Navigator.pop(dialogContext),
            ),
            PaperButton(
              'Continue',
              highlighted: true,
              onPressed: () => Navigator.pop(dialogContext, chosen),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final confirmed = await confirmWorkspaceAction(
      context,
      title: 'Send transfer invitation to ${picked.displayName}?',
      body:
          '• Active invite codes created under your ownership will be revoked if ${picked.displayName} accepts.\n• You will remain a member and can leave separately afterwards.\n• The request expires in 7 days.',
      confirmLabel: 'Send transfer invite',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      await widget.repository.requestTransfer(_workspace.id, picked.userId);
      if (!mounted) return;
      _showNotice('Ownership transfer sent to ${picked.displayName}.');
      await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not send ownership transfer request.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelTransferConfirmed(OwnershipTransfer transfer) async {
    final confirmed = await confirmWorkspaceAction(
      context,
      title: 'Cancel ownership transfer?',
      body: 'You will remain the sole owner of ${_workspace.name}.',
      confirmLabel: 'Cancel transfer',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.cancelTransfer(transfer.id);
      if (mounted) _showNotice('Ownership transfer cancelled.');
      await _reload();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not cancel transfer.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteWorkspaceConfirmed() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preview = await widget.repository.previewDeletion(_workspace.id);
      if (!mounted) return;
      setState(() => _busy = false);
      final confirmed = await confirmDeletionConsequences(
        context,
        workspace: _workspace,
        preview: preview,
      );
      if (!confirmed || !mounted) return;
      setState(() => _busy = true);
      final logoPath = preview.logoPath;
      await widget.repository.deleteWorkspace(_workspace.id);
      if (logoPath != null) {
        try {
          await widget.repository.removeLogo(_workspace.id, path: logoPath);
        } catch (_) {
          // Group record is already deleted; cleanup error stays non-blocking.
        }
      }
      if (!mounted) return;
      Navigator.pop(context, MembersExitOutcome.deletedGroup);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete this group.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openMemberDetail(
    WorkspaceMember member,
    List<MemberAlias> memberAliases,
    bool isOwner,
    bool isSelf,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 12,
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: HoneyPot.honey.withValues(alpha: 0.45),
                    child: Text(
                      member.initials,
                      style: HoneyPot.type(16, 800, color: HoneyPot.teal),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(member.displayName, style: HoneyPot.type(18, 800)),
                        Text(
                          '@${member.handle} · ${member.isOwner ? 'Owner' : 'Member'}${isSelf ? ' · You' : ''}',
                          style: HoneyPot.type(
                            14,
                            600,
                            color: HoneyPot.mutedInk(sheetContext),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Text(
                'Private aliases (${memberAliases.length}/$maxMemberAliasesPerTarget)',
                style: HoneyPot.type(14, 700),
              ),
              if (memberAliases.isEmpty)
                Text(
                  'No private aliases added yet. Only you can see aliases you save here.',
                  style: HoneyPot.type(
                    13,
                    500,
                    color: HoneyPot.mutedInk(sheetContext),
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final a in memberAliases)
                      InputChip(
                        label: Text(a.alias),
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _showAliasDialog(member, existing: a);
                        },
                        onDeleted: () {
                          Navigator.pop(sheetContext);
                          _deleteAlias(a);
                        },
                      ),
                  ],
                ),
              if (memberAliases.length < maxMemberAliasesPerTarget)
                PaperButton(
                  'Add private alias',
                  highlighted: true,
                  icon: const Icon(Icons.add, size: 18),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _showAliasDialog(member);
                  },
                ),
              if (isOwner && !member.isOwner)
                PaperButton(
                  'Remove ${member.displayName}',
                  link: true,
                  foregroundColor: Theme.of(sheetContext).colorScheme.error,
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _executeDeparture(member, isSelfLeaving: false);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.repository.ownerId;
    final isOwner = _members.any((m) => m.userId == myId && m.isOwner);
    final selfMember = _members.where((m) => m.userId == myId).firstOrNull;
    final byTarget = _aliasesByTarget();
    final now = DateTime.now();
    final activeTransfer = _transfers
        .where((t) => t.isActivePending(now))
        .firstOrNull;

    final queryMap = <String, List<String>>{
      for (final m in _members)
        m.userId: [
          for (final a in byTarget[m.userId] ?? const <MemberAlias>[]) a.alias,
        ],
    };
    final visibleMembers = resolveRecipients(
      _searchCtrl.text,
      _members,
      privateAliases: queryMap,
    );

    return PaperPage(
      'Members',
      '${_workspace.name} · ${_workspace.kind.label} · ${_members.length} ${_members.length == 1 ? 'member' : 'members'}',
      children: [
        PaperButton(
          'Back',
          onPressed: () => Navigator.pop(context, MembersExitOutcome.unchanged),
        ),
        if (_error != null)
          Text(
            _error!,
            style: HoneyPot.type(
              15,
              700,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        if (_busy) const LinearProgressIndicator(),

        // Group Identity & Logo Card
        Container(
          decoration: HoneyPot.paper(context, HoneyPot.cardRadius),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 14,
                children: [
                  WorkspaceLogoAvatar(
                    workspace: _workspace,
                    bytes: _logoBytes,
                    size: 56,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          _workspace.name,
                          textDirection: writingDirection(_workspace.name),
                          style: HoneyPot.type(19, 800),
                        ),
                        Text(
                          '${_workspace.kind.label} · ${_members.length} ${_members.length == 1 ? 'member' : 'members'}',
                          style: HoneyPot.type(
                            14,
                            600,
                            color: HoneyPot.mutedInk(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (isOwner)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PaperButton(
                      _workspace.logoPath == null
                          ? 'Upload logo'
                          : 'Change logo',
                      subtle: true,
                      horizontalPadding: 12,
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      onPressed: _busy ? () {} : _pickAndSaveLogo,
                    ),
                    if (_workspace.logoPath != null)
                      PaperButton(
                        'Remove logo',
                        link: true,
                        foregroundColor: Theme.of(context).colorScheme.error,
                        onPressed: _busy ? () {} : _removeLogo,
                      ),
                  ],
                ),
            ],
          ),
        ),

        // Member search across display name, @handle, and viewer private aliases
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Search name, @handle or alias',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchCtrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () => setState(_searchCtrl.clear),
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Group members (${visibleMembers.length})',
              style: HoneyPot.type(16, 750),
            ),
            Text(
              'Aliases private to you',
              style: HoneyPot.type(12, 600, color: HoneyPot.mutedInk(context)),
            ),
          ],
        ),

        if (visibleMembers.isEmpty)
          Container(
            decoration: HoneyPot.groupedCard(context, radius: 14),
            padding: const EdgeInsets.all(16),
            child: const Text('No members match that search.'),
          )
        else
          Container(
            decoration: HoneyPot.groupedCard(context),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < visibleMembers.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: HoneyPot.dividerColor(context)),
                  Builder(
                    builder: (context) {
                      final m = visibleMembers[i];
                      final isSelf = m.userId == myId;
                      final aliases = byTarget[m.userId] ?? const [];
                      return InkWell(
                        onTap: () =>
                            _openMemberDetail(m, aliases, isOwner, isSelf),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              Row(
                                spacing: 10,
                                children: [
                                  CircleAvatar(
                                    radius: 20,
                                    backgroundColor: m.isOwner
                                        ? HoneyPot.teal
                                        : HoneyPot.honey.withValues(
                                            alpha: 0.45,
                                          ),
                                    child: Text(
                                      m.initials,
                                      style: HoneyPot.type(
                                        13,
                                        800,
                                        color: m.isOwner
                                            ? HoneyPot.vanilla
                                            : HoneyPot.teal,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          m.displayName,
                                          textDirection: writingDirection(
                                            m.displayName,
                                          ),
                                          style: HoneyPot.type(16, 750),
                                        ),
                                        Text(
                                          '@${m.handle}',
                                          style: HoneyPot.type(
                                            13,
                                            600,
                                            color: HoneyPot.mutedInk(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      if (m.isOwner)
                                        _RoleTag('Owner', highlighted: true),
                                      if (isSelf) _RoleTag('You'),
                                    ],
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  for (final a in aliases)
                                    InputChip(
                                      label: Text(
                                        a.alias,
                                        style: HoneyPot.type(13, 650),
                                      ),
                                      onPressed: () =>
                                          _showAliasDialog(m, existing: a),
                                      onDeleted: () => _deleteAlias(a),
                                    ),
                                  if (aliases.length <
                                      maxMemberAliasesPerTarget)
                                    PaperButton(
                                      aliases.isEmpty
                                          ? '+ Alias (0/$maxMemberAliasesPerTarget)'
                                          : '+ Alias (${aliases.length}/$maxMemberAliasesPerTarget)',
                                      subtle: true,
                                      horizontalPadding: 10,
                                      fontSize: 13,
                                      onPressed: () => _showAliasDialog(m),
                                    )
                                  else
                                    Text(
                                      '5/$maxMemberAliasesPerTarget aliases',
                                      style: HoneyPot.type(
                                        12,
                                        650,
                                        color: HoneyPot.mutedInk(context),
                                      ),
                                    ),
                                  if (isOwner && !m.isOwner)
                                    PaperButton(
                                      'Remove',
                                      link: true,
                                      foregroundColor: Theme.of(context)
                                          .colorScheme
                                          .error,
                                      onPressed: () => _executeDeparture(
                                        m,
                                        isSelfLeaving: false,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),

        // Owner management controls vs Member departure
        const Divider(),
        if (isOwner) ...[
          Text('Owner controls', style: HoneyPot.type(16, 750)),
          PaperButton(
            'Create invite code',
            highlighted: true,
            icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
            onPressed: _busy ? () {} : _createInviteConfirmed,
          ),
          if (_lastInvite case final inv?)
            Container(
              decoration: HoneyPot.paper(context, 14),
              padding: const EdgeInsets.all(12),
              child: SelectableText('Share this code once: ${inv.code}'),
            ),
          for (final inv in _invites.where((i) => i.isActive))
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Active invite · expires ${calendarDay(inv.expiresAt.toLocal())}',
                ),
                PaperButton(
                  'Revoke',
                  link: true,
                  foregroundColor: Theme.of(context).colorScheme.error,
                  onPressed: () => _revokeInviteConfirmed(inv),
                ),
              ],
            ),
          if (_members.length > 1) ...[
            if (activeTransfer != null)
              Container(
                decoration: HoneyPot.groupedCard(context, radius: 14),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text(
                      'Ownership transfer pending',
                      style: HoneyPot.type(15, 750),
                    ),
                    Text(
                      'Waiting for ${_members.where((m) => m.userId == activeTransfer.toUserId).firstOrNull?.displayName ?? 'member'} to accept (expires ${calendarDay(activeTransfer.expiresAt.toLocal())}).',
                      style: HoneyPot.type(13, 550),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PaperButton(
                        'Cancel transfer',
                        link: true,
                        foregroundColor: Theme.of(context).colorScheme.error,
                        onPressed: () =>
                            _cancelTransferConfirmed(activeTransfer),
                      ),
                    ),
                  ],
                ),
              )
            else
              PaperButton(
                'Transfer ownership',
                subtle: true,
                icon: const Icon(Icons.swap_horiz, size: 18),
                onPressed: _busy ? () {} : _startTransferDialog,
              ),
          ],
          const Divider(),
          PaperButton(
            'Delete ${_workspace.kind == WorkspaceKind.family ? 'family group' : 'team'}',
            link: true,
            foregroundColor: Theme.of(context).colorScheme.error,
            onPressed: _busy ? () {} : _deleteWorkspaceConfirmed,
          ),
        ] else ...[
          const Text(
            'Only the group owner can invite members or delete this group.',
          ),
          if (selfMember != null)
            PaperButton(
              'Leave ${_workspace.kind == WorkspaceKind.family ? 'family group' : 'team'}',
              link: true,
              foregroundColor: Theme.of(context).colorScheme.error,
              onPressed: _busy
                  ? () {}
                  : () => _executeDeparture(selfMember, isSelfLeaving: true),
            ),
        ],
      ],
    );
  }
}

class _RoleTag extends StatelessWidget {
  const _RoleTag(this.label, {this.highlighted = false});
  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: highlighted ? HoneyPot.honey : HoneyPot.softSurface(context),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: HoneyPot.type(
        12,
        750,
        color: highlighted ? HoneyPot.teal : HoneyPot.ink(context),
      ),
    ),
  );
}
