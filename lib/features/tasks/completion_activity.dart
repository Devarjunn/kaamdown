import 'personal_tasks.dart';

enum ActivityRangeMode {
  calendarMonth('Calendar month'),
  aroundSelected('Around selected');

  const ActivityRangeMode(this.label);
  final String label;
}

class ActivityDay {
  const ActivityDay({
    required this.date,
    required this.dayKey,
    required this.count,
    required this.tasks,
    required this.inRange,
    required this.isFuture,
    required this.isToday,
  });

  final DateTime date;
  final String dayKey;
  final int count;
  final List<PersonalTask> tasks;
  final bool inRange;
  final bool isFuture;
  final bool isToday;

  /// Discrete accessible intensity level: 0 (none), 1 (1), 2 (2), 3 (3-4), 4 (5+).
  int get level {
    if (count <= 0) return 0;
    if (count == 1) return 1;
    if (count == 2) return 2;
    if (count <= 4) return 3;
    return 4;
  }
}

/// Single-pass local civil-day completion aggregator.
/// - Counts each currently completed personal task ONCE by its latest valid `completedAt`.
/// - Never substitutes `createdAt`, `updatedAt`, `due_date`, or `due_at`.
/// - Tracks `unknownHistoryCount` separately for honest incomplete-history copy.
class CompletionActivityData {
  const CompletionActivityData({
    required this.mode,
    required this.rangeStart,
    required this.rangeEnd,
    required this.todayKey,
    required this.totalCompleted,
    required this.activeDays,
    required this.unknownHistoryCount,
    required this.weeks,
    required this.daysInOrder,
    required this.byDay,
  });

  final ActivityRangeMode mode;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final String todayKey;
  final int totalCompleted;
  final int activeDays;
  final int unknownHistoryCount;
  final List<List<ActivityDay?>> weeks;
  final List<ActivityDay> daysInOrder;
  final Map<String, List<PersonalTask>> byDay;

  /// Builds activity buckets in one pass over [tasks].
  factory CompletionActivityData.compute({
    required Iterable<PersonalTask> tasks,
    required String todayKey,
    required String selectedDayKey,
    required ActivityRangeMode mode,
    int firstDayOfWeekIndex = 0, // 0 = Sunday, 1 = Monday, ...
  }) {
    final todayDate = DateTime.parse(todayKey);
    final selectedDate = DateTime.parse(selectedDayKey);

    late final DateTime rangeStart;
    late final DateTime rangeEnd;
    if (mode == ActivityRangeMode.calendarMonth) {
      rangeStart = DateTime(selectedDate.year, selectedDate.month, 1);
      rangeEnd = DateTime(selectedDate.year, selectedDate.month + 1, 0);
    } else {
      // 15 days before + selected date + 15 days after = 31 dates inclusive.
      rangeStart = DateTime(
        selectedDate.year,
        selectedDate.month,
        selectedDate.day - 15,
      );
      rangeEnd = DateTime(
        selectedDate.year,
        selectedDate.month,
        selectedDate.day + 15,
      );
    }

    final startKey = calendarDay(rangeStart);
    final endKey = calendarDay(rangeEnd);

    final byDay = <String, List<PersonalTask>>{};
    var unknownHistory = 0;

    for (final task in tasks) {
      if (!task.done) continue;
      final completedAt = task.completedAt;
      if (completedAt == null) {
        unknownHistory++;
        continue;
      }
      final local = completedAt.toLocal();
      final key = calendarDay(local);
      if (key.compareTo(startKey) < 0 || key.compareTo(endKey) > 0) continue;
      (byDay[key] ??= []).add(task);
    }

    // Sort tasks within each day stably by completion instant then title.
    for (final list in byDay.values) {
      list.sort((a, b) {
        final cmp = a.completedAt!.compareTo(b.completedAt!);
        return cmp == 0 ? a.title.compareTo(b.title) : cmp;
      });
    }

    // Convert Dart weekday (Mon=1..Sun=7) to 0..6 matching MaterialLocalizations (Sun=0..Sat=6).
    int sunZeroIndex(DateTime d) => d.weekday % 7;

    final leadingBlanks =
        (sunZeroIndex(rangeStart) - firstDayOfWeekIndex + 7) % 7;
    final totalDays =
        DateTime.utc(rangeEnd.year, rangeEnd.month, rangeEnd.day)
            .difference(
              DateTime.utc(rangeStart.year, rangeStart.month, rangeStart.day),
            )
            .inDays +
        1;

    final weeks = <List<ActivityDay?>>[];
    final daysInOrder = <ActivityDay>[];
    var currentWeek = List<ActivityDay?>.filled(7, null);
    var totalCompleted = 0;
    var activeDays = 0;

    final todayUtcDay = DateTime.utc(
      todayDate.year,
      todayDate.month,
      todayDate.day,
    );

    for (var i = 0; i < leadingBlanks; i++) {
      currentWeek[i] = null;
    }

    for (var offset = 0; offset < totalDays; offset++) {
      final date = DateTime(
        rangeStart.year,
        rangeStart.month,
        rangeStart.day + offset,
      );
      final key = calendarDay(date);
      final dateUtcDay = DateTime.utc(date.year, date.month, date.day);
      final isFuture = dateUtcDay.isAfter(todayUtcDay);
      final dayTasks = isFuture
          ? const <PersonalTask>[]
          : (byDay[key] ?? const <PersonalTask>[]);
      final count = dayTasks.length;
      if (!isFuture && count > 0) {
        totalCompleted += count;
        activeDays++;
      }

      final cell = ActivityDay(
        date: date,
        dayKey: key,
        count: count,
        tasks: dayTasks,
        inRange: true,
        isFuture: isFuture,
        isToday: key == todayKey,
      );
      daysInOrder.add(cell);

      final col = (leadingBlanks + offset) % 7;
      currentWeek[col] = cell;
      if (col == 6) {
        weeks.add(currentWeek);
        currentWeek = List<ActivityDay?>.filled(7, null);
      }
    }

    if ((leadingBlanks + totalDays) % 7 != 0) {
      weeks.add(currentWeek);
    }

    return CompletionActivityData(
      mode: mode,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      todayKey: todayKey,
      totalCompleted: totalCompleted,
      activeDays: activeDays,
      unknownHistoryCount: unknownHistory,
      weeks: weeks,
      daysInOrder: daysInOrder,
      byDay: byDay,
    );
  }

  String get summaryText {
    if (totalCompleted == 0) {
      return mode == ActivityRangeMode.calendarMonth
          ? 'No tasks finished this month yet.'
          : 'No tasks finished in this 31-day range yet.';
    }
    final taskWord = totalCompleted == 1 ? 'task' : 'tasks';
    final dayWord = activeDays == 1 ? 'day' : 'days';
    return '$totalCompleted $taskWord finished across $activeDays $dayWord';
  }
}

/// Formats an unambiguous localized range label, handling cross-month and cross-year spans.
String formatDateSpan(DateTime start, DateTime end, {String? localeTag}) {
  final startMonth = _shortMonth(start.month);
  final endMonth = _shortMonth(end.month);
  if (start.year == end.year && start.month == end.month) {
    if (start.day == end.day) return '$startMonth ${start.day}, ${start.year}';
    return '$startMonth ${start.day} – ${end.day}, ${start.year}';
  }
  if (start.year == end.year) {
    return '$startMonth ${start.day} – $endMonth ${end.day}';
  }
  return '$startMonth ${start.day}, ${start.year} – $endMonth ${end.day}, ${end.year}';
}

String _shortMonth(int month) => const [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
][month - 1];

String fullMonthName(int month) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][month - 1];
