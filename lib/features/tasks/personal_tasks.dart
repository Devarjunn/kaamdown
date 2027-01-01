import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import '../today/models/today_task.dart';

String calendarDay(DateTime local) => local.toIso8601String().split('T').first;

String tomorrow(String today) {
  final date = DateTime.parse(today);
  return calendarDay(DateTime(date.year, date.month, date.day + 1));
}

/// The editor can change just these fields. Clear the old deadline atomically.
class TaskDraft {
  const TaskDraft(this.title, {this.notes, this.date, this.instant})
    : assert(date == null || instant == null);

  final String title;
  final String? notes, date;
  final DateTime? instant;

  String? get day => instant == null ? date : calendarDay(instant!.toLocal());
  TimeOfDay? get time =>
      instant == null ? null : TimeOfDay.fromDateTime(instant!.toLocal());

  Map<String, dynamic> get fields => {
    'title': title,
    'notes': notes,
    'due_date': date,
    'due_at': instant?.toUtc().toIso8601String(),
  };
}

/// Match each returned row once, even when two tasks differ only by their
/// device reminders. A successful insert need not return rows in request order.
List<PersonalTask?> matchReviewedRows(
  Iterable<TaskDraft> drafts,
  List<PersonalTask> rows,
) {
  final remaining = [...rows];
  return drafts.map((draft) {
    final index = remaining.indexWhere(
      (row) =>
          row.title == draft.title &&
          row.notes == draft.notes &&
          row.draft.date == draft.date &&
          row.draft.instant?.microsecondsSinceEpoch ==
              draft.instant?.microsecondsSinceEpoch,
    );
    return index < 0 ? null : remaining.removeAt(index);
  }).toList();
}

class PersonalTask extends TodayTask {
  PersonalTask(
    this.id,
    this.updatedAt,
    this.draft, {
    required this.createdAt,
    required super.done,
    this.completedAt,
  }) : super(draft.title);

  final String id, updatedAt;
  final DateTime createdAt;
  final DateTime? completedAt;
  final TaskDraft draft;
  String? get notes => draft.notes;
  String? get day => draft.day;
  // Resolve both day and time in the device's current zone after resume.
  @override
  TimeOfDay? get time => draft.time;

  factory PersonalTask.fromRow(Map<String, dynamic> row) {
    if (row['status'] != 'open' && row['status'] != 'done') {
      throw StateError('Unexpected personal task status');
    }
    final instant = row['due_at'] as String?;
    final completedRaw = row['completed_at'] as String?;
    return PersonalTask(
      row['id'] as String,
      row['updated_at'] as String,
      TaskDraft(
        row['title'] as String,
        notes: row['notes'] as String?,
        date: row['due_date'] as String?,
        instant: instant == null ? null : DateTime.parse(instant),
      ),
      createdAt: DateTime.parse(row['created_at'] as String),
      done: row['status'] == 'done',
      completedAt: completedRaw == null
          ? null
          : DateTime.parse(completedRaw).toUtc(),
    );
  }
}

enum CaptureSource { text, voice }

/// A lost insert response must not turn another client's row into our Undo.
class UncertainSave implements Exception {
  static const message =
      'A matching task appeared after the last save. Your draft is still here. Check Tasks and refresh before saving another copy.';
}

abstract interface class PersonalTasks {
  Future<List<PersonalTask>> load();
  Future<PersonalTask> add(TaskDraft draft);
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource source,
  );
  Future<Set<String>> undoReviewed(List<PersonalTask> saved);
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft);
  Future<PersonalTask> setDone(
    PersonalTask task,
    bool done, {
    DateTime? completedAt,
  });
  Future<void> delete(PersonalTask task);
}

class SupabaseTasks implements PersonalTasks {
  SupabaseTasks(this._client, this._owner) : _active = null;
  SupabaseTasks.hosted(this._client, this._owner, this._active);
  final SupabaseClient _client;
  final String _owner;
  final bool Function()? _active;
  static const _columns =
      'id,user_id,title,notes,status,due_date,due_at,completed_at,created_at,updated_at';

  void _checkSession() {
    if (_active?.call() == false || _client.auth.currentUser?.id != _owner) {
      throw StateError('Signed out');
    }
  }

  PersonalTask _read(Map<String, dynamic> row) {
    _checkSession();
    if (row['user_id'] != _owner) throw StateError('Unexpected task owner');
    return PersonalTask.fromRow(row);
  }

  @override
  Future<List<PersonalTask>> load() async {
    const size = 100;
    final tasks = <PersonalTask>[];
    for (var start = 0; ; start += size) {
      _checkSession();
      final rows = await _client
          .from('tasks')
          .select(_columns)
          .eq('user_id', _owner)
          .inFilter('status', ['open', 'done'])
          .order('created_at', ascending: true)
          .order('id', ascending: true)
          .range(start, start + size - 1);
      _checkSession();
      tasks.addAll(rows.map(_read));
      if (rows.length < size) return tasks;
    }
  }

  @override
  Future<PersonalTask> add(TaskDraft draft) async {
    _checkSession();
    final row = await _client
        .from('tasks')
        .insert({...draft.fields, if (_active != null) 'user_id': _owner})
        .select(_columns)
        .single();
    return _read(row);
  }

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource source,
  ) async {
    _checkSession();
    if (drafts.isEmpty) throw ArgumentError('No reviewed tasks');
    // One insert keeps the batch together. Only confirmed task fields leave the UI.
    final rows = await _client
        .from('tasks')
        .insert([
          for (final draft in drafts)
            {
              ...draft.fields,
              if (_active != null) 'user_id': _owner,
              'source': source.name,
            },
        ])
        .select(_columns);
    if (rows.length != drafts.length) {
      throw StateError('Incomplete save response');
    }
    return rows.map(_read).toList();
  }

  @override
  Future<Set<String>> undoReviewed(List<PersonalTask> saved) async {
    _checkSession();
    // The database assigns the same statement_timestamp to a bulk insert.
    if (saved.isEmpty) return {};
    final stamp = saved.map((row) => row.updatedAt).toSet().single;
    final removed = <String>{};
    // PostgREST encodes UUIDs in the URL. Bound each request under proxy limits.
    const size = 75;
    for (var start = 0; start < saved.length; start += size) {
      _checkSession();
      final ids = saved.skip(start).take(size).map((t) => t.id).toList();
      final rows = await _client
          .from('tasks')
          .delete()
          .eq('user_id', _owner)
          .eq('updated_at', stamp)
          .inFilter('id', ids)
          .select(_columns);
      _checkSession();
      removed.addAll(rows.map((row) => _read(row).id));
    }
    return removed;
  }

  // Require the version that was actually displayed, including for Undo.
  Future<PersonalTask> _update(
    PersonalTask task,
    Map<String, dynamic> fields,
  ) async {
    _checkSession();
    final row = await _client
        .from('tasks')
        .update(fields)
        .eq('user_id', _owner)
        .eq('id', task.id)
        .eq('updated_at', task.updatedAt)
        .select(_columns)
        .single();
    return _read(row);
  }

  @override
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft) =>
      _update(task, draft.fields);

  @override
  Future<PersonalTask> setDone(
    PersonalTask task,
    bool done, {
    DateTime? completedAt,
  }) => _update(task, {'status': done ? 'done' : 'open'});

  @override
  Future<void> delete(PersonalTask task) async {
    _checkSession();
    final row = await _client
        .from('tasks')
        .delete()
        .eq('user_id', _owner)
        .eq('id', task.id)
        .eq('updated_at', task.updatedAt)
        .select(_columns)
        .single();
    _read(row);
  }
}
