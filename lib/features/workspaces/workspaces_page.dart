import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart'
    show EventChannel, MissingPluginException;
import 'package:material_ui/material_ui.dart';

import '../../app/navigation/wind_up_menu.dart';
import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/app_snackbar.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/paper_page.dart';
import '../../shared/writing_direction.dart';
import '../mascot/mascot_widget.dart';
import '../settings/device_profile.dart';
import '../settings/reminder_control.dart';
import '../tasks/personal_schedule.dart';
import '../tasks/personal_tasks.dart';
import '../tasks/task_deadline.dart';
import 'shared_reminders.dart';
import 'workspace_dialogs.dart';
import 'workspace_errors.dart';
import 'workspace_logo_storage.dart';
import 'workspace_members_page.dart';
import 'workspace_models.dart';
import 'workspace_repository.dart';

enum _GroupSection { tasks, checklists }

enum _GroupTaskFilter {
  all('All'),
  unassigned('Up for grabs'),
  mine('Mine'),
  requests('Requests'),
  accepted('Accepted'),
  pending('Pending'),
  negotiating('Suggested'),
  closed('Closed');

  const _GroupTaskFilter(this.label);
  final String label;

  bool matches(SharedTask task, String myId) => switch (this) {
    all => true,
    unassigned => task.state == SharedTaskState.unassigned,
    mine => task.assigneeId == myId,
    requests =>
      task.state == SharedTaskState.pending ||
          task.state == SharedTaskState.negotiating ||
          task.state == SharedTaskState.declined ||
          task.state == SharedTaskState.withdrawn,
    accepted => task.state == SharedTaskState.accepted,
    pending => task.state == SharedTaskState.pending,
    negotiating => task.state == SharedTaskState.negotiating,
    closed =>
      task.state == SharedTaskState.declined ||
          task.state == SharedTaskState.withdrawn,
  };
}

/// Shared planning hub (UI-06 + V2.5 decluttered group view):
/// - Landing view surfaces actionable incoming requests across groups + Your groups.
/// - Only actionable requests (incoming pending or sender deciding a proposal) contribute
///   to the Shared navigation badge. Outgoing waiting requests never inflate it.
/// - Group screen uses one grouped feed (Up for grabs -> Mine -> Assigned / Waiting),
///   one compact All filter pill, a subtle Checklists switch, and one bottom-right + Add.
class WorkspacesPage extends StatefulWidget {
  const WorkspacesPage({
    required this.repository,
    this.profile,
    this.personalSchedule,
    this.initialWorkspaceId,
    this.embedded = false,
    this.badgeNotifier,
    super.key,
  });

  final WorkspaceRepository repository;
  final DeviceProfile? profile;
  final PersonalSchedule? personalSchedule;
  final String? initialWorkspaceId;
  final bool embedded;
  final ValueNotifier<int>? badgeNotifier;

  @override
  State<WorkspacesPage> createState() => _WorkspacesPageState();
}

class _WorkspacesPageState extends State<WorkspacesPage> {
  final _privateAliases = <String, List<String>>{};
  List<Workspace>? _workspaces;
  WorkspaceKind _activeKind = WorkspaceKind.family;
  Workspace? _selected;

  // Cached per-workspace task counts, actionable incoming requests & logos.
  final _summaryCache = <String, ({int open, int waiting})>{};
  final _actionableByGroup = <String, List<SharedTask>>{};
  final _logoCache = <String, Uint8List>{};
  final _logoPathCache = <String, String>{};

  List<WorkspaceMember> _members = const [];
  List<WorkspaceInvitation> _invites = const [];
  List<MemberAlias> _aliases = const [];
  List<OwnershipTransfer> _transfers = const [];
  List<OwnershipTransfer> _incomingTransfers = const [];
  List<SharedTask> _tasks = const [];
  List<SharedChecklist> _checklists = const [];
  Map<String, List<SharedChecklistItem>> _checklistItems = const {};

  _GroupSection _groupSection = _GroupSection.tasks;
  _GroupTaskFilter _taskFilter = _GroupTaskFilter.all;
  String? _expandedTaskId;

  static const _network = EventChannel('kaamdown/network');
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<dynamic>? _networkSub;
  bool _offline = false;
  bool _needsRefresh = false;
  bool _schemaUpdatePending = false;

  bool _loadingList = false;
  bool _loadingDetail = false;
  bool _busy = false;
  int _generation = 0;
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

  // Retained drafts across failed saves or closed modals.
  final _assignTitle = TextEditingController();
  final _assignNotes = TextEditingController();
  final _assignQuery = TextEditingController();
  String? _assignRecipientId;
  String? _assignDueDate;
  DateTime? _assignDueAt;
  CreatedInvite? _lastCreatedInvite;

  String get _myName {
    final name = widget.profile?.displayName?.trim() ?? '';
    return name.isEmpty ? 'Member' : name;
  }

  String get _myHandle => deriveHandle(_myName);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!mounted || _busy) return;
        unawaited(_loadWorkspaces());
      },
    );
    try {
      _networkSub = _network.receiveBroadcastStream().listen((event) {
        if (!mounted) return;
        if (event == 'offline') {
          setState(() {
            _offline = true;
            _needsRefresh = true;
          });
        } else if (event == 'online') {
          final shouldRefresh = _offline || _needsRefresh || _error != null;
          setState(() => _offline = false);
          if (shouldRefresh && !_busy) {
            unawaited(_loadWorkspaces());
          }
        }
      }, onError: (Object _) {});
    } on MissingPluginException {
      // Tests and non-Android hosts skip connectivity events.
    }
    unawaited(_loadWorkspaces());
  }

  @override
  void dispose() {
    _generation++;
    _clearNotice();
    unawaited(_networkSub?.cancel());
    _lifecycle.dispose();
    _assignTitle.dispose();
    _assignNotes.dispose();
    _assignQuery.dispose();
    super.dispose();
  }

  void _clearWorkspaceState() {
    _members = const [];
    _invites = const [];
    _aliases = const [];
    _transfers = const [];
    _privateAliases.clear();
    _tasks = const [];
    _checklists = const [];
    _checklistItems = const {};
    _assignRecipientId = null;
    _expandedTaskId = null;
    _lastCreatedInvite = null;
    _error = null;
    _clearNotice();
  }

  void _updateBadge() {
    final notifier = widget.badgeNotifier;
    if (notifier == null) return;
    final now = DateTime.now();
    var count = 0;
    for (final rows in _actionableByGroup.values) {
      count += rows.length;
    }
    count += _incomingTransfers
        .where((t) => t.isActionableFor(widget.repository.ownerId, now))
        .length;
    if (notifier.value != count) {
      notifier.value = count;
    }
  }

  List<Workspace> _groupsOf(WorkspaceKind kind) =>
      (_workspaces ?? const []).where((w) => w.kind == kind).toList();

  Future<void> _loadWorkspaces({String? selectId}) async {
    final gen = ++_generation;
    setState(() {
      _loadingList = true;
      _error = null;
    });
    try {
      final list = await widget.repository.listWorkspaces();
      final incomingTransfers = await widget.repository.listIncomingTransfers();
      if (!mounted || gen != _generation) return;

      final activeIds = {for (final ws in list) ws.id};
      _logoCache.removeWhere((id, _) => !activeIds.contains(id));
      _logoPathCache.removeWhere((id, _) => !activeIds.contains(id));

      final ownerId = widget.repository.ownerId;
      final summaries = <String, ({int open, int waiting})>{};
      final actionableMap = <String, List<SharedTask>>{};
      for (final ws in list) {
        if (ws.logoPath == null) {
          _logoCache.remove(ws.id);
          _logoPathCache.remove(ws.id);
        } else if (_logoPathCache[ws.id] != ws.logoPath) {
          try {
            final bytes = await widget.repository.downloadLogo(
              ws.id,
              ws.logoPath!,
            );
            if (bytes != null) {
              _logoCache[ws.id] = bytes;
              _logoPathCache[ws.id] = ws.logoPath!;
            }
          } catch (_) {
            // Keep initials fallback when offline or unavailable.
          }
        }
        try {
          final rows = await widget.repository.listTasks(ws.id);
          final open = rows
              .where(
                (t) =>
                    !t.isDone &&
                    (t.state == SharedTaskState.accepted ||
                        t.state == SharedTaskState.unassigned ||
                        t.state == SharedTaskState.pending ||
                        t.state == SharedTaskState.negotiating),
              )
              .length;
          final actionable = rows
              .where((t) => t.isActionableFor(ownerId))
              .toList();
          summaries[ws.id] = (open: open, waiting: actionable.length);
          if (actionable.isNotEmpty) {
            actionableMap[ws.id] = actionable;
          }
        } catch (_) {
          // Leave summary absent if a single workspace fails to load.
        }
      }
      if (!mounted || gen != _generation) return;

      final wanted = selectId ?? _selected?.id ?? widget.initialWorkspaceId;
      Workspace? target;
      if (wanted != null) {
        for (final ws in list) {
          if (ws.id == wanted) target = ws;
        }
      }
      if (target != null) {
        _activeKind = target.kind;
      }

      setState(() {
        _workspaces = list;
        _incomingTransfers = incomingTransfers;
        _schemaUpdatePending =
            widget.repository is WorkspaceSchemaAware &&
            (widget.repository as WorkspaceSchemaAware).schemaUpdateNeeded;
        _summaryCache
          ..clear()
          ..addAll(summaries);
        _actionableByGroup
          ..clear()
          ..addAll(actionableMap);
        _selected = target;
        _loadingList = false;
        _needsRefresh = false;
      });
      _updateBadge();
      if (target != null) {
        await _loadWorkspaceDetail(target);
      } else {
        widget.profile?.setSharedReminders(const []);
      }
    } catch (error) {
      if (!mounted || gen != _generation) return;
      final issue = classifyWorkspaceError(
        error,
        fallback: 'Could not load groups. Please try again.',
      );
      _actionableByGroup.clear();
      _incomingTransfers = const [];
      _updateBadge();
      setState(() {
        if (issue.kind == WorkspaceErrorKind.authRequired ||
            issue.kind == WorkspaceErrorKind.permissionDenied) {
          _workspaces = null;
          _selected = null;
          _clearWorkspaceState();
        }
        _loadingList = false;
        _needsRefresh = true;
        _schemaUpdatePending =
            issue.kind == WorkspaceErrorKind.missingMigration;
        _error = issue.message;
      });
    }
  }

  Future<void> _openWorkspace(Workspace workspace) async {
    _generation++;
    setState(() {
      _activeKind = workspace.kind;
      _selected = workspace;
      _groupSection = _GroupSection.tasks;
      _taskFilter = _GroupTaskFilter.all;
      _clearWorkspaceState();
    });
    await _loadWorkspaceDetail(workspace);
  }

  Future<void> _loadWorkspaceDetail(Workspace workspace) async {
    final gen = ++_generation;
    setState(() {
      _loadingDetail = true;
      _error = null;
    });
    try {
      final members = await widget.repository.listMembers(workspace.id);
      final aliases = await widget.repository.listAliases(workspace.id);
      final transfers = await widget.repository.listTransfers(workspace.id);
      final tasks = await widget.repository.listTasks(workspace.id);
      final checklists = await widget.repository.listChecklists(workspace.id);
      final itemsMap = <String, List<SharedChecklistItem>>{};
      for (final list in checklists) {
        itemsMap[list.id] = await widget.repository.listChecklistItems(list.id);
      }
      final isOwner = members.any(
        (m) => m.userId == widget.repository.ownerId && m.isOwner,
      );
      final invites = isOwner
          ? await widget.repository.listInvites(workspace.id)
          : const <WorkspaceInvitation>[];
      if (!mounted || gen != _generation || _selected?.id != workspace.id) {
        return;
      }
      final ownerId = widget.repository.ownerId;
      final open = tasks
          .where(
            (t) =>
                !t.isDone &&
                (t.state == SharedTaskState.accepted ||
                    t.state == SharedTaskState.unassigned ||
                    t.state == SharedTaskState.pending ||
                    t.state == SharedTaskState.negotiating),
          )
          .length;
      final actionable = tasks
          .where((t) => t.isActionableFor(ownerId))
          .toList();
      final aliasMap = <String, List<String>>{};
      for (final a in aliases) {
        aliasMap.putIfAbsent(a.targetUserId, () => []).add(a.alias);
      }
      setState(() {
        _members = members;
        _aliases = aliases;
        _transfers = transfers;
        _schemaUpdatePending =
            widget.repository is WorkspaceSchemaAware &&
            (widget.repository as WorkspaceSchemaAware).schemaUpdateNeeded;
        _privateAliases
          ..clear()
          ..addAll(aliasMap);
        _tasks = tasks;
        _checklists = checklists;
        _checklistItems = itemsMap;
        _invites = invites;
        _summaryCache[workspace.id] = (open: open, waiting: actionable.length);
        if (actionable.isEmpty) {
          _actionableByGroup.remove(workspace.id);
        } else {
          _actionableByGroup[workspace.id] = actionable;
        }
        _loadingDetail = false;
      });
      _updateBadge();
      widget.profile?.setSharedReminders(
        eligibleSharedReminders(
          ownerId: ownerId,
          tasks: tasks,
          now: DateTime.now(),
        ),
      );
    } catch (error) {
      if (!mounted || gen != _generation || _selected?.id != workspace.id) {
        return;
      }
      final issue = classifyWorkspaceError(
        error,
        fallback: 'Could not load this group. Please try again.',
      );
      widget.profile?.setSharedReminders(const []);
      _actionableByGroup.remove(workspace.id);
      _updateBadge();
      setState(() {
        _clearWorkspaceState();
        _loadingDetail = false;
        _needsRefresh = true;
        _schemaUpdatePending =
            issue.kind == WorkspaceErrorKind.missingMigration;
        _error = issue.kind == WorkspaceErrorKind.permissionDenied
            ? 'You no longer have access to this group.'
            : issue.message;
      });
    }
  }

  String _memberName(String userId) {
    for (final m in _members) {
      if (m.userId == userId) {
        final aliases = _privateAliases[userId];
        return aliases == null || aliases.isEmpty
            ? m.displayName
            : '${aliases.first} (${m.displayName})';
      }
    }
    return 'Member';
  }

  String _shortMemberName(String? userId) {
    if (userId == null) return 'Unassigned';
    return userId == widget.repository.ownerId ? 'you' : _memberName(userId);
  }

  List<SharedTask> _filteredTasks() {
    final myId = widget.repository.ownerId;
    return _tasks.where((task) => _taskFilter.matches(task, myId)).toList();
  }

  Future<void> _openGroupFilterSheet() async {
    final myId = widget.repository.ownerId;
    final chosen = await showModalBottomSheet<_GroupTaskFilter>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          children: [
            Text('Filter group tasks', style: HoneyPot.type(18, 750)),
            const SizedBox(height: 8),
            for (final option in _GroupTaskFilter.values)
              Builder(
                builder: (_) {
                  final count = _tasks
                      .where((t) => option.matches(t, myId))
                      .length;
                  final active = option == _taskFilter;
                  return ListTile(
                    key: ValueKey('group_filter_${option.name}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    selected: active,
                    selectedTileColor: HoneyPot.softSurface(sheetContext),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    title: Text(
                      option.label,
                      style: HoneyPot.type(16, active ? 750 : 600),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Text(
                          '$count',
                          style: HoneyPot.type(
                            14,
                            600,
                            color: HoneyPot.mutedInk(sheetContext),
                          ),
                        ),
                        if (active)
                          Icon(
                            Icons.check,
                            size: 18,
                            color: HoneyPot.ink(sheetContext),
                          ),
                      ],
                    ),
                    onTap: () => Navigator.pop(sheetContext, option),
                  );
                },
              ),
          ],
        ),
      ),
    );
    if (mounted && chosen != null) {
      setState(() => _taskFilter = chosen);
    }
  }

  Future<void> _claimUnassignedTask(Workspace ws, SharedTask task) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      await widget.repository.claimUnassignedTask(task);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _expandedTaskId = null;
      });
      _showNotice('Claimed "${task.title}".');
      await _loadWorkspaceDetail(ws);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            'Already claimed or updated by another member. Refresh and retry.';
      });
    }
  }

  Future<void> _reassignUnassignedTask(Workspace ws, SharedTask task) async {
    final queryCtrl = TextEditingController();
    String? chosenId;
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final candidates = resolveRecipients(
            queryCtrl.text,
            _members,
            privateAliases: _privateAliases,
          );
          if (chosenId != null &&
              !candidates.any((m) => m.userId == chosenId)) {
            chosenId = null;
          }
          return AlertDialog(
            scrollable: true,
            actionsAlignment: MainAxisAlignment.center,
            title: Text('Reassign "${task.title}"'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(
                  'Choose a member to send a fresh acceptance request.',
                  style: HoneyPot.type(14, 500),
                ),
                TextField(
                  controller: queryCtrl,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Search name, @handle or alias',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                if (queryCtrl.text.trim().isNotEmpty && candidates.length > 1)
                  Text(
                    'Multiple members match — pick the exact person:',
                    style: HoneyPot.type(
                      13,
                      700,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                for (final m in candidates)
                  PaperButton(
                    '${m.displayName} (@${m.handle})',
                    highlighted: chosenId == m.userId,
                    subtle: chosenId != m.userId,
                    horizontalPadding: 12,
                    onPressed: () => setDialogState(() => chosenId = m.userId),
                  ),
              ],
            ),
            actions: [
              PaperButton(
                'Cancel',
                onPressed: () => Navigator.pop(dialogContext),
              ),
              PaperButton(
                'Send request',
                highlighted: true,
                onPressed: chosenId == null
                    ? () {}
                    : () => Navigator.pop(dialogContext, chosenId),
              ),
            ],
          );
        },
      ),
    );
    queryCtrl.dispose();
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      await widget.repository.reassignUnassignedTask(task, picked);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _expandedTaskId = null;
      });
      _showNotice('Assignment request sent.');
      await _loadWorkspaceDetail(ws);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not reassign this task. Refresh and try again.';
      });
    }
  }

  Future<void> _respondTransferFromLanding(
    Workspace ws,
    OwnershipTransfer transfer,
    bool accept,
  ) async {
    final confirmed = await confirmWorkspaceAction(
      context,
      title: accept
          ? 'Accept ownership of ${ws.name}?'
          : 'Decline ownership of ${ws.name}?',
      body: accept
          ? '• You will become the group owner and can manage members and invitations.\n• Previous active invites will be revoked.\n• The previous owner will remain a member.'
          : 'The current owner will keep ownership of ${ws.name}.',
      confirmLabel: accept ? 'Accept ownership' : 'Decline',
      destructive: !accept,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      await widget.repository.respondTransfer(transfer.id, accept);
      if (!mounted) return;
      setState(() => _busy = false);
      _showNotice(
        accept
            ? 'You are now the owner of ${ws.name}.'
            : 'Ownership transfer declined.',
      );
      await _loadWorkspaces();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not respond to transfer invitation. Refresh and retry.';
      });
    }
  }

  Future<void> _respondTask(
    Workspace ws,
    SharedTask task,
    SharedTaskAction action, {
    String? dueDate,
    DateTime? dueAt,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      await widget.repository.respondTask(
        task,
        action,
        dueDate: dueDate,
        dueAt: dueAt,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _expandedTaskId = null;
      });
      await _loadWorkspaceDetail(ws);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Task changed or could not be updated. Refresh and retry.';
      });
    }
  }

  Future<void> _toggleSharedDone(Workspace ws, SharedTask task) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.setTaskDone(task, !task.isDone);
      if (!mounted) return;
      setState(() => _busy = false);
      await _loadWorkspaceDetail(ws);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not update completion. Refresh and try again.';
      });
    }
  }

  Future<void> _suggestTime(Workspace ws, SharedTask task) async {
    final base =
        task.dueAt?.toLocal() ?? DateTime.now().add(const Duration(hours: 1));
    final pickedDate = await pickDay(context, calendarDay(base));
    if (!mounted || pickedDate == null) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!mounted || pickedTime == null) return;
    final d = DateTime.parse(pickedDate);
    final proposed = DateTime(
      d.year,
      d.month,
      d.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    final personal = widget.personalSchedule?.tasks ?? const <PersonalTask>[];
    if (hasLocalConflict(proposed, personal)) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Local schedule conflict'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              MascotWidget(
                state: MascotState.conflict,
                size: 78,
                interactive: false,
              ),
              Text(
                'You have a private task near this time. Only the time you suggest will be shared — never your private task details.',
              ),
            ],
          ),
          actions: [
            PaperButton(
              'Pick another',
              onPressed: () => Navigator.pop(context, false),
            ),
            PaperButton(
              'Suggest anyway',
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    await _respondTask(ws, task, SharedTaskAction.propose, dueAt: proposed);
  }

  Future<void> _openCreateDialog() async {
    final created = await showDialog<Workspace>(
      context: context,
      builder: (_) => _CreateGroupDialog(
        initialKind: _activeKind,
        repository: widget.repository,
        displayName: _myName,
        handle: _myHandle,
      ),
    );
    if (created != null && mounted) {
      _showNotice('${created.name} created.');
      await _loadWorkspaces(selectId: created.id);
    }
  }

  Future<void> _openJoinDialog() async {
    final joinedId = await showDialog<String>(
      context: context,
      builder: (_) => _JoinGroupDialog(
        repository: widget.repository,
        displayName: _myName,
        handle: _myHandle,
      ),
    );
    if (joinedId != null && mounted) {
      _showNotice('Joined group.');
      await _loadWorkspaces(selectId: joinedId);
    }
  }

  Future<void> _openMembersPage(Workspace ws) async {
    _clearNotice();
    final outcome = await Navigator.of(context).push<MembersExitOutcome>(
      MaterialPageRoute<MembersExitOutcome>(
        builder: (_) => WorkspaceMembersPage(
          workspace: ws,
          repository: widget.repository,
          initialMembers: _members,
          initialInvites: _invites,
          initialAliases: _aliases,
          initialTransfers: _transfers,
          initialLogoBytes: _logoCache[ws.id],
          initialCreatedInvite: _lastCreatedInvite,
          onInviteCreated: (inv) => _lastCreatedInvite = inv,
          onChanged: () => _loadWorkspaceDetail(ws),
        ),
      ),
    );
    if (!mounted) return;
    if (outcome == MembersExitOutcome.deletedGroup ||
        outcome == MembersExitOutcome.leftGroup) {
      widget.profile?.setSharedReminders(const []);
      _logoCache.remove(ws.id);
      _logoPathCache.remove(ws.id);
      _actionableByGroup.remove(ws.id);
      setState(() {
        _selected = null;
        _clearWorkspaceState();
      });
      _showNotice(
        outcome == MembersExitOutcome.deletedGroup
            ? '${ws.name} deleted.'
            : 'You left ${ws.name}.',
      );
      await _loadWorkspaces();
      return;
    }
    await _loadWorkspaces(selectId: ws.id);
  }

  Future<void> _openChecklistsPage(Workspace ws) async {
    _clearNotice();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _ChecklistsPage(
          workspace: ws,
          repository: widget.repository,
          members: _members,
          privateAliases: _privateAliases,
          initialLists: _checklists,
          initialItems: _checklistItems,
          onChanged: () => _loadWorkspaceDetail(ws),
        ),
      ),
    );
    if (mounted) await _loadWorkspaceDetail(ws);
  }

  Future<void> _openAssignSheet(Workspace ws) async {
    _clearNotice();
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _AssignTaskPage(
          workspace: ws,
          repository: widget.repository,
          members: _members,
          privateAliases: _privateAliases,
          titleController: _assignTitle,
          notesController: _assignNotes,
          queryController: _assignQuery,
          initialRecipientId: _assignRecipientId,
          initialDueDate: _assignDueDate,
          initialDueAt: _assignDueAt,
          onDraftChange: (recipient, date, at) {
            _assignRecipientId = recipient;
            _assignDueDate = date;
            _assignDueAt = at;
          },
        ),
      ),
    );
    if (sent == true && mounted) {
      _assignTitle.clear();
      _assignNotes.clear();
      _assignQuery.clear();
      setState(() {
        _assignRecipientId = null;
        _assignDueDate = null;
        _assignDueAt = null;
      });
      _showNotice(
        _assignRecipientId == null || _assignRecipientId == _anyoneRecipient
            ? 'Posted for anyone in ${ws.name}.'
            : 'Request sent to ${ws.name}.',
      );
      await _loadWorkspaceDetail(ws);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = _selected;
    final header = Container(
      color: HoneyPot.teal,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 8,
        children: [
          if (!widget.embedded && ws == null)
            IconButton(
              tooltip: 'Back',
              color: HoneyPot.vanilla,
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back),
            )
          else if (ws != null)
            IconButton(
              tooltip: 'All groups',
              color: HoneyPot.vanilla,
              onPressed: () => setState(() {
                _selected = null;
                _clearWorkspaceState();
              }),
              icon: const Icon(Icons.arrow_back),
            ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                ws == null ? 'Shared' : ws.name,
                overflow: TextOverflow.ellipsis,
                style: HoneyPot.type(
                  24,
                  800,
                  color: HoneyPot.vanilla,
                  height: 1.2,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh',
            color: HoneyPot.vanilla,
            onPressed: _busy
                ? null
                : () =>
                      ws == null ? _loadWorkspaces() : _loadWorkspaceDetail(ws),
            icon: const Icon(Icons.refresh),
          ),
          if (widget.embedded && ws == null)
            const WindUpMenu(compact: true, onHeader: true),
        ],
      ),
    );

    final body = ListView(
      padding: EdgeInsets.zero,
      children: [
        header,
        Padding(
          padding: EdgeInsets.fromLTRB(
            HoneyPot.gutter,
            16,
            HoneyPot.gutter,
            ws != null && _groupSection == _GroupSection.tasks ? 88 : 28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              if (_offline)
                Semantics(
                  liveRegion: true,
                  child: Row(
                    spacing: 10,
                    children: [
                      const MascotWidget(
                        state: MascotState.offline,
                        size: 46,
                        interactive: false,
                      ),
                      Expanded(
                        child: Text(
                          'Offline · Changes will refresh when you reconnect.',
                          style: HoneyPot.type(
                            14,
                            650,
                            color: HoneyPot.mutedInk(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (_needsRefresh && _error == null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Needs refresh · Tap Refresh for the latest updates.',
                    style: HoneyPot.type(
                      14,
                      650,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                ),
              if (_schemaUpdatePending && _error == null)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    decoration: HoneyPot.groupedCard(context, radius: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Text(
                      'Group logos, private aliases and ownership transfers need the pending V2.5 database update. Existing groups, tasks and checklists still work.',
                      style: HoneyPot.type(
                        13,
                        600,
                        color: HoneyPot.mutedInk(context),
                      ),
                    ),
                  ),
                ),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: HoneyPot.type(
                      15,
                      650,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_loadingList || _loadingDetail || _busy)
                const LinearProgressIndicator(),
              if (ws == null) _buildLanding() else _buildGroupDetail(ws),
            ],
          ),
        ),
      ],
    );

    final content = Stack(
      children: [
        body,
        if (ws != null && _groupSection == _GroupSection.tasks)
          Positioned(
            right: HoneyPot.gutter,
            bottom: 16,
            child: Semantics(
              button: true,
              label: 'Add task to ${ws.name}',
              child: Material(
                color: HoneyPot.honey,
                elevation: 3,
                shadowColor: Colors.black38,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  key: const ValueKey('group_add_task_button'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _openAssignSheet(ws),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        const Icon(Icons.add, size: 20, color: HoneyPot.teal),
                        Text(
                          'Add',
                          style: HoneyPot.type(16, 750, color: HoneyPot.teal),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (widget.embedded) {
      return ColoredBox(color: HoneyPot.surface(context), child: content);
    }
    return Scaffold(
      backgroundColor: HoneyPot.teal,
      body: SafeArea(
        child: ColoredBox(color: HoneyPot.surface(context), child: content),
      ),
    );
  }

  Future<void> _respondFromLanding(
    Workspace ws,
    SharedTask task,
    SharedTaskAction action,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    _clearNotice();
    try {
      await widget.repository.respondTask(task, action);
      if (!mounted) return;
      setState(() => _busy = false);
      await _loadWorkspaces();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Task changed or could not be updated. Refresh and retry.';
      });
    }
  }

  Widget _buildLanding() {
    final now = DateTime.now();
    final allGroups = _workspaces ?? const <Workspace>[];
    final byId = {for (final ws in allGroups) ws.id: ws};
    final actionableItems = <({Workspace ws, SharedTask task})>[];
    for (final ws in allGroups) {
      final rows = _actionableByGroup[ws.id] ?? const [];
      for (final task in rows) {
        actionableItems.add((ws: ws, task: task));
      }
    }
    final myId = widget.repository.ownerId;
    final actionableTransfers = <({Workspace ws, OwnershipTransfer transfer})>[
      for (final t in _incomingTransfers)
        if (t.isActionableFor(myId, now) && byId[t.workspaceId] != null)
          (ws: byId[t.workspaceId]!, transfer: t),
    ];
    final totalActionable = actionableItems.length + actionableTransfers.length;
    final familyGroups = _groupsOf(WorkspaceKind.family);
    final teamGroups = _groupsOf(WorkspaceKind.team);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (totalActionable > 0) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Needs your response',
                  style: HoneyPot.type(17, 750),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: HoneyPot.honey,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$totalActionable',
                  style: HoneyPot.type(13, 800, color: HoneyPot.teal),
                ),
              ),
            ],
          ),
          for (final item in actionableTransfers)
            Container(
              decoration: HoneyPot.paper(context, 14),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text(
                    'Ownership transfer · ${item.ws.name}',
                    style: HoneyPot.type(16, 750),
                  ),
                  Text(
                    'You were invited to become owner · expires ${calendarDay(item.transfer.expiresAt.toLocal())}',
                    style: HoneyPot.type(
                      13,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PaperButton(
                        'Accept ownership',
                        highlighted: true,
                        horizontalPadding: 14,
                        onPressed: () => _respondTransferFromLanding(
                          item.ws,
                          item.transfer,
                          true,
                        ),
                      ),
                      PaperButton(
                        'Decline',
                        link: true,
                        onPressed: () => _respondTransferFromLanding(
                          item.ws,
                          item.transfer,
                          false,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          for (final item in actionableItems)
            Container(
              decoration: HoneyPot.paper(context, 14),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text(
                    item.task.title,
                    textDirection: writingDirection(item.task.title),
                    style: HoneyPot.type(16, 750),
                  ),
                  Text(
                    [
                      item.ws.name,
                      if (item.task.day != null)
                        dayLabel(item.task.day!).split(' · ').first,
                      if (item.task.time != null)
                        item.task.time!.format(context),
                      if (item.task.state == SharedTaskState.negotiating)
                        'New time suggested',
                    ].join(' · '),
                    style: HoneyPot.type(
                      13,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (item.task.state == SharedTaskState.pending &&
                          item.task.assigneeId == myId) ...[
                        PaperButton(
                          'Accept',
                          highlighted: true,
                          horizontalPadding: 14,
                          onPressed: () => _respondFromLanding(
                            item.ws,
                            item.task,
                            SharedTaskAction.accept,
                          ),
                        ),
                        PaperButton(
                          'Suggest time',
                          subtle: true,
                          horizontalPadding: 12,
                          onPressed: () async {
                            await _openWorkspace(item.ws);
                            if (mounted) {
                              await _suggestTime(item.ws, item.task);
                            }
                          },
                        ),
                        PaperButton(
                          'Decline',
                          link: true,
                          onPressed: () => _respondFromLanding(
                            item.ws,
                            item.task,
                            SharedTaskAction.decline,
                          ),
                        ),
                      ] else if (item.task.state ==
                              SharedTaskState.negotiating &&
                          item.task.senderId == myId) ...[
                        PaperButton(
                          'Agree',
                          highlighted: true,
                          horizontalPadding: 14,
                          onPressed: () => _respondFromLanding(
                            item.ws,
                            item.task,
                            SharedTaskAction.agree,
                          ),
                        ),
                        PaperButton(
                          'Keep original',
                          subtle: true,
                          horizontalPadding: 12,
                          onPressed: () => _respondFromLanding(
                            item.ws,
                            item.task,
                            SharedTaskAction.rejectSuggestion,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
        ],

        Semantics(
          header: true,
          child: Text('Your groups', style: HoneyPot.type(17, 750)),
        ),

        if (!_loadingList && _workspaces != null && _workspaces!.isEmpty)
          Container(
            decoration: HoneyPot.groupedCard(context),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text('No shared groups yet', style: HoneyPot.type(17, 700)),
                Text(
                  'Create a family group or team, or join one with an invite code.',
                  style: HoneyPot.type(
                    14,
                    500,
                    color: HoneyPot.mutedInk(context),
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (familyGroups.isNotEmpty)
            Material(
              color: HoneyPot.groupSurface(context),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(HoneyPot.cardRadius),
                side: HoneyPot.outlineSoft(context),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < familyGroups.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, color: HoneyPot.dividerColor(context)),
                    _SharedGroupTile(
                      workspace: familyGroups[i],
                      logoBytes: _logoCache[familyGroups[i].id],
                      summary: _summaryCache[familyGroups[i].id],
                      onTap: () => _openWorkspace(familyGroups[i]),
                    ),
                  ],
                ],
              ),
            ),
          if (teamGroups.isNotEmpty)
            Material(
              color: HoneyPot.groupSurface(context),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(HoneyPot.cardRadius),
                side: HoneyPot.outlineSoft(context),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < teamGroups.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, color: HoneyPot.dividerColor(context)),
                    _SharedGroupTile(
                      workspace: teamGroups[i],
                      logoBytes: _logoCache[teamGroups[i].id],
                      summary: _summaryCache[teamGroups[i].id],
                      onTap: () => _openWorkspace(teamGroups[i]),
                    ),
                  ],
                ],
              ),
            ),
        ],

        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final stack = constraints.maxWidth < 290 || scale > 1.35;
            final createBtn = PaperButton(
              'Create group',
              highlighted: true,
              horizontalPadding: 14,
              icon: const Icon(Icons.add, size: 18),
              onPressed: _openCreateDialog,
            );
            final joinBtn = PaperButton(
              'Join group',
              subtle: true,
              horizontalPadding: 14,
              onPressed: _openJoinDialog,
            );
            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [createBtn, joinBtn],
              );
            }
            return Row(
              spacing: 10,
              children: [
                Expanded(child: createBtn),
                Expanded(child: joinBtn),
              ],
            );
          },
        ),

        Row(
          children: [
            Icon(
              Icons.shield_outlined,
              size: 16,
              color: HoneyPot.mutedInk(context),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Personal tasks and recordings aren’t shared here.',
                style: HoneyPot.type(
                  13,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTaskGroupCard(
    Workspace ws,
    String? heading,
    List<SharedTask> items, {
    bool accent = false,
  }) {
    final headingColor = accent ? HoneyPot.teal : HoneyPot.mutedInk(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (heading != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    heading,
                    style: HoneyPot.type(
                      12,
                      800,
                      color: headingColor,
                      spacing: 0.6,
                    ),
                  ),
                ),
                Text(
                  '${items.length}',
                  style: HoneyPot.type(12, 750, color: headingColor),
                ),
              ],
            ),
          ),
        Container(
          decoration: HoneyPot.groupedCard(context),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, color: HoneyPot.dividerColor(context)),
                _buildTaskRow(ws, items[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGroupDetail(Workspace ws) {
    final filtered = _filteredTasks();
    final isTasks = _groupSection == _GroupSection.tasks;
    final myId = widget.repository.ownerId;
    final memberLabel = _members.isEmpty
        ? ws.kind.label
        : '${ws.kind == WorkspaceKind.family ? 'Family group' : 'Team'} · ${_members.length} ${_members.length == 1 ? 'member' : 'members'}';

    final upForGrabs = <SharedTask>[];
    final mine = <SharedTask>[];
    final other = <SharedTask>[];
    if (_taskFilter == _GroupTaskFilter.all) {
      for (final task in filtered) {
        if (task.state == SharedTaskState.unassigned) {
          upForGrabs.add(task);
        } else if (task.assigneeId == myId) {
          mine.add(task);
        } else {
          other.add(task);
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        // Single clean header row: logo + group meta + subtle Members / Settings icon.
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 12,
          children: [
            WorkspaceLogoAvatar(
              workspace: ws,
              bytes: _logoCache[ws.id],
              size: 44,
            ),
            Expanded(
              child: Text(
                memberLabel,
                style: HoneyPot.type(
                  14,
                  600,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('group_members_button'),
              tooltip: 'Members & group settings',
              icon: const Icon(Icons.group_outlined),
              onPressed: () => _openMembersPage(ws),
            ),
          ],
        ),

        if (isTasks) ...[
          // Single compact toolbar: one All filter pill + subtle Checklists switch.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              PaperButton(
                _taskFilter == _GroupTaskFilter.all ? 'All' : _taskFilter.label,
                key: const ValueKey('group_filter_button'),
                subtle: _taskFilter == _GroupTaskFilter.all,
                highlighted: _taskFilter != _GroupTaskFilter.all,
                horizontalPadding: 14,
                trailing: true,
                icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                onPressed: _openGroupFilterSheet,
              ),
              PaperButton(
                _checklists.isEmpty
                    ? 'Checklists'
                    : 'Checklists (${_checklists.length})',
                key: const ValueKey('group_checklists_button'),
                link: true,
                horizontalPadding: 10,
                icon: const Icon(Icons.checklist_outlined, size: 18),
                onPressed: () =>
                    setState(() => _groupSection = _GroupSection.checklists),
              ),
            ],
          ),

          if (filtered.isEmpty)
            Container(
              decoration: HoneyPot.groupedCard(context),
              padding: const EdgeInsets.all(20),
              child: Text(
                _taskFilter == _GroupTaskFilter.all
                    ? 'No shared tasks yet. Tap + Add to post one for anyone or assign a member.'
                    : 'No matching tasks.',
                style: HoneyPot.type(
                  15,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            )
          else if (_taskFilter == _GroupTaskFilter.all) ...[
            if (upForGrabs.isNotEmpty)
              _buildTaskGroupCard(
                ws,
                'UP FOR GRABS (ANYONE)',
                upForGrabs,
                accent: true,
              ),
            if (mine.isNotEmpty) _buildTaskGroupCard(ws, 'MINE', mine),
            if (other.isNotEmpty)
              _buildTaskGroupCard(ws, 'ASSIGNED / WAITING', other),
          ] else
            _buildTaskGroupCard(ws, null, filtered),
        ] else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: PaperButton(
              'Back to tasks',
              link: true,
              icon: const Icon(Icons.arrow_back, size: 17),
              onPressed: () =>
                  setState(() => _groupSection = _GroupSection.tasks),
            ),
          ),
          if (_checklists.isEmpty)
            Container(
              decoration: HoneyPot.groupedCard(context),
              padding: const EdgeInsets.all(20),
              child: Text(
                'No checklists yet. Open checklists to create one.',
                style: HoneyPot.type(
                  15,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            )
          else
            Material(
              color: HoneyPot.groupSurface(context),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(HoneyPot.cardRadius),
                side: HoneyPot.outlineSoft(context),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < _checklists.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, color: HoneyPot.dividerColor(context)),
                    Builder(
                      builder: (_) {
                        final list = _checklists[i];
                        final items = _checklistItems[list.id] ?? const [];
                        final doneCount = items.where((x) => x.isDone).length;
                        return ListTile(
                          leading: const Icon(Icons.checklist_outlined),
                          title: Text(
                            list.title,
                            style: HoneyPot.type(16, 650),
                          ),
                          subtitle: Text(
                            '$doneCount of ${items.length} done',
                            style: HoneyPot.type(
                              13,
                              500,
                              color: HoneyPot.mutedInk(context),
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _openChecklistsPage(ws),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: PaperButton(
              'Manage checklists',
              highlighted: true,
              horizontalPadding: 16,
              onPressed: () => _openChecklistsPage(ws),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _openSharedReminderDialog(Workspace ws, SharedTask task) async {
    final profile = widget.profile;
    final dueAt = task.dueAt;
    if (profile == null || dueAt == null) return;
    final rid = sharedReminderId(ws.id, task.id);
    final localDue = dueAt.toLocal();
    final day = calendarDay(localDue);
    final dueClock = TimeOfDay.fromDateTime(localDue);
    var draftConfig = profile.configFor(rid) ?? ReminderConfig(at: dueAt);
    TimeOfDay? selectedClock = TimeOfDay.fromDateTime(draftConfig.at.toLocal());

    final action = await showDialog<({bool remove, ReminderConfig? config})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          actionsAlignment: MainAxisAlignment.center,
          title: Text('Reminder · ${task.title}'),
          content: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: ReminderControl(
              day: day,
              time: dueClock,
              custom: true,
              selected: selectedClock,
              config: draftConfig,
              onConfigChange: (cfg) => setDialogState(() {
                if (cfg == null) {
                  selectedClock = null;
                } else {
                  draftConfig = cfg;
                  selectedClock = TimeOfDay.fromDateTime(cfg.at.toLocal());
                }
              }),
              onChange: (clock) => setDialogState(() {
                selectedClock = clock;
                if (clock != null) {
                  final nextAt = onTaskDay(day, clock) ?? dueAt;
                  draftConfig = draftConfig.copyWith(at: nextAt);
                }
              }),
            ),
          ),
          actions: [
            PaperButton(
              'Cancel',
              onPressed: () => Navigator.pop(dialogContext),
            ),
            if (profile.reminderFor(rid) != null)
              PaperButton(
                'Remove',
                link: true,
                foregroundColor: Theme.of(context).colorScheme.error,
                onPressed: () =>
                    Navigator.pop(dialogContext, (remove: true, config: null)),
              ),
            PaperButton(
              'Save',
              highlighted: true,
              onPressed: () => Navigator.pop(dialogContext, (
                remove: selectedClock == null,
                config: selectedClock == null ? null : draftConfig,
              )),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    profile.chooseConfig(rid, action.remove ? null : action.config);
    await profile.sync();
    if (mounted) setState(() {});
  }

  Widget _buildTaskRow(Workspace ws, SharedTask task) {
    final myId = widget.repository.ownerId;
    final isOwner = _members.any((m) => m.userId == myId && m.isOwner);
    final expanded = _expandedTaskId == task.id;
    final subtitleParts = <String>[
      task.state == SharedTaskState.unassigned
          ? 'Unassigned group work · Claim voluntarily'
          : 'Assigned to ${_shortMemberName(task.assigneeId)}',
      if (task.state == SharedTaskState.pending ||
          task.state == SharedTaskState.negotiating)
        'From ${_shortMemberName(task.senderId)}',
      if (task.day != null) dayLabel(task.day!),
      if (task.time != null) task.time!.format(context),
      if (task.isDone) 'Done',
    ];
    final badgeText = task.isDone
        ? 'Done'
        : switch (task.state) {
            SharedTaskState.pending => 'Pending',
            SharedTaskState.negotiating => 'Suggested',
            SharedTaskState.accepted => 'Accepted',
            SharedTaskState.declined => 'Declined',
            SharedTaskState.withdrawn => 'Withdrawn',
            SharedTaskState.unassigned => 'Unassigned',
          };

    final canAct =
        task.state == SharedTaskState.unassigned ||
        (task.state == SharedTaskState.pending &&
            (task.assigneeId == myId || task.senderId == myId)) ||
        (task.state == SharedTaskState.negotiating && task.senderId == myId) ||
        (task.state == SharedTaskState.accepted && task.assigneeId == myId);

    return InkWell(
      onTap: canAct
          ? () => setState(() => _expandedTaskId = expanded ? null : task.id)
          : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    task.title,
                    textDirection: writingDirection(task.title),
                    style: HoneyPot.type(16, 800).copyWith(
                      decoration: task.isDone
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.fromBorderSide(HoneyPot.outline(context)),
                  ),
                  child: Text(badgeText, style: HoneyPot.type(12, 700)),
                ),
              ],
            ),
            Text(subtitleParts.join(' · '), style: HoneyPot.type(14, 600)),
            if (task.state == SharedTaskState.negotiating &&
                (task.proposedDueAt != null || task.proposedDueDate != null))
              Text(
                'Suggested: ${task.proposedDueAt != null ? "${dayLabel(calendarDay(task.proposedDueAt!.toLocal()))} · ${TimeOfDay.fromDateTime(task.proposedDueAt!.toLocal()).format(context)}" : dayLabel(task.proposedDueDate!)}',
                style: HoneyPot.type(13, 750),
              ),
            if (task.state == SharedTaskState.unassigned)
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PaperButton(
                      "I'll take it",
                      highlighted: true,
                      horizontalPadding: 14,
                      onPressed: () => _claimUnassignedTask(ws, task),
                    ),
                    if (isOwner && expanded)
                      PaperButton(
                        'Reassign',
                        subtle: true,
                        horizontalPadding: 12,
                        onPressed: () => _reassignUnassignedTask(ws, task),
                      ),
                  ],
                ),
              )
            else if (canAct && !expanded)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.keyboard_arrow_down, size: 18),
                  const SizedBox(width: 4),
                  Text(
                    task.state == SharedTaskState.accepted
                        ? 'Actions'
                        : 'View request',
                    style: HoneyPot.type(13, 750),
                  ),
                ],
              ),
            if (expanded && task.state != SharedTaskState.unassigned) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (task.state == SharedTaskState.pending &&
                      task.assigneeId == myId) ...[
                    PaperButton(
                      'Accept',
                      highlighted: true,
                      horizontalPadding: 12,
                      onPressed: () =>
                          _respondTask(ws, task, SharedTaskAction.accept),
                    ),
                    PaperButton(
                      'Suggest time',
                      horizontalPadding: 12,
                      onPressed: () => _suggestTime(ws, task),
                    ),
                    PaperButton(
                      'Decline',
                      link: true,
                      onPressed: () =>
                          _respondTask(ws, task, SharedTaskAction.decline),
                    ),
                  ],
                  if (task.state == SharedTaskState.negotiating &&
                      task.senderId == myId) ...[
                    PaperButton(
                      'Agree',
                      highlighted: true,
                      horizontalPadding: 12,
                      onPressed: () =>
                          _respondTask(ws, task, SharedTaskAction.agree),
                    ),
                    PaperButton(
                      'Keep original',
                      horizontalPadding: 12,
                      onPressed: () => _respondTask(
                        ws,
                        task,
                        SharedTaskAction.rejectSuggestion,
                      ),
                    ),
                  ],
                  if ((task.state == SharedTaskState.pending ||
                          task.state == SharedTaskState.negotiating) &&
                      task.senderId == myId)
                    PaperButton(
                      'Withdraw',
                      link: true,
                      onPressed: () =>
                          _respondTask(ws, task, SharedTaskAction.withdraw),
                    ),
                  if (task.state == SharedTaskState.accepted &&
                      task.assigneeId == myId) ...[
                    PaperButton(
                      task.isDone ? 'Undo' : 'Mark done',
                      highlighted: !task.isDone,
                      horizontalPadding: 12,
                      onPressed: () => _toggleSharedDone(ws, task),
                    ),
                    if (!task.isDone &&
                        task.dueAt != null &&
                        task.dueAt!.isAfter(DateTime.now()) &&
                        widget.profile?.ready == true)
                      PaperButton(
                        widget.profile!.reminderFor(
                                  sharedReminderId(ws.id, task.id),
                                ) ==
                                null
                            ? 'Set reminder or alarm'
                            : widget.profile!
                                      .configFor(
                                        sharedReminderId(ws.id, task.id),
                                      )
                                      ?.mode ==
                                  ReminderAlertType.alarm
                            ? 'Edit alarm'
                            : 'Edit reminder',
                        link: true,
                        onPressed: () => _openSharedReminderDialog(ws, task),
                      ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SharedGroupTile extends StatelessWidget {
  const _SharedGroupTile({
    required this.workspace,
    required this.onTap,
    this.logoBytes,
    this.summary,
  });

  final Workspace workspace;
  final Uint8List? logoBytes;
  final ({int open, int waiting})? summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = summary == null
        ? workspace.kind.label
        : '${summary!.open} open ${summary!.open == 1 ? 'task' : 'tasks'}${summary!.waiting > 0 ? ' · ${summary!.waiting} ${summary!.waiting == 1 ? 'needs' : 'need'} response' : ''}';
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            spacing: 14,
            children: [
              WorkspaceLogoAvatar(
                workspace: workspace,
                bytes: logoBytes,
                size: 40,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(workspace.name, style: HoneyPot.type(16, 700)),
                    Text(
                      subtitle,
                      style: HoneyPot.type(
                        13,
                        500,
                        color: HoneyPot.mutedInk(context),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: HoneyPot.mutedInk(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- Focused sub-pages so the main Teams screen stays calm & uncluttered ---

class _ChecklistsPage extends StatefulWidget {
  const _ChecklistsPage({
    required this.workspace,
    required this.repository,
    required this.members,
    required this.privateAliases,
    required this.initialLists,
    required this.initialItems,
    required this.onChanged,
  });

  final Workspace workspace;
  final WorkspaceRepository repository;
  final List<WorkspaceMember> members;
  final Map<String, List<String>> privateAliases;
  final List<SharedChecklist> initialLists;
  final Map<String, List<SharedChecklistItem>> initialItems;
  final Future<void> Function() onChanged;

  @override
  State<_ChecklistsPage> createState() => _ChecklistsPageState();
}

class _ChecklistsPageState extends State<_ChecklistsPage> {
  late List<SharedChecklist> _lists = widget.initialLists;
  late Map<String, List<SharedChecklistItem>> _items = widget.initialItems;
  final _newListCtrl = TextEditingController();
  final _newItemCtrls = <String, TextEditingController>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _newListCtrl.dispose();
    for (final c in _newItemCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _memberName(String userId) {
    for (final m in widget.members) {
      if (m.userId == userId) {
        final aliases = widget.privateAliases[userId];
        return aliases == null || aliases.isEmpty
            ? m.displayName
            : '${aliases.first} (${m.displayName})';
      }
    }
    return 'Member';
  }

  Future<void> _reload() async {
    try {
      final lists = await widget.repository.listChecklists(widget.workspace.id);
      final map = <String, List<SharedChecklistItem>>{};
      for (final list in lists) {
        map[list.id] = await widget.repository.listChecklistItems(list.id);
      }
      if (!mounted) return;
      setState(() {
        _lists = lists;
        _items = map;
      });
      await widget.onChanged();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not refresh checklists.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.repository.ownerId;
    return PaperPage(
      'Shared checklists',
      widget.workspace.name,
      children: [
        PaperButton('Back', onPressed: () => Navigator.pop(context)),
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
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 220,
              child: PaperField(
                'New checklist name',
                _newListCtrl,
                enabled: !_busy,
              ),
            ),
            PaperButton(
              'Create list',
              highlighted: true,
              onPressed: () async {
                final title = _newListCtrl.text.trim();
                if (title.isEmpty) return;
                setState(() {
                  _busy = true;
                  _error = null;
                });
                try {
                  await widget.repository.createChecklist(
                    widget.workspace.id,
                    title,
                  );
                  _newListCtrl.clear();
                  await _reload();
                } catch (_) {
                  if (mounted) {
                    setState(() => _error = 'Could not create checklist.');
                  }
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
            ),
          ],
        ),
        for (final list in _lists)
          Container(
            decoration: HoneyPot.paper(context, 14),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text(list.title, style: HoneyPot.type(17, 800)),
                for (final item in _items[list.id] ?? const [])
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: HoneyPot.type(15, 700).copyWith(
                              decoration: item.isDone
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          Text(
                            item.claimedBy == null
                                ? 'Available'
                                : 'Claimed by ${_memberName(item.claimedBy!)}',
                            style: HoneyPot.type(13, 600),
                          ),
                        ],
                      ),
                      if (item.claimedBy == null)
                        PaperButton(
                          "I'll do it",
                          horizontalPadding: 12,
                          onPressed: () async {
                            setState(() {
                              _busy = true;
                              _error = null;
                            });
                            try {
                              await widget.repository.claimItem(item.id);
                              await _reload();
                            } catch (e) {
                              if (mounted) {
                                setState(
                                  () => _error =
                                      e.toString().contains('Already claimed')
                                      ? e.toString()
                                      : 'Another member may have claimed this item first.',
                                );
                              }
                              await _reload();
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                        )
                      else if (item.claimedBy == myId)
                        Wrap(
                          spacing: 6,
                          children: [
                            PaperButton(
                              item.isDone ? 'Reopen' : 'Done',
                              horizontalPadding: 10,
                              onPressed: () async {
                                setState(() {
                                  _busy = true;
                                  _error = null;
                                });
                                try {
                                  await widget.repository.setItemDone(
                                    item.id,
                                    !item.isDone,
                                  );
                                  await _reload();
                                } catch (_) {
                                  if (mounted) {
                                    setState(
                                      () => _error = 'Could not update item.',
                                    );
                                  }
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                              },
                            ),
                            PaperButton(
                              'Release',
                              link: true,
                              onPressed: () async {
                                setState(() {
                                  _busy = true;
                                  _error = null;
                                });
                                try {
                                  await widget.repository.releaseItem(item.id);
                                  await _reload();
                                } catch (_) {
                                  if (mounted) {
                                    setState(
                                      () => _error = 'Could not release item.',
                                    );
                                  }
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                              },
                            ),
                          ],
                        ),
                    ],
                  ),
                Builder(
                  builder: (context) {
                    final ctrl = _newItemCtrls.putIfAbsent(
                      list.id,
                      TextEditingController.new,
                    );
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: 200,
                          child: PaperField('Add item', ctrl, enabled: !_busy),
                        ),
                        PaperButton(
                          'Add',
                          horizontalPadding: 12,
                          onPressed: () async {
                            final title = ctrl.text.trim();
                            if (title.isEmpty) return;
                            setState(() {
                              _busy = true;
                              _error = null;
                            });
                            try {
                              await widget.repository.addChecklistItem(
                                workspaceId: widget.workspace.id,
                                checklistId: list.id,
                                title: title,
                              );
                              ctrl.clear();
                              await _reload();
                            } catch (_) {
                              if (mounted) {
                                setState(() => _error = 'Could not add item.');
                              }
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AssignTaskPage extends StatefulWidget {
  const _AssignTaskPage({
    required this.workspace,
    required this.repository,
    required this.members,
    required this.privateAliases,
    required this.titleController,
    required this.notesController,
    required this.queryController,
    required this.onDraftChange,
    this.initialRecipientId,
    this.initialDueDate,
    this.initialDueAt,
  });

  final Workspace workspace;
  final WorkspaceRepository repository;
  final List<WorkspaceMember> members;
  final Map<String, List<String>> privateAliases;
  final TextEditingController titleController, notesController, queryController;
  final String? initialRecipientId, initialDueDate;
  final DateTime? initialDueAt;
  final void Function(String? recipientId, String? dueDate, DateTime? dueAt)
  onDraftChange;

  @override
  State<_AssignTaskPage> createState() => _AssignTaskPageState();
}

const _anyoneRecipient = '__anyone__';

class _AssignTaskPageState extends State<_AssignTaskPage> {
  late String? _recipientId = widget.initialRecipientId ?? _anyoneRecipient;
  late String? _dueDate = widget.initialDueDate;
  late DateTime? _dueAt = widget.initialDueAt;
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final query = widget.queryController.text;
    final candidates = resolveRecipients(
      query,
      widget.members,
      privateAliases: widget.privateAliases,
    );
    final isAnyone = _recipientId == _anyoneRecipient;
    return PaperPage(
      'Assign task',
      widget.workspace.name,
      children: [
        PaperButton('Back', onPressed: () => Navigator.pop(context, false)),
        if (_error != null)
          Text(
            _error!,
            style: HoneyPot.type(
              15,
              700,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        Semantics(
          selected: isAnyone,
          child: PaperButton(
            'Anyone (All)',
            key: const ValueKey('assign_anyone_chip'),
            highlighted: isAnyone,
            subtle: !isAnyone,
            icon: const Icon(Icons.groups_outlined, size: 18),
            onPressed: () {
              setState(() {
                _recipientId = _anyoneRecipient;
                _error = null;
              });
              widget.onDraftChange(_recipientId, _dueDate, _dueAt);
            },
          ),
        ),
        Text(
          isAnyone
              ? "Anyone in ${widget.workspace.name} can tap \"I'll take it\" to claim this task."
              : 'Assign to one specific member below.',
          style: HoneyPot.type(13, 600, color: HoneyPot.mutedInk(context)),
        ),
        TextField(
          controller: widget.queryController,
          enabled: !_busy,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Filter member, @handle or alias',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        if (query.trim().isNotEmpty && candidates.length > 1)
          Text(
            'Multiple members match — select the exact person:',
            style: HoneyPot.type(13, 700, color: HoneyPot.mutedInk(context)),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in candidates)
              Semantics(
                selected: _recipientId == m.userId,
                child: PaperButton(
                  '${m.displayName} (@${m.handle})',
                  highlighted: _recipientId == m.userId,
                  horizontalPadding: 12,
                  onPressed: () {
                    setState(() {
                      _recipientId = m.userId;
                      _error = null;
                    });
                    widget.onDraftChange(_recipientId, _dueDate, _dueAt);
                  },
                ),
              ),
          ],
        ),
        PaperField(
          'Task title',
          widget.titleController,
          enabled: !_busy,
          autoDirection: true,
        ),
        PaperField(
          'Notes (optional)',
          widget.notesController,
          enabled: !_busy,
          lines: 2,
          autoDirection: true,
        ),
        TaskDeadline(
          day: _dueAt == null ? _dueDate : calendarDay(_dueAt!.toLocal()),
          time: _dueAt == null
              ? null
              : TimeOfDay.fromDateTime(_dueAt!.toLocal()),
          reschedule: false,
          onChange: (day, time) {
            setState(() {
              if (day == null) {
                _dueDate = null;
                _dueAt = null;
              } else if (time == null) {
                _dueDate = day;
                _dueAt = null;
              } else {
                final d = DateTime.parse(day);
                _dueDate = null;
                _dueAt = DateTime(
                  d.year,
                  d.month,
                  d.day,
                  time.hour,
                  time.minute,
                );
              }
            });
            widget.onDraftChange(_recipientId, _dueDate, _dueAt);
          },
        ),
        Text(
          isAnyone
              ? 'Visible to all current members of this group until someone claims it.'
              : 'Visible to sender and recipient until accepted, then to current members of this group only.',
        ),
        if (_busy)
          const LinearProgressIndicator()
        else
          PaperButton(
            isAnyone
                ? 'Post to ${widget.workspace.name}'
                : 'Send to ${widget.workspace.name}',
            highlighted: true,
            onPressed: () async {
              final title = widget.titleController.text.trim();
              final recipient = _recipientId;
              if (title.isEmpty) {
                setState(() => _error = 'Give the task a title.');
                return;
              }
              final targetId =
                  recipient == null || recipient == _anyoneRecipient
                  ? null
                  : recipient;
              if (targetId != null &&
                  !widget.members.any((m) => m.userId == targetId)) {
                setState(() => _error = 'Choose a current member first.');
                return;
              }
              setState(() {
                _busy = true;
                _error = null;
              });
              try {
                await widget.repository.sendTask(
                  workspaceId: widget.workspace.id,
                  assigneeId: targetId,
                  title: title,
                  notes: widget.notesController.text,
                  dueDate: _dueAt == null ? _dueDate : null,
                  dueAt: _dueAt,
                );
                if (context.mounted) Navigator.pop(context, true);
              } catch (error) {
                if (mounted) {
                  final issue = classifyWorkspaceError(
                    error,
                    fallback:
                        'Request not confirmed. Your draft is still here.',
                  );
                  setState(() {
                    _busy = false;
                    _error =
                        targetId == null &&
                            issue.kind == WorkspaceErrorKind.permissionDenied
                        ? 'Open-pool posting needs the pending database policy update. Pick a specific member for now.'
                        : 'Request not confirmed. Your draft is still here.';
                  });
                }
              }
            },
          ),
      ],
    );
  }
}

class _CreateGroupDialog extends StatefulWidget {
  const _CreateGroupDialog({
    required this.initialKind,
    required this.repository,
    required this.displayName,
    required this.handle,
  });

  final WorkspaceKind initialKind;
  final WorkspaceRepository repository;
  final String displayName;
  final String handle;

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  final _nameCtrl = TextEditingController();
  late WorkspaceKind _kind = widget.initialKind;
  String? _dialogError;
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? HoneyPot.vanilla : HoneyPot.teal;
    final screenW = MediaQuery.sizeOf(context).width;
    final dialogW = (screenW - 40).clamp(280.0, 440.0);

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      actionsAlignment: MainAxisAlignment.center,
      title: const Text('Create a group'),
      content: SizedBox(
        width: dialogW,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in WorkspaceKind.values)
                  _KindChoiceChip(
                    label: option.label,
                    selected: _kind == option,
                    color: _kindCardColor(option, dark),
                    ink: ink,
                    enabled: !_submitting,
                    onTap: () => setState(() => _kind = option),
                  ),
              ],
            ),
            PaperField('Group name', _nameCtrl, enabled: !_submitting),
            if (_dialogError != null)
              Text(
                _dialogError!,
                style: HoneyPot.type(
                  14,
                  700,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
          ],
        ),
      ),
      actions: [
        PaperButton(
          'Cancel',
          onPressed: _submitting ? () {} : () => Navigator.pop(context),
        ),
        PaperButton(
          'Create',
          highlighted: true,
          onPressed: _submitting
              ? () {}
              : () async {
                  final title = _nameCtrl.text.trim();
                  if (title.isEmpty) {
                    setState(() => _dialogError = 'Enter a group name.');
                    return;
                  }
                  setState(() {
                    _submitting = true;
                    _dialogError = null;
                  });
                  try {
                    final ws = await widget.repository.createWorkspace(
                      name: title,
                      kind: _kind,
                      displayName: widget.displayName,
                      handle: widget.handle,
                    );
                    if (context.mounted) Navigator.pop(context, ws);
                  } catch (_) {
                    if (mounted) {
                      setState(() {
                        _submitting = false;
                        _dialogError = 'Could not create the group. Try again.';
                      });
                    }
                  }
                },
        ),
      ],
    );
  }
}

Color _kindCardColor(WorkspaceKind kind, bool dark) => dark
    ? (kind == WorkspaceKind.family
          ? const Color(0xFF194B4F)
          : const Color(0xFF28424A))
    : (kind == WorkspaceKind.family
          ? const Color(0xFFFFE585)
          : const Color(0xFFF3CF86));

class _KindChoiceChip extends StatelessWidget {
  const _KindChoiceChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.ink,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected, enabled;
  final Color color, ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? ink : ink.withValues(alpha: 0.45),
          width: selected ? 2.2 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  Icon(Icons.check, size: 16, color: ink),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: HoneyPot.type(14, selected ? 850 : 700, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _JoinGroupDialog extends StatefulWidget {
  const _JoinGroupDialog({
    required this.repository,
    required this.displayName,
    required this.handle,
  });

  final WorkspaceRepository repository;
  final String displayName;
  final String handle;

  @override
  State<_JoinGroupDialog> createState() => _JoinGroupDialogState();
}

class _JoinGroupDialogState extends State<_JoinGroupDialog> {
  final _codeCtrl = TextEditingController();
  InvitePreview? _preview;
  String? _dialogError;
  bool _submitting = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Join with invite code'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        PaperField('Invite code', _codeCtrl, enabled: !_submitting),
        if (_preview != null)
          Text(
            '${_preview!.workspaceName} (${_preview!.kind.label}) · ${_preview!.status}',
            style: HoneyPot.type(16, 750),
          ),
        if (_dialogError != null)
          Text(
            _dialogError!,
            style: HoneyPot.type(
              14,
              700,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
      ],
    ),
    actions: [
      PaperButton(
        'Cancel',
        onPressed: _submitting ? () {} : () => Navigator.pop(context),
      ),
      if (_preview == null || !_preview!.isValid)
        PaperButton(
          'Preview invite',
          highlighted: true,
          onPressed: _submitting
              ? () {}
              : () async {
                  final code = _codeCtrl.text.trim();
                  if (code.isEmpty) {
                    setState(() => _dialogError = 'Enter an invite code.');
                    return;
                  }
                  setState(() {
                    _submitting = true;
                    _dialogError = null;
                  });
                  try {
                    final found = await widget.repository.previewInvite(code);
                    if (mounted) {
                      setState(() {
                        _submitting = false;
                        _preview = found;
                      });
                    }
                  } catch (_) {
                    if (mounted) {
                      setState(() {
                        _submitting = false;
                        _dialogError =
                            'Invite code not found or no longer valid.';
                      });
                    }
                  }
                },
        )
      else ...[
        PaperButton(
          'Decline',
          link: true,
          onPressed: _submitting
              ? () {}
              : () async {
                  setState(() {
                    _submitting = true;
                    _dialogError = null;
                  });
                  try {
                    await widget.repository.respondInvite(
                      code: _codeCtrl.text.trim(),
                      accept: false,
                      displayName: widget.displayName,
                      handle: widget.handle,
                    );
                    if (context.mounted) Navigator.pop(context);
                  } catch (_) {
                    if (mounted) {
                      setState(() {
                        _submitting = false;
                        _dialogError = 'Could not decline invite.';
                      });
                    }
                  }
                },
        ),
        PaperButton(
          'Join ${_preview!.workspaceName}',
          highlighted: true,
          onPressed: _submitting
              ? () {}
              : () async {
                  final ok = await confirmWorkspaceAction(
                    context,
                    title: 'Join ${_preview!.workspaceName}?',
                    body:
                        'You will join as ${_preview!.kind.label} member ${widget.displayName} (@${widget.handle}). Your personal tasks stay private.',
                    confirmLabel: 'Join group',
                  );
                  if (!ok || !mounted) return;
                  setState(() {
                    _submitting = true;
                    _dialogError = null;
                  });
                  try {
                    final wsId = await widget.repository.respondInvite(
                      code: _codeCtrl.text.trim(),
                      accept: true,
                      displayName: widget.displayName,
                      handle: widget.handle,
                    );
                    if (context.mounted) Navigator.pop(context, wsId);
                  } catch (_) {
                    if (mounted) {
                      setState(() {
                        _submitting = false;
                        _dialogError = 'Could not join. Check the code.';
                      });
                    }
                  }
                },
        ),
      ],
    ],
  );
}
