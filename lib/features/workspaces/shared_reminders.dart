import '../tasks/personal_tasks.dart';
import 'workspace_models.dart';

/// V2-16: Converts eligible accepted shared assignments into namespaced local
/// reminder entries so they never collide with Personal tasks or leak across
/// accounts or workspaces. Pending/declined/withdrawn requests never alert.
String sharedReminderId(String workspaceId, String taskId) =>
    'ws:$workspaceId:task:$taskId';

List<PersonalTask> eligibleSharedReminders({
  required String ownerId,
  required Iterable<SharedTask> tasks,
  required DateTime now,
}) {
  final eligible = <PersonalTask>[];
  for (final task in tasks) {
    if (task.state != SharedTaskState.accepted) continue;
    if (task.assigneeId != ownerId) continue;
    if (task.isDone) continue;
    final due = task.dueAt;
    if (due == null || !due.isAfter(now)) continue;
    eligible.add(
      PersonalTask(
        sharedReminderId(task.workspaceId, task.id),
        '${task.revision}',
        TaskDraft(task.title, notes: task.notes, instant: due),
        createdAt: task.createdAt,
        done: false,
      ),
    );
  }
  return eligible;
}
