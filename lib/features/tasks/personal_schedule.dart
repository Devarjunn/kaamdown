import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'personal_tasks.dart';
import 'task_filter.dart';

/// Only the signed-in planner's loaded open/done rows reach this selector.
PersonalTask? nextTimedTask(Iterable<PersonalTask> tasks, DateTime now) {
  PersonalTask? best;
  for (final task in tasks) {
    final due = task.draft.instant;
    if (task.done || due == null || due.isBefore(now)) continue;
    if (best != null) {
      final byTime = due.compareTo(best.draft.instant!);
      final byCreation = task.createdAt.compareTo(best.createdAt);
      if (byTime > 0 ||
          (byTime == 0 &&
              (byCreation > 0 ||
                  (byCreation == 0 && task.id.compareTo(best.id) >= 0)))) {
        continue;
      }
    }
    best = task;
  }
  return best;
}

/// Shared scheduling interpretation used by both Today and the wind-up Menu.
/// Guarantees no task appears twice across buckets.
class TodayPlan {
  const TodayPlan({
    required this.today,
    required this.upNext,
    required this.earlierToday,
    required this.anytimeToday,
    required this.overdue,
    required this.completedToday,
    required this.upcomingCount,
  });

  final String today;
  final PersonalTask? upNext;
  final List<PersonalTask> earlierToday;
  final List<PersonalTask> anytimeToday;
  final List<PersonalTask> overdue;
  final List<PersonalTask> completedToday;
  final int upcomingCount;

  bool get isUpNextFuture => upNext != null && upNext!.day != today;
  bool get isUpNextToday => upNext != null && upNext!.day == today;

  /// All unfinished tasks scheduled for today (not including future upNext).
  int get openTodayCount =>
      (isUpNextToday ? 1 : 0) + earlierToday.length + anytimeToday.length;

  int get totalTodayCount => openTodayCount + completedToday.length;

  bool get hasAnyToday => totalTodayCount > 0;
  bool get isDayCompleted =>
      totalTodayCount > 0 &&
      openTodayCount == 0 &&
      overdue.isEmpty &&
      completedToday.isNotEmpty;

  factory TodayPlan.fromTasks(Iterable<PersonalTask> tasks, DateTime now) {
    final today = calendarDay(now);
    final upNext = nextTimedTask(tasks, now);
    final earlier = <PersonalTask>[];
    final anytime = <PersonalTask>[];
    final overdue = <PersonalTask>[];
    final doneToday = <PersonalTask>[];
    var upcomingCount = 0;

    int byInstantThenCreated(PersonalTask a, PersonalTask b) {
      final ad = a.draft.instant;
      final bd = b.draft.instant;
      if (ad != null && bd != null) {
        final cmp = ad.compareTo(bd);
        if (cmp != 0) return cmp;
      } else if (ad != null) {
        return -1;
      } else if (bd != null) {
        return 1;
      }
      final created = a.createdAt.compareTo(b.createdAt);
      return created == 0 ? a.id.compareTo(b.id) : created;
    }

    for (final task in tasks) {
      if (upNext != null && task.id == upNext.id) {
        continue;
      }
      if (task.done) {
        if (task.day == today) doneToday.add(task);
        continue;
      }
      final day = task.day;
      if (day == null) {
        continue;
      }
      if (day.compareTo(today) < 0) {
        overdue.add(task);
      } else if (day.compareTo(today) > 0) {
        upcomingCount++;
      } else {
        final due = task.draft.instant;
        if (due != null && due.isBefore(now)) {
          earlier.add(task);
        } else {
          anytime.add(task);
        }
      }
    }

    earlier.sort(byInstantThenCreated);
    anytime.sort(byInstantThenCreated);
    overdue.sort((a, b) {
      final cmp = a.day!.compareTo(b.day!);
      return cmp == 0 ? byInstantThenCreated(a, b) : cmp;
    });
    doneToday.sort(byInstantThenCreated);

    return TodayPlan(
      today: today,
      upNext: upNext,
      earlierToday: earlier,
      anytimeToday: anytime,
      overdue: overdue,
      completedToday: doneToday,
      upcomingCount: upcomingCount,
    );
  }
}

/// One per signed-in planner. Null rows mean no confirmed list yet.
class PersonalSchedule extends ChangeNotifier {
  PersonalSchedule({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    now = _clock().toLocal();
  }

  final DateTime Function() _clock;
  late DateTime now;
  String get day => calendarDay(now);
  List<PersonalTask>? _tasks;
  List<PersonalTask>? get tasks => _tasks;
  PersonalTask? next;
  TodayPlan? plan;
  Timer? _timer;
  bool _visible = true;
  bool _closed = false;

  int? count(TaskFilter filter, {String? picked}) {
    final current = day;
    return _tasks
        ?.where((task) => filter.matches(task, current, picked ?? current))
        .length;
  }

  void replace(List<PersonalTask> rows) {
    if (_closed) return;
    _tasks = rows;
    refresh();
  }

  void menuVisible(bool visible) {
    refresh();
  }

  void visible(bool visible) {
    _visible = visible;
    refresh();
  }

  void refresh() {
    if (_closed) return;
    _timer?.cancel();
    if (!_visible) return;
    now = _clock().toLocal();
    final rows = _tasks;
    plan = rows == null ? null : TodayPlan.fromTasks(rows, now);
    next = plan?.upNext;
    if (rows != null) {
      var boundary = DateTime(now.year, now.month, now.day + 1);
      final due = next?.draft.instant;
      if (due != null && due.isBefore(boundary)) {
        // Wake right after the upcoming deadline so Today and Menu stay aligned.
        boundary = due.add(const Duration(milliseconds: 1));
      }
      _timer = Timer(boundary.difference(now), refresh);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _tasks = null;
    next = null;
    plan = null;
    super.dispose();
  }
}

/// Dialog routes are outside the planner subtree. Capture this at menu open.
class PersonalScope extends InheritedWidget {
  const PersonalScope({
    required this.schedule,
    required this.openTasks,
    this.openFilter,
    this.openInsights,
    this.openSearch,
    this.openShared,
    this.openTask,
    required super.child,
    super.key,
  });
  final PersonalSchedule schedule;
  final VoidCallback openTasks;
  final void Function(TaskFilter filter, double profileScrollOffset)?
  openFilter;
  final VoidCallback? openInsights;
  final VoidCallback? openSearch;
  final VoidCallback? openShared;
  final ValueChanged<PersonalTask>? openTask;

  @override
  bool updateShouldNotify(PersonalScope oldWidget) =>
      oldWidget.schedule != schedule ||
      oldWidget.openFilter != openFilter ||
      oldWidget.openInsights != openInsights ||
      oldWidget.openSearch != openSearch ||
      oldWidget.openShared != openShared ||
      oldWidget.openTask != openTask;
}
