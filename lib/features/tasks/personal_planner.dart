import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart'
    show EventChannel, MethodChannel, MissingPluginException;
import 'package:material_ui/material_ui.dart';

import '../../app/feature_flags.dart';
import '../../app/navigation/planner_shell.dart';
import '../../shared/widgets/app_snackbar.dart';
import '../../shared/widgets/paper_button.dart';
import '../ask/ask_client.dart';
import '../capture/capture_page.dart';
import '../capture/review_note.dart';
import '../insights/insights_dashboard.dart';
import '../mascot/mascot_boot_screen.dart';
import '../settings/device_profile.dart';
import '../workspaces/workspace_scope.dart';
import '../workspaces/workspaces_page.dart';
import 'local_task_store.dart';
import 'personal_schedule.dart';
import 'personal_tasks.dart';
import 'quick_create_sheet.dart';
import 'task_review.dart';
import 'task_change.dart';
import 'task_feedback.dart';
import 'task_filter.dart';
import 'task_list.dart';
import 'task_page.dart';

/// Mounted for a single signed-in owner. A new account starts with a fresh load.
class PersonalPlanner extends StatefulWidget {
  const PersonalPlanner({
    required this.tasks,
    required this.onSignOut,
    this.name,
    this.profile,
    this.askClient,
    this.hosted = false,
    this.reconnect,
    super.key,
  });
  final PersonalTasks tasks;
  final String? name;
  final DeviceProfile? profile;
  final AskClient? askClient;
  final bool hosted;
  final Future<void> Function()? reconnect;
  final VoidCallback onSignOut;

  @override
  State<PersonalPlanner> createState() => _PersonalPlannerState();
}

class _PersonalPlannerState extends State<PersonalPlanner> {
  final _schedule = PersonalSchedule();
  List<PersonalTask>? get _tasks => _schedule.tasks;
  bool _failed = false;
  bool _refreshing = false;
  bool _writing = false;
  bool _editing = false;
  TaskChange? _change;
  ReviewedSave? _captureSave;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _snackController;
  int _snackToken = 0;
  String? _error;
  int _listRevision = 0;
  TaskFilter _destination = TaskFilter.open;
  bool _startFiltered = false;
  String? _focusId;
  static const _clock = MethodChannel('kaamdown/clock');
  static const _network = EventChannel('kaamdown/network');
  static PersonalSchedule? _clockOwner;
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<dynamic>? _networkSub;
  bool _offline = false;
  String get _day => _schedule.day;

  @override
  void initState() {
    super.initState();
    _schedule.addListener(_refreshDay);
    _clockOwner = _schedule;
    _clock.setMethodCallHandler((call) async {
      if (call.method == 'changed') _schedule.refresh();
    });
    _lifecycle = AppLifecycleListener(
      onHide: () => _schedule.visible(false),
      onResume: () {
        _schedule.visible(true);
        unawaited(widget.profile?.sync());
        if (widget.hosted && _tasks != null) {
          unawaited(_refresh());
        }
      },
    );
    if (widget.hosted) {
      try {
        _networkSub = _network.receiveBroadcastStream().listen((event) {
          if (!mounted) return;
          if (event == 'offline') {
            _offline = true;
          } else if (event == 'online') {
            final shouldRefresh =
                _offline ||
                _error != null ||
                _failed ||
                (widget.reconnect != null && _tasks != null);
            _offline = false;
            if (!shouldRefresh) return;
            if (_tasks == null) {
              unawaited(_load());
            } else {
              unawaited(_refresh());
            }
          }
        }, onError: (Object _) {});
      } on MissingPluginException {
        // Tests and non-Android hosts skip connectivity events.
      }
    }
    _load();
  }

  void _refreshDay() => setState(() {});

  @override
  void dispose() {
    _snackToken++;
    closeKaamdownSnackBar(_snackController);
    _snackController = null;
    unawaited(_networkSub?.cancel());
    if (_clockOwner == _schedule) {
      _clock.setMethodCallHandler(null);
      _clockOwner = null;
    }
    _schedule.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  String? get _syncWarning {
    final repo = widget.tasks;
    if (repo is LocalFirstTasks &&
        repo.syncStates.containsValue(TaskSyncState.conflict)) {
      return 'Some changes could not sync. A matching or newer task exists. Review Tasks before saving another copy.';
    }
    return null;
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final profile = widget.profile;
      if (profile != null && !profile.ready) await profile.open();
      if (!mounted) return;
      final tasks = await widget.tasks.load();
      if (mounted) {
        _error = _syncWarning;
        _schedule.replace(tasks);
        profile?.updateTasks(tasks);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    if (_writing || _editing) {
      await widget.reconnect?.call();
      return;
    }
    setState(() => _refreshing = true);
    try {
      if (widget.reconnect != null) {
        await widget.reconnect!();
        if (!mounted) return;
      }
      final tasks = await widget.tasks.load();
      if (!mounted) return;
      setState(() {
        _schedule.replace(tasks);
        _error = _syncWarning;
        // Keep Undo only while the saved versions are still current.
        final versions = {for (final task in tasks) task.id: task.updatedAt};
        final saved = _change?.after;
        if (saved != null && versions[saved.id] != saved.updatedAt) {
          _change = null;
        }
        if (_captureSave?.saved.any((t) => versions[t.id] != t.updatedAt) ==
            true) {
          _captureSave = null;
        }
      });
      widget.profile?.updateTasks(tasks);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not refresh. Showing the last loaded tasks. Retry in Tasks.',
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  bool _usesSnackBar(TaskChange change) =>
      change.before != null; // Completed, reopened, saved edits & deletions.

  void _dismissTaskSnackBar() {
    _snackToken++;
    closeKaamdownSnackBar(_snackController);
    _snackController = null;
  }

  void _showTaskSnackBar(TaskChange change) {
    final saved = change.after;
    final token = ++_snackToken;
    final previous = _snackController;
    _snackController = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _snackToken) return;
      final controller = showKaamdownSnackBar(
        context,
        message: change.message,
        previous: previous,
        actionLabel: saved == null ? null : 'Undo',
        onAction: saved == null
            ? null
            : () {
                _dismissTaskSnackBar();
                _write(() => change.undo(widget.tasks), undo: true);
              },
      );
      if (controller == null) return;
      _snackController = controller;
      controller.closed.then((_) {
        if (!mounted || token != _snackToken) return;
        _snackController = null;
        if (_change == change) {
          setState(() => _change = null);
        }
      });
    });
  }

  void _apply(TaskChange change, {bool undo = false}) {
    final snack = !undo && _usesSnackBar(change);
    setState(() {
      _schedule.replace(change.apply(_tasks!));
      _change = undo ? null : change;
      _captureSave = null;
      _error = null;
    });
    if (snack) {
      _showTaskSnackBar(change);
    } else {
      _dismissTaskSnackBar();
    }
    final saved = change.after;
    if (saved != null &&
        (change.before == null || change.before!.done == saved.done)) {
      if (change.reminderConfig != null) {
        widget.profile?.chooseConfig(saved.id, change.reminderConfig);
      } else {
        widget.profile?.choose(saved.id, change.reminder);
      }
    }
    widget.profile?.updateTasks(_tasks!);
  }

  // Guest planners have a durable store and can review local voice or text
  // in release builds. Development-only suggestions stay inside CapturePage.
  bool get _canCapture =>
      kDebugMode ||
      widget.hosted ||
      (widget.tasks is LocalFirstTasks &&
          (widget.tasks as LocalFirstTasks).ownerKey == guestOwnerKey);

  TaskReview get _review =>
      TaskReview(() => _tasks ?? const [], widget.profile);

  Future<void> _capture(CaptureSource source, {ReviewNote? restore}) async {
    if (_refreshing || _writing || _editing || !_canCapture) {
      return;
    }
    _editing = true;
    try {
      final result = await Navigator.push<ReviewedSave>(
        context,
        MaterialPageRoute(
          builder: (_) => CapturePage(
            checks: _review,
            source: source,
            tasks: widget.tasks,
            restore: restore,
          ),
        ),
      );
      if (!mounted || result == null) return;
      setState(() {
        _schedule.replace([..._tasks!, ...result.saved]);
        _captureSave = result;
        _change = null;
        _error = null;
      });
      final profile = widget.profile;
      if (profile != null) {
        for (final entry in result.reminderConfigs) {
          profile.chooseConfig(entry.task.id, entry.config);
        }
        profile.updateTasks(_tasks!);
      }
    } finally {
      _editing = false;
    }
  }

  Future<void> _undoCapture(ReviewedSave batch) async {
    if (_refreshing || _writing || _editing || _captureSave != batch) return;
    setState(() => _writing = true);
    late final Set<String> removed;
    try {
      removed = await widget.tasks.undoReviewed(batch.saved);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Undo not confirmed. Check your connection and try again.',
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _writing = false);
    }
    if (!mounted) return;
    final complete = batch.saved.every((task) => removed.contains(task.id));
    setState(() {
      _schedule.replace(
        _tasks!.where((task) => !removed.contains(task.id)).toList(),
      );
      _captureSave = null;
      _error = complete
          ? null
          : widget.hosted
          ? 'Only unchanged tasks were undone. Refresh Tasks to see the latest changes.'
          : 'Some tasks changed or were removed. Only unchanged tasks were undone. Sign in again to refresh.';
    });
    widget.profile?.updateTasks(_tasks!);
    if (complete) await _capture(batch.review.source, restore: batch.review);
  }

  Future<void> _edit(
    String? day, {
    PersonalTask? task,
    bool reschedule = false,
  }) async {
    if (_refreshing || _writing || _editing) return;
    _editing = true;
    try {
      final change = await Navigator.push<TaskChange>(
        context,
        MaterialPageRoute(
          builder: (_) => TaskEditor(
            checks: _review,
            tasks: widget.tasks,
            initialDay: day,
            initialReminder: widget.profile?.reminderFor(task?.id),
            initialConfig: widget.profile?.configFor(task?.id),
            task: task,
            reschedule: reschedule,
          ),
        ),
      );
      if (mounted && change != null) _apply(change);
    } finally {
      _editing = false;
    }
  }

  Future<void> _write(
    Future<TaskChange> Function() send, {
    bool undo = false,
  }) async {
    if (_refreshing || _writing || _editing) return;
    setState(() => _writing = true);
    try {
      final change = await send();
      if (mounted) _apply(change, undo: undo);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = widget.hosted
              ? 'Change not confirmed. Refresh Tasks before retrying.'
              : 'Change not confirmed. Check the connection. Sign in again to refresh your list.';
        });
      }
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  void _toggle(PersonalTask task) {
    _write(
      () async =>
          TaskChange(task, await widget.tasks.setDone(task, !task.done)),
    );
  }

  void _showList(TaskFilter filter, [String? id]) {
    setState(() {
      _destination = filter;
      _startFiltered = true;
      _focusId = id;
      _listRevision++;
    });
  }

  Widget? _feedback(VoidCallback showTasks, String? warning) {
    final feedback = _taskFeedback(showTasks);
    if (warning == null) return feedback;
    return Column(
      spacing: 8,
      children: [
        ?feedback,
        Semantics(liveRegion: true, child: Text(warning)),
      ],
    );
  }

  Widget? _taskFeedback(VoidCallback showTasks) {
    if (_refreshing) {
      return const MascotSummarizingBanner(message: 'Refreshing tasks…');
    }
    if (_writing) {
      return const MascotSummarizingBanner(message: 'Saving task…');
    }
    final batch = _captureSave;
    if (_error == null && batch != null) {
      final count = batch.saved.length;
      return TaskFeedback(
        message: count == 1 ? '1 task saved' : '$count tasks saved',
        celebrate: true,
        onUndo: () => _undoCapture(batch),
        onDismiss: () => setState(() => _captureSave = null),
        links: [
          for (final task in batch.saved)
            PaperButton(
              '${task.title} · Tasks · ${TaskFilter.forTask(task, _day).label}',
              link: true,
              onPressed: () {
                _showList(TaskFilter.forTask(task, _day), task.id);
                showTasks();
              },
            ),
        ],
      );
    }
    final change = _change;
    if (_error == null && (change == null || _usesSnackBar(change))) {
      return null;
    }
    final saved = change?.after;
    final filter = saved == null ? null : TaskFilter.forTask(saved, _day);
    final celebrate =
        _error == null &&
        saved != null &&
        (change?.before == null || (saved.done && !(change!.before!.done)));
    return TaskFeedback(
      message: _error ?? change!.message,
      failed: _error != null,
      celebrate: celebrate,
      onDismiss: () => setState(() {
        if (_error == null) _change = null;
        _error = null;
      }),
      onUndo: _error != null || change == null || saved == null
          ? null
          : () => _write(() => change.undo(widget.tasks), undo: true),
      destination: filter?.label,
      onLocate:
          _error != null ||
              filter == null ||
              saved == null ||
              change?.before != null
          ? null
          : () {
              _showList(filter, saved.id);
              showTasks();
            },
    );
  }

  Future<void> _quickAdd(String? day, {TimeOfDay? time}) async {
    if (_refreshing || _writing || _editing) return;
    _editing = true;
    TaskChange? change;
    bool openMultiline = false;
    bool openFull = false;
    try {
      change = await showQuickCreateSheet(
        context,
        checks: _review,
        tasks: widget.tasks,
        initialDay: day,
        initialTime: time,
        onOpenMultiline: () => openMultiline = true,
        onOpenFullEditor: () => openFull = true,
      );
      if (mounted && change != null) _apply(change);
    } finally {
      _editing = false;
    }
    if (!mounted) return;
    if (openMultiline && _canCapture) {
      await _capture(CaptureSource.text);
    } else if (openFull) {
      await _edit(day);
    }
  }

  Future<void> _deleteWithConfirm(PersonalTask task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Delete this task?'),
        content: Text(
          '“${task.title}” will be permanently removed from your list.',
        ),
        actions: [
          PaperButton('Keep task', onPressed: () => Navigator.pop(ctx, false)),
          PaperButton('Delete', onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _write(() async {
      await widget.tasks.delete(task);
      return TaskChange(task, null);
    });
  }

  void _open(PersonalTask task) {
    showTaskDetails(
      context,
      task,
      onEdit: () => _edit(task.day, task: task),
      onReschedule: () => _edit(task.day, task: task, reschedule: true),
      onToggle: () => _toggle(task),
      onDelete: () => _deleteWithConfirm(task),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    if (tasks == null) {
      return MascotBootScreen(
        title: 'Your tasks',
        subtitle: 'Private · Only you',
        message: _failed
            ? (widget.hosted
                  ? 'Could not load your tasks. Check your connection and try again.'
                  : 'Could not load your tasks. Check local Supabase and try again.')
            : 'Loading your tasks…',
        showProgress: !_failed,
        offline: _failed,
        retryLabel: 'Try again',
        onRetry: _failed ? _load : null,
        onSignOut: widget.onSignOut,
      );
    }
    final scoped = ProfileScope.of(context);
    final warning = scoped?.warning;
    final wsRepo = enableShared ? WorkspaceScope.of(context) : null;
    final wsBadge = enableShared ? WorkspaceScope.badgeOf(context) : null;
    return PlannerShell(
      schedule: _schedule,
      askClient: widget.askClient,
      personalTasks: widget.tasks,
      onTasksSaved: (saved) {
        final next = [...?_tasks, ...saved];
        _schedule.replace(next);
        widget.profile?.updateTasks(next);
      },
      onTaskUpdated: (updated) {
        final next = [
          for (final t in _tasks ?? const <PersonalTask>[])
            if (t.id == updated.id) updated else t,
        ];
        _schedule.replace(next);
        widget.profile?.updateTasks(next);
      },
      onTaskDeleted: (deleted) {
        final next = [
          for (final t in _tasks ?? const <PersonalTask>[])
            if (t.id != deleted.id) t,
        ];
        _schedule.replace(next);
        widget.profile?.updateTasks(next);
      },
      name: scoped?.displayName ?? widget.profile?.displayName ?? widget.name,
      insights: InsightsDashboard(tasks: tasks, today: _day),
      tasks: tasks.where((task) => task.day == _day).toList(),
      onViewAll: () => _showList(TaskFilter.open),
      onOpenFilter: _showList,
      feedbackBuilder: (showTasks) => _feedback(showTasks, warning),
      taskListBuilder: (showTasks) => TaskList(
        key: ValueKey(_listRevision),
        tasks: tasks,
        day: _day,
        initialFilter: _destination,
        startFiltered: _startFiltered,
        focusId: _focusId,
        feedback: _feedback(showTasks, warning),
        onRefresh: widget.hosted ? _refresh : null,
        onAdd: _quickAdd,
        onAddAtHour: (day, time) => _quickAdd(day, time: time),
        onEdit: (task, reschedule) =>
            _edit(task.day, task: task, reschedule: reschedule),
        onView: _open,
        onToggle: _toggle,
      ),
      sharedBuilder: wsRepo == null
          ? null
          : (_) => WorkspacesPage(
              repository: wsRepo,
              profile: scoped ?? widget.profile,
              personalSchedule: _schedule,
              embedded: true,
              badgeNotifier: wsBadge is ValueNotifier<int> ? wsBadge : null,
            ),
      onAdd: () => _quickAdd(_day),
      onVoice: _canCapture ? () => _capture(CaptureSource.voice) : null,
      onType: _canCapture ? () => _capture(CaptureSource.text) : null,
      onOpen: (item) {
        final task = item as PersonalTask;
        _open(task);
      },
      onToggle: (item) => _toggle(item as PersonalTask),
    );
  }
}
