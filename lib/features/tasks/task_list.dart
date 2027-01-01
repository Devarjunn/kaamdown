import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/planner_art.dart';
import '../mascot/mascot_widget.dart';
import '../today/models/today_task.dart';
import 'activity_heatmap.dart';
import 'completion_activity.dart';
import 'personal_tasks.dart';
import 'scheduler_views.dart';
import 'task_deadline.dart';
import 'task_filter.dart';
import 'task_row.dart';

/// Complete personal task organiser & scheduler (V3):
/// - Starts on today in List view with a swipeable 7-day strip, List / Hours / Month,
///   a calm Later tray for undated open tasks, and a GitHub-style Activity completion grid.
/// - Preserves Open, Today, Upcoming, Done, Overdue, No date set, Pick date, and
///   Due or undated through the compact Filter sheet (`tasks_filter_button`).
/// - Wide screens (>= 760 dp) show a persistent Later pane beside the scheduler.
class TaskList extends StatefulWidget {
  const TaskList({
    required this.tasks,
    required this.day,
    required this.initialFilter,
    required this.onAdd,
    required this.onEdit,
    required this.onToggle,
    required this.onView,
    this.onAddAtHour,
    this.onSearch,
    this.feedback,
    this.onRefresh,
    this.focusId,
    this.startFiltered = false,
    super.key,
  });

  final List<PersonalTask> tasks;
  final String day;
  final TaskFilter initialFilter;
  final String? focusId;
  final bool startFiltered;
  final ValueChanged<String?> onAdd;
  final void Function(String day, TimeOfDay time)? onAddAtHour;
  final VoidCallback? onSearch;
  final void Function(PersonalTask, bool) onEdit;
  final ValueChanged<PersonalTask> onToggle, onView;
  final Widget? feedback;
  final VoidCallback? onRefresh;

  @override
  State<TaskList> createState() => _TaskListState();
}

class _TaskGroup {
  const _TaskGroup(this.label, this.tasks, {this.urgent = false});
  final String label;
  final List<PersonalTask> tasks;
  final bool urgent;
}

class _TaskListState extends State<TaskList> {
  final _activityKey = GlobalKey();
  late String _selectedDay = widget.day;
  late TaskFilter _filter = widget.initialFilter;
  late String _picked = widget.day;
  late bool _showFiltered =
      widget.startFiltered || widget.initialFilter != TaskFilter.open;
  SchedulerViewMode _mode = SchedulerViewMode.list;
  bool _completedExpanded = false;
  bool _monthActivityExpanded = false;
  ActivityRangeMode _activityMode = ActivityRangeMode.calendarMonth;

  // Lightweight local view stack so Back restores the previous scheduler mode/filter.
  final _viewHistory =
      <({bool filtered, TaskFilter filter, SchedulerViewMode mode})>[];

  // Memoized single-pass Activity aggregation.
  CompletionActivityData? _cachedActivity;
  List<PersonalTask>? _cachedTasksRef;
  int _cachedTasksLen = -1;
  String? _cachedToday;
  String? _cachedSelected;
  ActivityRangeMode? _cachedMode;
  int? _cachedFirstDow;

  void _pushHistory() {
    _viewHistory.add((filtered: _showFiltered, filter: _filter, mode: _mode));
  }

  void _popHistory() {
    if (_viewHistory.isEmpty) return;
    final prev = _viewHistory.removeLast();
    setState(() {
      _showFiltered = prev.filtered;
      _filter = prev.filter;
      _mode = prev.mode;
    });
  }

  void _selectFilter(TaskFilter filter) {
    if (filter == TaskFilter.open) {
      if (!_showFiltered) return;
      _pushHistory();
      setState(() {
        _filter = TaskFilter.open;
        _showFiltered = false;
      });
      return;
    }
    if (_showFiltered && filter == _filter) return;
    _pushHistory();
    setState(() {
      _filter = filter;
      _showFiltered = true;
    });
  }

  void _setMode(SchedulerViewMode next) {
    if (next == _mode && !_showFiltered) return;
    _pushHistory();
    setState(() {
      _mode = next;
      _showFiltered = false;
      if (next == SchedulerViewMode.month) {
        _monthActivityExpanded = false;
      }
    });
  }

  void _shiftPeriod(int delta) {
    final current = DateTime.parse(_selectedDay);
    final next = _mode == SchedulerViewMode.month
        ? shiftMonthKeepingDay(current, delta)
        : DateTime(current.year, current.month, current.day + delta * 7);
    setState(() => _selectedDay = calendarDay(next));
  }

  Future<void> _pickSchedulerDate() async {
    final chosen = await pickDay(context, _selectedDay);
    if (!mounted || chosen == null) return;
    setState(() => _selectedDay = chosen);
  }

  Future<void> _changeFilterDate() async {
    final picked = await pickDay(context, _picked);
    if (!mounted || picked == null) return;
    setState(() => _picked = picked);
  }

  Future<void> _openFilterSheet() async {
    final chosen = await showModalBottomSheet<TaskFilter>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          children: [
            Text('Filter tasks', style: HoneyPot.type(18, 750)),
            const SizedBox(height: 8),
            for (final option in TaskFilter.values) ...[
              Builder(
                builder: (_) {
                  final count = widget.tasks
                      .where((t) => option.matches(t, widget.day, _picked))
                      .length;
                  final active = _showFiltered
                      ? option == _filter
                      : option == TaskFilter.open;
                  return ListTile(
                    key: ValueKey('filter_option_${option.name}'),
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
          ],
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    _selectFilter(chosen);
    if (chosen == TaskFilter.pick) {
      await _changeFilterDate();
    }
  }

  Future<void> _openLaterSheet(List<PersonalTask> undatedOpen) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.heightOf(sheetCtx) * 0.72,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: LaterPaneContent(
              isSheet: true,
              tasks: undatedOpen,
              onAddForLater: () {
                Navigator.pop(sheetCtx);
                widget.onAdd(null);
              },
              onSchedule: (task) {
                Navigator.pop(sheetCtx);
                widget.onEdit(task, true);
              },
              onView: (task) {
                Navigator.pop(sheetCtx);
                widget.onView(task);
              },
              onToggle: (task) {
                Navigator.pop(sheetCtx);
                widget.onToggle(task);
              },
            ),
          ),
        ),
      ),
    );
  }

  CompletionActivityData _activityFor(int firstDow) {
    if (_cachedActivity != null &&
        identical(_cachedTasksRef, widget.tasks) &&
        _cachedTasksLen == widget.tasks.length &&
        _cachedToday == widget.day &&
        _cachedSelected == _selectedDay &&
        _cachedMode == _activityMode &&
        _cachedFirstDow == firstDow) {
      return _cachedActivity!;
    }
    final data = CompletionActivityData.compute(
      tasks: widget.tasks,
      todayKey: widget.day,
      selectedDayKey: _selectedDay,
      mode: _activityMode,
      firstDayOfWeekIndex: firstDow,
    );
    _cachedActivity = data;
    _cachedTasksRef = widget.tasks;
    _cachedTasksLen = widget.tasks.length;
    _cachedToday = widget.day;
    _cachedSelected = _selectedDay;
    _cachedMode = _activityMode;
    _cachedFirstDow = firstDow;
    return data;
  }

  List<_TaskGroup> _groupFilteredTasks(List<PersonalTask> rows) {
    if (_filter == TaskFilter.done ||
        _filter == TaskFilter.today ||
        _filter == TaskFilter.pick ||
        _filter == TaskFilter.overdue ||
        _filter == TaskFilter.undated) {
      return [
        if (rows.isNotEmpty)
          _TaskGroup(
            _filter == TaskFilter.pick ? dayLabel(_picked) : _filter.label,
            rows,
            urgent: _filter == TaskFilter.overdue,
          ),
      ];
    }
    final nextDay = tomorrow(widget.day);
    final overdue = <PersonalTask>[];
    final today = <PersonalTask>[];
    final tmrw = <PersonalTask>[];
    final later = <PersonalTask>[];
    final undated = <PersonalTask>[];

    for (final task in rows) {
      final d = task.day;
      if (d == null) {
        undated.add(task);
      } else if (d.compareTo(widget.day) < 0) {
        overdue.add(task);
      } else if (d == widget.day) {
        today.add(task);
      } else if (d == nextDay) {
        tmrw.add(task);
      } else {
        later.add(task);
      }
    }

    return [
      if (overdue.isNotEmpty) _TaskGroup('OVERDUE', overdue, urgent: true),
      if (today.isNotEmpty) _TaskGroup('TODAY', today),
      if (tmrw.isNotEmpty) _TaskGroup('TOMORROW', tmrw),
      if (later.isNotEmpty) _TaskGroup('LATER', later),
      if (undated.isNotEmpty) _TaskGroup('NO DATE', undated),
    ];
  }

  void _scrollToActivity() {
    final ctx = _activityKey.currentContext;
    if (ctx != null) {
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  Widget _buildDayAgendaList(
    BuildContext context, {
    required List<PersonalTask> openTimed,
    required List<PersonalTask> openAnytime,
    required List<PersonalTask> doneOnDay,
    required String dayHeading,
    required int overdueCount,
  }) {
    final allOpen = [...openTimed, ...openAnytime];
    final showJump = allOpen.length >= 6 && _mode == SchedulerViewMode.list;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        // Day heading + Add + Filter + optional overdue / jump shortcuts.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Semantics(
              header: true,
              child: Text(
                dayHeading,
                style: HoneyPot.type(17, 800, color: HoneyPot.ink(context)),
              ),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 4,
              children: [
                if (showJump)
                  PaperButton(
                    'Activity ↓',
                    link: true,
                    fontSize: 12,
                    onPressed: _scrollToActivity,
                  ),
                PaperButton(
                  'Filter',
                  key: const ValueKey('tasks_filter_button'),
                  subtle: true,
                  horizontalPadding: 10,
                  fontSize: 13,
                  trailing: true,
                  icon: const Icon(Icons.keyboard_arrow_down, size: 17),
                  onPressed: _openFilterSheet,
                ),
                if (widget.onRefresh case final refresh?)
                  IconButton(
                    tooltip: 'Refresh tasks',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh, size: 20),
                  ),
                PaperButton(
                  'Add',
                  key: const ValueKey('scheduler_add_day_button'),
                  highlighted: true,
                  horizontalPadding: 12,
                  fontSize: 13,
                  icon: const PlannerIcon('Plus', size: 16),
                  onPressed: () => widget.onAdd(_selectedDay),
                ),
              ],
            ),
          ],
        ),

        if (overdueCount > 0 && _selectedDay == widget.day)
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              label: '$overdueCount overdue tasks. Open Overdue filter.',
              child: InkWell(
                key: const ValueKey('scheduler_overdue_shortcut'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => _selectFilter(TaskFilter.overdue),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: HoneyPot.brick.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      const Icon(
                        Icons.schedule_outlined,
                        size: 15,
                        color: HoneyPot.brick,
                      ),
                      Text(
                        'Overdue · $overdueCount',
                        style: HoneyPot.type(12, 750, color: HoneyPot.brick),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: HoneyPot.brick,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        if (allOpen.isEmpty && doneOnDay.isEmpty)
          Container(
            decoration: HoneyPot.groupedCard(context, radius: 14),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Nothing planned for $dayHeading.',
                    style: HoneyPot.type(
                      14,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                ),
                PaperButton(
                  '+ Add',
                  subtle: true,
                  horizontalPadding: 10,
                  fontSize: 13,
                  onPressed: () => widget.onAdd(_selectedDay),
                ),
              ],
            ),
          )
        else if (allOpen.isNotEmpty)
          Container(
            decoration: HoneyPot.groupedCard(context, radius: 14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < allOpen.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: HoneyPot.dividerColor(context)),
                  () {
                    final task = allOpen[i];
                    return TaskRow(
                      key: ValueKey(task.id),
                      task: task,
                      today: widget.day,
                      grouped: true,
                      enableSwipe: true,
                      expanded: false,
                      showDate: false,
                      onExpand: () => widget.onView(task),
                      onEdit: () => widget.onEdit(task, false),
                      onReschedule: () => widget.onEdit(task, true),
                      onToggle: () => widget.onToggle(task),
                      onView: () => widget.onView(task),
                    );
                  }(),
                ],
              ],
            ),
          ),

        if (doneOnDay.isNotEmpty) ...[
          Semantics(
            button: true,
            expanded: _completedExpanded,
            child: InkWell(
              key: const ValueKey('scheduler_completed_toggle'),
              borderRadius: BorderRadius.circular(10),
              onTap: () =>
                  setState(() => _completedExpanded = !_completedExpanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        'Completed · ${doneOnDay.length}',
                        style: HoneyPot.type(
                          13,
                          750,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    ),
                    Icon(
                      _completedExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_completedExpanded)
            Container(
              decoration: HoneyPot.groupedCard(context, radius: 14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < doneOnDay.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, color: HoneyPot.dividerColor(context)),
                    () {
                      final task = doneOnDay[i];
                      return TaskRow(
                        key: ValueKey('done_${task.id}'),
                        task: task,
                        today: widget.day,
                        grouped: true,
                        enableSwipe: false,
                        expanded: false,
                        showDate: false,
                        onExpand: () => widget.onView(task),
                        onEdit: () => widget.onEdit(task, false),
                        onReschedule: () => widget.onEdit(task, true),
                        onToggle: () => widget.onToggle(task),
                        onView: () => widget.onView(task),
                      );
                    }(),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildFilteredBody(BuildContext context) {
    final rows = _filter.select(widget.tasks, widget.day, _picked);
    final groups = _groupFilteredTasks(rows);
    final showDate = _filter != TaskFilter.today && _filter != TaskFilter.pick;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PaperButton(
                  '← Schedule',
                  key: const ValueKey('tasks_back_to_schedule'),
                  subtle: true,
                  horizontalPadding: 10,
                  fontSize: 13,
                  onPressed: () => _selectFilter(TaskFilter.open),
                ),
                PaperButton(
                  'Filter · ${_filter.label}',
                  key: const ValueKey('tasks_filter_button'),
                  highlighted: true,
                  horizontalPadding: 12,
                  fontSize: 13,
                  trailing: true,
                  icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                  onPressed: _openFilterSheet,
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                if (widget.onRefresh case final refresh?)
                  IconButton(
                    tooltip: 'Refresh tasks',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                PaperButton(
                  'Add',
                  highlighted: true,
                  horizontalPadding: 14,
                  icon: const PlannerIcon('Plus', size: 17),
                  onPressed: () =>
                      widget.onAdd(_filter.initialDay(widget.day, _picked)),
                ),
              ],
            ),
          ],
        ),
        if (_filter == TaskFilter.pick)
          Align(
            alignment: Alignment.centerLeft,
            child: PaperButton(
              'Date · ${dayLabel(_picked)}',
              subtle: true,
              icon: const Icon(Icons.calendar_today_outlined, size: 17),
              onPressed: _changeFilterDate,
            ),
          ),
        if (widget.feedback != null) widget.feedback!,
        if (rows.isEmpty)
          Container(
            decoration: HoneyPot.groupedCard(context),
            padding: const EdgeInsets.all(20),
            child: _filter == TaskFilter.upcoming
                ? Column(
                    spacing: 10,
                    children: [
                      const MascotWidget(
                        state: MascotState.upcomingEmpty,
                        size: 88,
                        interactive: false,
                      ),
                      Text(
                        _filter.empty,
                        textAlign: TextAlign.center,
                        style: HoneyPot.type(
                          15,
                          500,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    ],
                  )
                : Text(
                    _filter.empty,
                    style: HoneyPot.type(
                      15,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
          ),
        for (final group in groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    group.label,
                    style: HoneyPot.type(
                      13,
                      750,
                      color: group.urgent
                          ? Theme.of(context).colorScheme.error
                          : HoneyPot.mutedInk(context),
                      spacing: 0.6,
                    ),
                  ),
                ),
                Text(
                  '${group.tasks.length}',
                  style: HoneyPot.type(
                    13,
                    700,
                    color: group.urgent
                        ? Theme.of(context).colorScheme.error
                        : HoneyPot.mutedInk(context),
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: HoneyPot.groupedCard(context),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < group.tasks.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: HoneyPot.dividerColor(context)),
                  () {
                    final task = group.tasks[i];
                    return TaskRow(
                      key: ValueKey(task.id),
                      task: task,
                      today: widget.day,
                      grouped: true,
                      enableSwipe: true,
                      expanded: false,
                      showDate: showDate,
                      onExpand: () => widget.onView(task),
                      onEdit: () => widget.onEdit(task, false),
                      onReschedule: () => widget.onEdit(task, true),
                      onToggle: () => widget.onToggle(task),
                      onView: () => widget.onView(task),
                    );
                  }(),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    final selectedDate = DateTime.parse(_selectedDay);
    const shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final dayHeading =
        '${shortDays[selectedDate.weekday - 1]}, ${formatDateSpan(selectedDate, selectedDate).split(',').first}';
    final firstDow = l10n.firstDayOfWeekIndex;

    final scheduledDays = <String>{};
    final undatedOpen = <PersonalTask>[];
    final openTimed = <PersonalTask>[];
    final openAnytime = <PersonalTask>[];
    final doneOnDay = <PersonalTask>[];
    var overdueCount = 0;

    for (final t in widget.tasks) {
      if (t.done) {
        if (t.day == _selectedDay) doneOnDay.add(t);
        continue;
      }
      final d = t.day;
      if (d == null) {
        undatedOpen.add(t);
      } else {
        scheduledDays.add(d);
        if (d.compareTo(widget.day) < 0) overdueCount++;
        if (d == _selectedDay) {
          if (t.time != null) {
            openTimed.add(t);
          } else {
            openAnytime.add(t);
          }
        }
      }
    }
    openTimed.sort(TodayTask.byTime);
    openAnytime.sort((a, b) => a.title.compareTo(b.title));
    doneOnDay.sort(TodayTask.byTime);

    final activity = _activityFor(firstDow);
    final wide = MediaQuery.sizeOf(context).width >= 760;

    final mainContent = _showFiltered
        ? _buildFilteredBody(context)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              SchedulerHeader(
                selectedDay: _selectedDay,
                today: widget.day,
                mode: _mode,
                scheduledDays: scheduledDays,
                onSelectDay: (d) => setState(() => _selectedDay = d),
                onShift: _shiftPeriod,
                onJumpToday: () => setState(() => _selectedDay = widget.day),
                onPickDate: _pickSchedulerDate,
                onModeChanged: _setMode,
                onSearch: widget.onSearch,
              ),
              if (widget.feedback != null) widget.feedback!,
              if (_mode == SchedulerViewMode.month)
                MonthCalendarGrid(
                  selectedDay: _selectedDay,
                  today: widget.day,
                  scheduledDays: scheduledDays,
                  onSelectDay: (d) => setState(() => _selectedDay = d),
                ),
              if (_mode == SchedulerViewMode.hours) ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(dayHeading, style: HoneyPot.type(17, 800)),
                    ),
                    PaperButton(
                      'Filter',
                      key: const ValueKey('tasks_filter_button'),
                      subtle: true,
                      horizontalPadding: 10,
                      fontSize: 13,
                      trailing: true,
                      icon: const Icon(Icons.keyboard_arrow_down, size: 17),
                      onPressed: _openFilterSheet,
                    ),
                  ],
                ),
                HoursTimelineView(
                  selectedDay: _selectedDay,
                  today: widget.day,
                  dayTasks: [...openTimed, ...openAnytime, ...doneOnDay],
                  onAddAtHour: (day, time) {
                    if (widget.onAddAtHour != null) {
                      widget.onAddAtHour!(day, time);
                    } else {
                      widget.onAdd(day);
                    }
                  },
                  onViewTask: widget.onView,
                  onToggleTask: widget.onToggle,
                ),
              ] else
                _buildDayAgendaList(
                  context,
                  openTimed: openTimed,
                  openAnytime: openAnytime,
                  doneOnDay: doneOnDay,
                  dayHeading: dayHeading,
                  overdueCount: overdueCount,
                ),
              if (!wide)
                LaterTrayRow(
                  count: undatedOpen.length,
                  onTap: () => unawaited(_openLaterSheet(undatedOpen)),
                ),
              KeyedSubtree(
                key: _activityKey,
                child: ActivityHeatmap(
                  data: activity,
                  mode: _activityMode,
                  collapsed:
                      _mode == SchedulerViewMode.month &&
                      !_monthActivityExpanded,
                  onToggleExpand: _mode == SchedulerViewMode.month
                      ? () => setState(
                          () =>
                              _monthActivityExpanded = !_monthActivityExpanded,
                        )
                      : null,
                  onModeChanged: (m) => setState(() => _activityMode = m),
                  onJumpToSchedule: (dayKey) {
                    setState(() {
                      _selectedDay = dayKey;
                      _showFiltered = false;
                    });
                  },
                ),
              ),
            ],
          );

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        HoneyPot.gutter,
        14,
        HoneyPot.gutter,
        28,
      ),
      sliver: SliverToBoxAdapter(
        child: PopScope<void>(
          canPop: _viewHistory.isEmpty || !TickerMode.valuesOf(context).enabled,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _viewHistory.isNotEmpty) _popHistory();
          },
          child: wide && !_showFiltered
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 18,
                  children: [
                    Expanded(flex: 3, child: mainContent),
                    Expanded(
                      flex: 2,
                      child: Container(
                        constraints: const BoxConstraints(maxHeight: 540),
                        decoration: HoneyPot.groupedCard(context, radius: 16),
                        padding: const EdgeInsets.all(14),
                        child: LaterPaneContent(
                          tasks: undatedOpen,
                          onAddForLater: () => widget.onAdd(null),
                          onSchedule: (task) => widget.onEdit(task, true),
                          onView: widget.onView,
                          onToggle: widget.onToggle,
                        ),
                      ),
                    ),
                  ],
                )
              : mainContent,
        ),
      ),
    );
  }
}
