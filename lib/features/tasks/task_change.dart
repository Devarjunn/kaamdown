import '../settings/device_profile.dart';
import 'personal_tasks.dart';

/// A confirmed database change. An absent prior value means a new task.
class TaskChange {
  const TaskChange(
    this.before,
    this.after, {
    this.previousReminder,
    this.reminder,
    this.previousConfig,
    this.reminderConfig,
  }) : assert(before != null || after != null);
  final PersonalTask? before, after;
  final DateTime? previousReminder, reminder;
  final ReminderConfig? previousConfig, reminderConfig;

  String get message {
    if (after == null) return 'Task deleted';
    if (before == null) return 'Task added';
    if (before!.done == after!.done) return 'Changes saved';
    return after!.done ? 'Task completed' : 'Task reopened';
  }

  Future<TaskChange> undo(PersonalTasks store) async {
    final current = after!;
    final original = before;
    if (original == null) {
      await store.delete(current);
      return TaskChange(current, null);
    }
    final restored = original.done == current.done
        ? await store.edit(current, original.draft)
        : await store.setDone(
            current,
            original.done,
            completedAt: original.completedAt,
          );
    return TaskChange(
      current,
      restored,
      reminder: previousReminder,
      reminderConfig: previousConfig,
    );
  }

  List<PersonalTask> apply(List<PersonalTask> tasks) {
    if (before == null) return [...tasks, after!];
    return [
      for (final task in tasks)
        if (task.id != before!.id) task else ?after,
    ];
  }
}
