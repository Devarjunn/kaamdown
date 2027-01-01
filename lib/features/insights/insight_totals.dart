import '../tasks/personal_tasks.dart';

enum InsightPeriod {
  week('7 days', 7),
  month('30 days', 30),
  all('All time', null);

  const InsightPeriod(this.label, this.days);
  final String label;
  final int? days;
}

/// Count the current state of personal tasks grouped by creation day.
class InsightTotals {
  const InsightTotals._(this.created, this.completed, this.previousCompleted);

  final int created, completed, previousCompleted;
  double get fraction => created == 0 ? 0 : completed / created;
  int get percent => created == 0 ? 0 : (100 * completed / created).round();

  factory InsightTotals.forPeriod(
    Iterable<PersonalTask> tasks,
    InsightPeriod period,
    String today,
  ) {
    final date = DateTime.parse(today);
    // Local midnight boundaries also work on 23- and 25-hour days.
    DateTime midnight(int offset) =>
        DateTime(date.year, date.month, date.day + offset);
    final end = midnight(1);
    final days = period.days;
    final start = days == null ? null : midnight(1 - days);
    final previousStart = period == InsightPeriod.week ? midnight(-13) : null;
    var created = 0, completed = 0, previous = 0;
    for (final task in tasks) {
      final at = task.createdAt;
      if (!at.isBefore(end)) continue;
      if (start != null && at.isBefore(start)) {
        if (previousStart != null && !at.isBefore(previousStart) && task.done) {
          previous++;
        }
        continue;
      }
      created++;
      if (task.done) completed++;
    }
    return InsightTotals._(created, completed, previous);
  }
}
