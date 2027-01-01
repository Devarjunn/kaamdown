import 'package:material_ui/material_ui.dart';

import '../../features/ask/ask_client.dart';
import '../../features/ask/ask_page.dart';
import '../../features/insights/insights_dashboard.dart';
import '../../features/settings/profile_page.dart';
import '../../features/tasks/personal_schedule.dart';
import '../../features/tasks/personal_tasks.dart';
import '../../features/tasks/task_filter.dart';
import '../../features/tasks/task_page.dart';
import '../../features/tasks/task_search_page.dart';
import '../../features/today/models/today_task.dart';
import '../../features/today/screens/today_screen.dart';
import '../../features/workspaces/workspace_scope.dart';
import '../feature_flags.dart';
import '../theme/honey_pot.dart';
import 'planner_tabs.dart';
import 'tab_preview.dart';

/// Owns navigation across Today, Tasks, Ask and Shared. The app supplies no sample data.
class PlannerShell extends StatefulWidget {
  const PlannerShell({
    this.tasks = const [],
    this.schedule,
    this.askClient,
    this.personalTasks,
    this.onTasksSaved,
    this.onTaskUpdated,
    this.onTaskDeleted,
    this.name,
    this.zone,
    this.fixedTime,
    this.taskListBuilder,
    this.sharedBuilder,
    this.insights,
    this.feedbackBuilder,
    this.onViewAll,
    this.onOpenFilter,
    this.onToggle,
    this.onAdd,
    this.onType,
    this.onVoice,
    this.onOpen,
    this.sharedBadgeCount = 0,
    super.key,
  });
  final List<TodayTask> tasks;
  final PersonalSchedule? schedule;
  final AskClient? askClient;
  final PersonalTasks? personalTasks;
  final ValueChanged<List<PersonalTask>>? onTasksSaved;
  final ValueChanged<PersonalTask>? onTaskUpdated;
  final ValueChanged<PersonalTask>? onTaskDeleted;
  final Widget Function(VoidCallback showTasks)? taskListBuilder;
  final Widget Function(BuildContext context)? sharedBuilder;
  final Widget? insights;
  final Widget? Function(VoidCallback showTasks)? feedbackBuilder;
  final VoidCallback? onAdd, onViewAll, onType, onVoice;
  final ValueChanged<TaskFilter>? onOpenFilter;
  final ValueChanged<TodayTask>? onOpen, onToggle;
  final String? name, zone;
  final DateTime? fixedTime;
  final int sharedBadgeCount;

  @override
  State<PlannerShell> createState() => _PlannerShellState();
}

class _PlannerShellState extends State<PlannerShell> {
  final _history = <({PlannerTab tab, double? profileOffset})>[
    (tab: PlannerTab.today, profileOffset: null),
  ];
  final _taskScroll = ScrollController();
  final _askVoiceTrigger = ValueNotifier<int>(0);
  late List<TodayTask> _day;

  @override
  void initState() {
    super.initState();
    _day = [...widget.tasks]..sort(TodayTask.byTime);
  }

  @override
  void didUpdateWidget(PlannerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tasks != widget.tasks) {
      _day = [...widget.tasks]..sort(TodayTask.byTime);
    }
  }

  void _select(PlannerTab tab) {
    if (_history.last.tab == tab) return;
    setState(() => _history.add((tab: tab, profileOffset: null)));
  }

  void _showTasks() {
    if (_taskScroll.hasClients) _taskScroll.jumpTo(0);
    _select(PlannerTab.tasks);
  }

  void _openTasks() {
    if (!mounted) return;
    widget.onViewAll?.call();
    _showTasks();
  }

  void _openShared() {
    if (!mounted || !enableShared) return;
    _select(PlannerTab.shared);
  }

  void _openFilter(TaskFilter filter, double profileOffset) {
    if (!mounted) return;
    widget.onOpenFilter?.call(filter);
    if (_taskScroll.hasClients) _taskScroll.jumpTo(0);
    setState(
      () => _history.add((tab: PlannerTab.tasks, profileOffset: profileOffset)),
    );
  }

  void _openInsights() {
    if (!mounted) return;
    final schedule = widget.schedule;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => InsightsPage(
          tasks: schedule?.tasks ?? const [],
          today: schedule?.day ?? calendarDay(DateTime.now()),
        ),
      ),
    );
  }

  void _openSearch() {
    if (!mounted) return;
    final schedule = widget.schedule;
    if (schedule == null) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TaskSearchPage(
          schedule: schedule,
          onOpenTask: _openTask,
          onToggleTask: widget.onToggle == null
              ? null
              : (t) => widget.onToggle!(t),
        ),
      ),
    );
  }

  void _openTask(PersonalTask task) {
    if (!mounted) return;
    showTaskDetails(context, task);
  }

  @override
  void dispose() {
    _askVoiceTrigger.dispose();
    _taskScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _history.last.tab;
    final schedule = widget.schedule;
    final plan = schedule?.plan;
    final next = plan != null
        ? plan.upNext
        : (_day.isEmpty || _day.first.done ? null : _day.first);
    final tabs = PlannerTab.visibleTabs;
    final stackIndex = tabs.indexOf(selected);
    final safeIndex = stackIndex < 0 ? 0 : stackIndex;
    final activeTab = tabs[safeIndex];
    final badgeListenable = enableShared
        ? WorkspaceScope.badgeOf(context)
        : null;

    Widget navBar(int badge) => PlannerTabs(
      selected: activeTab,
      sharedBadgeCount: badge,
      onSelect: _select,
    );

    final shell = PopScope<void>(
      canPop: _history.length == 1,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _history.length > 1) {
          final popped = _history.removeLast();
          setState(() {});
          if (popped.profileOffset case final offset?) {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => PersonalScope(
                  schedule: widget.schedule!,
                  openTasks: _openTasks,
                  openFilter: _openFilter,
                  openInsights: _openInsights,
                  openSearch: _openSearch,
                  openShared: _openShared,
                  openTask: _openTask,
                  child: ProfilePage(initialScrollOffset: offset),
                ),
              ),
            );
          }
        }
      },
      child: Scaffold(
        backgroundColor: HoneyPot.teal,
        bottomNavigationBar: badgeListenable == null
            ? navBar(enableShared ? widget.sharedBadgeCount : 0)
            : ValueListenableBuilder<int>(
                valueListenable: badgeListenable,
                builder: (_, badge, _) => navBar(badge),
              ),
        body: SafeArea(
          bottom: false,
          child: ColoredBox(
            color: HoneyPot.surface(context),
            // Keep each scrollable mounted when another tab is painted.
            child: IndexedStack(
              index: safeIndex,
              sizing: StackFit.expand,
              children: [
                TodayScreen(
                  tasks: _day,
                  plan: plan,
                  name: widget.name,
                  zone: widget.zone,
                  fixedTime: widget.fixedTime,
                  onViewAll: () {
                    widget.onViewAll?.call();
                    _showTasks();
                  },
                  onOpenOverdue: widget.onOpenFilter == null
                      ? null
                      : () {
                          widget.onOpenFilter!(TaskFilter.overdue);
                          _showTasks();
                        },
                  onOpenUpcoming: widget.onOpenFilter == null
                      ? null
                      : () {
                          widget.onOpenFilter!(TaskFilter.upcoming);
                          _showTasks();
                        },
                  feedback: widget.feedbackBuilder?.call(_showTasks),
                  onToggle: widget.onToggle,
                  onAdd: widget.onAdd,
                  onType: widget.onType,
                  onVoice: widget.askClient != null
                      ? () {
                          _select(PlannerTab.ask);
                          _askVoiceTrigger.value++;
                        }
                      : widget.onVoice,
                  onOpen: widget.onOpen,
                ),
                AskPage(
                  isActive: activeTab == PlannerTab.ask,
                  client: widget.askClient,
                  tasks: widget.personalTasks,
                  currentTasks: schedule?.tasks ?? const [],
                  onTasksSaved: widget.onTasksSaved,
                  onTaskUpdated: widget.onTaskUpdated,
                  onTaskDeleted: widget.onTaskDeleted,
                  autoStartVoiceTrigger: _askVoiceTrigger,
                  nextTitle: next?.title,
                  nextTime: next?.time?.format(context),
                  onAddTask: widget.onAdd ?? widget.onType,
                  onVoice: widget.onVoice,
                ),
                TickerMode(
                  enabled: activeTab == PlannerTab.tasks,
                  child: TabPreview(
                    tab: PlannerTab.tasks,
                    next: next,
                    tasks: _day,
                    onSearch: schedule == null ? null : _openSearch,
                    personalContent: widget.taskListBuilder?.call(_showTasks),
                    controller: _taskScroll,
                  ),
                ),
                if (enableShared)
                  widget.sharedBuilder != null
                      ? widget.sharedBuilder!(context)
                      : TabPreview(tab: PlannerTab.shared, next: next),
              ],
            ),
          ),
        ),
      ),
    );
    if (schedule == null) return shell;
    return PersonalScope(
      schedule: schedule,
      openTasks: _openTasks,
      openFilter: _openFilter,
      openInsights: _openInsights,
      openSearch: _openSearch,
      openShared: _openShared,
      openTask: _openTask,
      child: shell,
    );
  }
}
