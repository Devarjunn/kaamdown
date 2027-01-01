import '../today/models/today_task.dart';
import 'personal_tasks.dart';

enum TaskFilter {
  open('Open', 'Nothing open right now. Enjoy the space.'),
  today('Today', 'No tasks for today. Enjoy the space.'),
  upcoming('Upcoming', 'Nothing coming up just yet.'),
  done('Done', 'Completed tasks will be here when you’re ready.'),
  overdue('Overdue', 'Nothing waiting from earlier days.'),
  undated('No date set', 'Nothing waiting for a date.'),
  pick('Pick date', 'No plans for this date.'),
  active('Due or undated', 'Nothing due or undated right now.');

  const TaskFilter(this.label, this.empty);
  final String label, empty;

  static TaskFilter forTask(PersonalTask task, String today) {
    if (task.done) return TaskFilter.done;
    final day = task.day;
    if (day == null) return undated;
    if (day == today) return TaskFilter.today;
    return day.compareTo(today) > 0 ? upcoming : overdue;
  }

  String? initialDay(String current, String picked) => switch (this) {
    pick => picked,
    upcoming => tomorrow(current),
    undated => null,
    _ => current,
  };

  bool matches(PersonalTask task, String current, String picked) =>
      switch (this) {
        open => !task.done,
        today => task.day == current,
        pick => task.day == picked,
        active =>
          !task.done && (task.day == null || task.day!.compareTo(current) <= 0),
        _ => forTask(task, current) == this,
      };

  List<PersonalTask> select(
    List<PersonalTask> tasks,
    String current,
    String picked,
  ) {
    final list = tasks.where((task) => matches(task, current, picked)).toList();
    if (this == today || this == pick) {
      list.sort(TodayTask.byTime);
    } else if (this == upcoming) {
      list.sort((a, b) {
        final date = a.day!.compareTo(b.day!);
        return date == 0 ? TodayTask.byTime(a, b) : date;
      });
    } else if (this == open || this == active) {
      list.sort((a, b) {
        final ad = a.day;
        final bd = b.day;
        if (ad == null && bd == null) return TodayTask.byTime(a, b);
        if (ad == null) return 1;
        if (bd == null) return -1;
        final cmp = ad.compareTo(bd);
        return cmp == 0 ? TodayTask.byTime(a, b) : cmp;
      });
    } else if (this == overdue) {
      list.sort((a, b) {
        final cmp = a.day!.compareTo(b.day!);
        return cmp == 0 ? TodayTask.byTime(a, b) : cmp;
      });
    }
    return list;
  }
}
