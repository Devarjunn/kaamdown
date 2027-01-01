import 'personal_tasks.dart';

/// One instance per signed-in navigator. The server assigns task IDs.
class HostedTasks extends SupabaseTasks {
  HostedTasks(super.client, super.owner, bool Function() super.active)
    : super.hosted();

  final _known = <String>{};
  List<TaskDraft>? _uncertain;

  @override
  Future<List<PersonalTask>> load() async {
    final rows = await super.load();
    _known
      ..clear()
      ..addAll(rows.map((row) => row.id));
    _uncertain = null;
    return rows;
  }

  bool _matches(TaskDraft a, TaskDraft b) =>
      a.title == b.title &&
      a.notes == b.notes &&
      a.date == b.date &&
      a.instant?.microsecondsSinceEpoch == b.instant?.microsecondsSinceEpoch;

  Future<List<PersonalTask>> _insert(
    List<TaskDraft> drafts,
    Future<List<PersonalTask>> Function() send,
  ) async {
    final previous = _uncertain;
    if (previous != null) {
      // Read before a user-initiated retry. On an offline read, keep the guard.
      final latest = await super.load();
      for (final task in latest) {
        if (!_known.contains(task.id) &&
            previous.any((draft) => _matches(task.draft, draft))) {
          // Identical content is insufficient proof of who inserted it.
          throw UncertainSave();
        }
      }
    }
    _uncertain = List.unmodifiable(drafts);
    final saved = await send();
    _known.addAll(saved.map((row) => row.id));
    _uncertain = null;
    return saved;
  }

  @override
  Future<PersonalTask> add(TaskDraft draft) async {
    final rows = await _insert([draft], () async => [await super.add(draft)]);
    return rows.single;
  }

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource source,
  ) => _insert(drafts, () => super.addReviewed(drafts, source));
}
