// Durable local-first personal storage (V3.1):
// - Backed by Android SQLite in noBackupFilesDir via `kaamdown/local_db`.
// - Strictly partitioned per ownerKey ('guest' vs 'hosted:<origin>:<uid>').
// - Outbox operations + deletion tombstones prevent silent overwrites & resurrection.
// - Explicit preview required before importing guest tasks into an account.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:supabase/supabase.dart' show PostgrestException;

import 'personal_tasks.dart';

const String guestOwnerKey = 'guest';

enum TaskSyncState { localOnly, pendingSync, synced, conflict }

class LocalTaskRecord {
  const LocalTaskRecord({required this.task, required this.syncState});

  final PersonalTask task;
  final TaskSyncState syncState;

  Map<String, dynamic> toChannelMap() => {
    'id': task.id,
    'title': task.title,
    'notes': task.notes,
    'due_date': task.draft.date,
    'due_at_utc': task.draft.instant?.toUtc().toIso8601String(),
    'done': task.done,
    'completed_at_utc': task.completedAt?.toUtc().toIso8601String(),
    'created_at_utc': task.createdAt.toUtc().toIso8601String(),
    'updated_at': task.updatedAt,
    'sync_state': syncState.name,
  };

  static LocalTaskRecord fromMap(Map<String, dynamic> m) {
    final instant = m['due_at_utc'] as String?;
    final completedRaw = m['completed_at_utc'] as String?;
    return LocalTaskRecord(
      task: PersonalTask(
        m['id'] as String,
        m['updated_at'] as String,
        TaskDraft(
          m['title'] as String,
          notes: m['notes'] as String?,
          date: m['due_date'] as String?,
          instant: instant == null ? null : DateTime.parse(instant),
        ),
        createdAt: DateTime.parse(m['created_at_utc'] as String),
        done: m['done'] == true,
        completedAt: completedRaw == null
            ? null
            : DateTime.parse(completedRaw).toUtc(),
      ),
      syncState: TaskSyncState.values.firstWhere(
        (s) => s.name == (m['sync_state'] as String?),
        orElse: () => TaskSyncState.localOnly,
      ),
    );
  }
}

class OutboxOp {
  const OutboxOp({
    required this.opId,
    required this.taskId,
    required this.opKind,
    required this.payloadJson,
    this.expectedUpdatedAt,
    this.attempts = 0,
    required this.createdAtMs,
  });

  final String opId;
  final String taskId;
  final String opKind; // 'create' | 'edit' | 'setDone' | 'delete'
  final String payloadJson;
  final String? expectedUpdatedAt;
  final int attempts;
  final int createdAtMs;

  Map<String, dynamic> toChannelMap() => {
    'op_id': opId,
    'task_id': taskId,
    'op_kind': opKind,
    'payload_json': payloadJson,
    'expected_updated_at': expectedUpdatedAt,
    'attempts': attempts,
    'created_at_ms': createdAtMs,
  };

  static OutboxOp fromMap(Map<String, dynamic> m) => OutboxOp(
    opId: m['op_id'] as String,
    taskId: m['task_id'] as String,
    opKind: m['op_kind'] as String,
    payloadJson: m['payload_json'] as String,
    expectedUpdatedAt: m['expected_updated_at'] as String?,
    attempts: (m['attempts'] as num?)?.toInt() ?? 0,
    createdAtMs: (m['created_at_ms'] as num?)?.toInt() ?? 0,
  );
}

class LocalOwnerSnapshot {
  const LocalOwnerSnapshot({
    required this.tasks,
    required this.outbox,
    required this.tombstones,
  });

  final List<LocalTaskRecord> tasks;
  final List<OutboxOp> outbox;
  final Set<String> tombstones;
}

abstract interface class LocalTaskStore {
  /// Persist a task change and its retry state in the same transaction.
  Future<void> applyChanges(
    String ownerKey, {
    List<LocalTaskRecord> rows = const [],
    List<String> deleted = const [],
    List<OutboxOp> pending = const [],
    List<String> acknowledged = const [],
  });
  Future<LocalOwnerSnapshot> loadAll(String ownerKey);
  Future<void> upsertTask(String ownerKey, LocalTaskRecord record);
  Future<void> deleteTask(String ownerKey, String taskId, int deletedAtMs);
  Future<void> enqueueOp(String ownerKey, OutboxOp op);
  Future<void> removeOp(String ownerKey, String opId);
  Future<void> replaceOwnerTasks(String ownerKey, List<LocalTaskRecord> rows);
  Future<void> clearOwner(String ownerKey);
  Future<int> countTasks(String ownerKey);
}

class SqliteLocalTaskStore implements LocalTaskStore {
  const SqliteLocalTaskStore();
  static const _channel = MethodChannel('kaamdown/local_db');

  @override
  Future<void> applyChanges(
    String ownerKey, {
    List<LocalTaskRecord> rows = const [],
    List<String> deleted = const [],
    List<OutboxOp> pending = const [],
    List<String> acknowledged = const [],
  }) => _channel.invokeMethod<void>('applyChanges', {
    'owner': ownerKey,
    'tasks': [for (final row in rows) row.toChannelMap()],
    'deleted': deleted,
    'pending': [for (final op in pending) op.toChannelMap()],
    'acknowledged': acknowledged,
  });

  @override
  Future<LocalOwnerSnapshot> loadAll(String ownerKey) async {
    final raw = await _channel.invokeMethod<String>('loadAll', {
      'owner': ownerKey,
    });
    if (raw == null || raw.isEmpty) {
      return const LocalOwnerSnapshot(tasks: [], outbox: [], tombstones: {});
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return LocalOwnerSnapshot(
      tasks: [
        for (final row in (decoded['tasks'] as List? ?? const []))
          LocalTaskRecord.fromMap(row as Map<String, dynamic>),
      ],
      outbox: [
        for (final op in (decoded['outbox'] as List? ?? const []))
          OutboxOp.fromMap(op as Map<String, dynamic>),
      ],
      tombstones: {
        for (final id in (decoded['tombstones'] as List? ?? const []))
          id as String,
      },
    );
  }

  @override
  Future<void> upsertTask(String ownerKey, LocalTaskRecord record) =>
      _channel.invokeMethod<void>('upsertTask', {
        'owner': ownerKey,
        'task': record.toChannelMap(),
      });

  @override
  Future<void> deleteTask(String ownerKey, String taskId, int deletedAtMs) =>
      _channel.invokeMethod<void>('deleteTask', {
        'owner': ownerKey,
        'taskId': taskId,
        'deletedAtMs': deletedAtMs,
      });

  @override
  Future<void> enqueueOp(String ownerKey, OutboxOp op) =>
      _channel.invokeMethod<void>('enqueueOp', {
        'owner': ownerKey,
        'op': op.toChannelMap(),
      });

  @override
  Future<void> removeOp(String ownerKey, String opId) => _channel
      .invokeMethod<void>('removeOp', {'owner': ownerKey, 'opId': opId});

  @override
  Future<void> replaceOwnerTasks(String ownerKey, List<LocalTaskRecord> rows) =>
      _channel.invokeMethod<void>('replaceOwnerTasks', {
        'owner': ownerKey,
        'tasks': [for (final r in rows) r.toChannelMap()],
      });

  @override
  Future<void> clearOwner(String ownerKey) =>
      _channel.invokeMethod<void>('clearOwner', {'owner': ownerKey});

  @override
  Future<int> countTasks(String ownerKey) async =>
      await _channel.invokeMethod<int>('countTasks', {'owner': ownerKey}) ?? 0;
}

/// Deterministic in-memory adapter used strictly in automated tests.
class InMemoryLocalTaskStore implements LocalTaskStore {
  final _tasks = <String, Map<String, LocalTaskRecord>>{};
  final _outbox = <String, Map<String, OutboxOp>>{};
  final _tombstones = <String, Set<String>>{};

  @override
  Future<void> applyChanges(
    String ownerKey, {
    List<LocalTaskRecord> rows = const [],
    List<String> deleted = const [],
    List<OutboxOp> pending = const [],
    List<String> acknowledged = const [],
  }) async {
    for (final id in deleted) {
      _tasks[ownerKey]?.remove(id);
      if (!id.startsWith('local-')) (_tombstones[ownerKey] ??= {}).add(id);
    }
    for (final row in rows) {
      (_tasks[ownerKey] ??= {})[row.task.id] = row;
    }
    for (final id in acknowledged) {
      _outbox[ownerKey]?.remove(id);
    }
    for (final op in pending) {
      (_outbox[ownerKey] ??= {})[op.opId] = op;
    }
  }

  @override
  Future<LocalOwnerSnapshot> loadAll(String ownerKey) async =>
      LocalOwnerSnapshot(
        tasks: List.of(_tasks[ownerKey]?.values ?? const []),
        outbox: List.of(_outbox[ownerKey]?.values ?? const []),
        tombstones: Set.of(_tombstones[ownerKey] ?? const {}),
      );

  @override
  Future<void> upsertTask(String ownerKey, LocalTaskRecord record) async {
    (_tasks[ownerKey] ??= {})[record.task.id] = record;
  }

  @override
  Future<void> deleteTask(
    String ownerKey,
    String taskId,
    int deletedAtMs,
  ) async {
    _tasks[ownerKey]?.remove(taskId);
    (_tombstones[ownerKey] ??= {}).add(taskId);
  }

  @override
  Future<void> enqueueOp(String ownerKey, OutboxOp op) async {
    (_outbox[ownerKey] ??= {})[op.opId] = op;
  }

  @override
  Future<void> removeOp(String ownerKey, String opId) async {
    _outbox[ownerKey]?.remove(opId);
  }

  @override
  Future<void> replaceOwnerTasks(
    String ownerKey,
    List<LocalTaskRecord> rows,
  ) async {
    _tasks[ownerKey] = {for (final r in rows) r.task.id: r};
  }

  @override
  Future<void> clearOwner(String ownerKey) async {
    _tasks.remove(ownerKey);
    _outbox.remove(ownerKey);
    _tombstones.remove(ownerKey);
  }

  @override
  Future<int> countTasks(String ownerKey) async =>
      _tasks[ownerKey]?.length ?? 0;
}

String _newLocalId(String prefix) {
  final rng = Random.secure();
  final hex = List<int>.generate(
    8,
    (_) => rng.nextInt(256),
  ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '$prefix-${DateTime.now().millisecondsSinceEpoch}-$hex';
}

/// Local-first [PersonalTasks] implementation.
/// - When [remote] is null, operates as a pure offline Guest Planner (`ownerKey = 'guest'`).
/// - When [remote] is set, persists locally FIRST, enqueues an outbox op, syncs safely
///   without resurrection of tombstoned deletions or silent overwrite of remote conflicts.
class LocalFirstTasks implements PersonalTasks {
  LocalFirstTasks({required this.ownerKey, required this.store, this.remote});

  final String ownerKey;
  final LocalTaskStore store;
  final PersonalTasks? remote;

  final syncStates = <String, TaskSyncState>{};
  int pendingOutboxCount = 0;

  @override
  Future<List<PersonalTask>> load() => _serial(_load);

  Future<List<PersonalTask>> _load() async {
    final snapshot = await store.loadAll(ownerKey);
    pendingOutboxCount = snapshot.outbox.length;
    syncStates
      ..clear()
      ..addEntries(snapshot.tasks.map((r) => MapEntry(r.task.id, r.syncState)));

    final r = remote;
    if (r == null) {
      return [for (final rec in snapshot.tasks) rec.task];
    }

    // Best-effort outbox replay + reconciliation; never fail offline!
    try {
      if (snapshot.outbox.isNotEmpty) {
        // One reachability check before draining a possibly large offline queue.
        final current = await r.load();
        await _replayOutbox(snapshot, current);
      }
      final after = snapshot.outbox.isEmpty
          ? snapshot
          : await store.loadAll(ownerKey);
      final remoteTasks = await r.load();
      final pendingIds = {for (final op in after.outbox) op.taskId};
      final cached = {for (final rec in after.tasks) rec.task.id: rec};
      final merged = <String, LocalTaskRecord>{};

      for (final rt in remoteTasks) {
        if (after.tombstones.contains(rt.id)) {
          continue; // Never resurrect deleted rows!
        }
        final local = cached[rt.id];
        if (pendingIds.contains(rt.id) && local != null) {
          merged[rt.id] = local;
          continue;
        }
        // Preserve the reconciled offline completion day for the exact same server revision
        // (until another device modifies/reopens/re-completes the row).
        if (local != null &&
            local.task.done &&
            rt.done &&
            local.task.updatedAt == rt.updatedAt) {
          merged[rt.id] = LocalTaskRecord(
            task: _reconcileCompletedAt(rt, local.task.completedAt),
            syncState: TaskSyncState.synced,
          );
          continue;
        }
        merged[rt.id] = LocalTaskRecord(
          task: rt,
          syncState: TaskSyncState.synced,
        );
      }
      // Preserve unsynced local-only rows & conflicts.
      for (final lr in after.tasks) {
        if (!merged.containsKey(lr.task.id) &&
            (lr.syncState == TaskSyncState.pendingSync ||
                lr.syncState == TaskSyncState.conflict ||
                pendingIds.contains(lr.task.id))) {
          merged[lr.task.id] = lr;
        }
      }

      final rows = merged.values.toList()
        ..sort((a, b) => a.task.createdAt.compareTo(b.task.createdAt));
      await store.replaceOwnerTasks(ownerKey, rows);
      pendingOutboxCount = after.outbox.length;
      syncStates
        ..clear()
        ..addEntries(rows.map((r) => MapEntry(r.task.id, r.syncState)));
      return [for (final rec in rows) rec.task];
    } on PlatformException {
      rethrow;
    } catch (_) {
      // Some inserts may already have received their permanent IDs.
      final latest = await store.loadAll(ownerKey);
      pendingOutboxCount = latest.outbox.length;
      return [for (final rec in latest.tasks) rec.task];
    }
  }

  // A refresh must never replace a newer edit or replay the same insert twice.
  Future<void> _tail = Future.value();
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _apply({
    List<LocalTaskRecord> rows = const [],
    List<String> deleted = const [],
    List<OutboxOp> pending = const [],
    List<OutboxOp> acknowledged = const [],
  }) async {
    await store.applyChanges(
      ownerKey,
      rows: rows,
      deleted: deleted,
      pending: pending,
      acknowledged: [for (final op in acknowledged) op.opId],
    );
    for (final id in deleted) {
      syncStates.remove(id);
    }
    for (final row in rows) {
      syncStates[row.task.id] = row.syncState;
    }
    pendingOutboxCount += pending.length - acknowledged.length;
  }

  LocalTaskRecord _local(PersonalTask task) => LocalTaskRecord(
    task: task,
    syncState: remote == null
        ? TaskSyncState.localOnly
        : TaskSyncState.pendingSync,
  );

  OutboxOp _op(
    PersonalTask task,
    String kind, {
    CaptureSource? source,
    String? batch,
  }) => OutboxOp(
    opId: _newLocalId('op'),
    taskId: task.id,
    opKind: kind,
    expectedUpdatedAt: kind == 'create' ? null : task.updatedAt,
    payloadJson: jsonEncode({
      if (source != null) 'source': source.name,
      'batch': ?batch,
    }),
    createdAtMs: DateTime.now().millisecondsSinceEpoch,
  );

  Future<void> _replayOutbox(
    LocalOwnerSnapshot snapshot,
    List<PersonalTask> current,
  ) async {
    final rows = {for (final rec in snapshot.tasks) rec.task.id: rec.task};
    // A server insert can commit before its response is lost. Never claim an
    // unknown ID for Undo or retry an ambiguous batch across process restarts.
    (String, String?, String?, int?) fields(PersonalTask t) => (
      t.title,
      t.notes,
      t.draft.date,
      t.draft.instant?.microsecondsSinceEpoch,
    );
    final unknown = {
      for (final t in current)
        if (!rows.containsKey(t.id)) fields(t),
    };
    final groups = <String, List<OutboxOp>>{};
    for (final op in snapshot.outbox) {
      (groups[op.taskId] ??= []).add(op);
    }
    final batches = <String, List<PersonalTask>>{};
    final sources = <String, CaptureSource?>{};
    for (final entry in groups.entries) {
      final task = rows[entry.key];
      final ops = entry.value;
      if (task == null && !ops.any((o) => o.opKind == 'delete')) {
        // Legacy builds left operations behind after cancelling local creates.
        await _apply(acknowledged: ops);
        continue;
      }
      final create = ops.where((o) => o.opKind == 'create').firstOrNull;
      if (create != null && task != null) {
        final data = jsonDecode(create.payloadJson) as Map<String, dynamic>;
        final batch = data['batch'] as String? ?? create.opId;
        (batches[batch] ??= []).add(task);
        sources[batch] = CaptureSource.values
            .where((s) => s.name == data['source'])
            .firstOrNull;
      } else {
        await _syncChanges(task, ops);
      }
    }
    for (final batch in batches.entries) {
      if (batch.value.any(
        (t) =>
            syncStates[t.id] == TaskSyncState.conflict ||
            unknown.contains(fields(t)),
      )) {
        await _apply(
          rows: [
            for (final t in batch.value)
              LocalTaskRecord(task: t, syncState: TaskSyncState.conflict),
          ],
        );
        continue;
      }
      await _syncCreates(batch.value, sources[batch.key], [
        for (final t in batch.value) ...groups[t.id]!,
      ]);
    }
  }

  Future<List<PersonalTask>> _syncCreates(
    List<PersonalTask> tasks,
    CaptureSource? source,
    List<OutboxOp> ops,
  ) async {
    final List<PersonalTask> response;
    try {
      response = source == null
          ? [await remote!.add(tasks.single.draft)]
          : await remote!.addReviewed([for (final t in tasks) t.draft], source);
    } catch (_) {
      return tasks;
    }
    if (response.length != tasks.length) {
      throw StateError('Incomplete save response');
    }
    final matched = matchReviewedRows(tasks.map((t) => t.draft), response);
    // Preserve the assigned IDs even if the server normalized a field.
    final unmatched = response.where((row) => !matched.contains(row)).iterator;
    final created = <PersonalTask>[
      for (final row in matched)
        if (row != null) row else if (unmatched.moveNext()) unmatched.current,
    ];
    final next = <LocalTaskRecord>[];
    final remaining = <OutboxOp>[];
    for (var i = 0; i < tasks.length; i++) {
      final row = created[i];
      if (tasks[i].done) {
        remaining.add(_op(row, 'setDone'));
        next.add(
          _local(
            PersonalTask(
              row.id,
              row.updatedAt,
              row.draft,
              createdAt: row.createdAt,
              done: true,
              completedAt: tasks[i].completedAt,
            ),
          ),
        );
      } else {
        next.add(LocalTaskRecord(task: row, syncState: TaskSyncState.synced));
      }
    }
    // Checkpoint the assigned IDs before any further network operation.
    await _apply(
      rows: next,
      deleted: [for (final t in tasks) t.id],
      acknowledged: ops,
      pending: remaining,
    );
    for (final op in remaining) {
      await _syncChanges(next.firstWhere((r) => r.task.id == op.taskId).task, [
        op,
      ]);
    }
    return created;
  }

  Future<PersonalTask?> _syncChanges(
    PersonalTask? task,
    List<OutboxOp> ops,
  ) async {
    final first = ops.first;
    var base = PersonalTask(
      first.taskId,
      first.expectedUpdatedAt ?? '',
      task?.draft ?? const TaskDraft(''),
      createdAt: task?.createdAt ?? DateTime.now().toUtc(),
      done: task?.done ?? false,
      completedAt: task?.completedAt,
    );
    try {
      if (ops.any((o) => o.opKind == 'delete')) {
        await remote!.delete(base);
        await _apply(acknowledged: ops);
        return null;
      }
      if (task == null) return null;
      final changeStatus = ops.any((o) => o.opKind == 'setDone');
      if (ops.any((o) => o.opKind == 'edit')) {
        base = await remote!.edit(base, task.draft);
        if (changeStatus) {
          final pending = [_op(base, 'setDone')];
          await _apply(acknowledged: ops, pending: pending);
          ops = pending;
        }
      }
      if (changeStatus) {
        base = await remote!.setDone(
          base,
          task.done,
          completedAt: task.completedAt,
        );
      }
      final synced = _reconcileCompletedAt(base, task.completedAt);
      await _apply(
        rows: [LocalTaskRecord(task: synced, syncState: TaskSyncState.synced)],
        acknowledged: ops,
      );
      return synced;
    } on PlatformException {
      rethrow;
    } catch (err) {
      if (task != null &&
          ((err is PostgrestException && err.code == 'PGRST116') ||
              err.toString().toLowerCase().contains('conflict'))) {
        await _apply(
          rows: [
            LocalTaskRecord(task: task, syncState: TaskSyncState.conflict),
          ],
        );
      }
      return task;
    }
  }

  @override
  Future<PersonalTask> add(TaskDraft draft) =>
      _serial(() async => (await _create([draft], null)).single);

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource source,
  ) => _serial(() => _create(drafts, source));

  Future<List<PersonalTask>> _create(
    List<TaskDraft> drafts,
    CaptureSource? source,
  ) async {
    if (drafts.isEmpty) throw ArgumentError('No reviewed tasks');
    final now = DateTime.now().toUtc();
    final batch = _newLocalId('batch');
    final tasks = [
      for (final d in drafts)
        PersonalTask(
          _newLocalId('local'),
          now.toIso8601String(),
          d,
          createdAt: now,
          done: false,
        ),
    ];
    final ops = [
      if (remote != null)
        for (final t in tasks) _op(t, 'create', source: source, batch: batch),
    ];
    await _apply(rows: tasks.map(_local).toList(), pending: ops);
    if (remote == null) return tasks;
    return _syncCreates(tasks, source, ops);
  }

  @override
  Future<Set<String>> undoReviewed(List<PersonalTask> saved) =>
      _serial(() async {
        final snapshot = await store.loadAll(ownerKey);
        final versions = {
          for (final rec in snapshot.tasks) rec.task.id: rec.task.updatedAt,
        };
        final unchanged = saved
            .where((t) => versions[t.id] == t.updatedAt)
            .toList();
        if (unchanged.isEmpty) return <String>{};
        if (remote != null &&
            unchanged.every((t) => !t.id.startsWith('local-'))) {
          final removed = await remote!.undoReviewed(unchanged);
          await _apply(deleted: removed.toList());
          return removed;
        }
        final ids = unchanged.map((t) => t.id).toSet();
        pendingOutboxCount = snapshot.outbox.length;
        await _apply(
          deleted: ids.toList(),
          acknowledged: snapshot.outbox
              .where((op) => ids.contains(op.taskId))
              .toList(),
        );
        return ids;
      });

  PersonalTask _reconcileCompletedAt(
    PersonalTask remoteTask,
    DateTime? offlineCompletedAt,
  ) {
    if (!remoteTask.done || offlineCompletedAt == null) return remoteTask;
    final remoteAt = remoteTask.completedAt?.toUtc();
    final localAt = offlineCompletedAt.toUtc();
    // Preserve the actual offline completion time if the server trigger stamped a
    // later receipt time during delayed upload (e.g., across midnight).
    if (remoteAt == null || localAt.isBefore(remoteAt)) {
      return PersonalTask(
        remoteTask.id,
        remoteTask.updatedAt,
        remoteTask.draft,
        createdAt: remoteTask.createdAt,
        done: true,
        completedAt: localAt,
      );
    }
    return remoteTask;
  }

  @override
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft) =>
      _serial(() => _update(task, draft, task.done, task.completedAt, 'edit'));

  @override
  Future<PersonalTask> setDone(
    PersonalTask task,
    bool done, {
    DateTime? completedAt,
  }) => _serial(
    () => _update(
      task,
      task.draft,
      done,
      done
          ? completedAt?.toUtc() ?? task.completedAt ?? DateTime.now().toUtc()
          : null,
      'setDone',
    ),
  );

  Future<PersonalTask> _update(
    PersonalTask task,
    TaskDraft draft,
    bool done,
    DateTime? completedAt,
    String kind,
  ) async {
    final now = DateTime.now().toUtc();
    final version = now.toIso8601String() == task.updatedAt
        ? now.add(const Duration(microseconds: 1)).toIso8601String()
        : now.toIso8601String();
    final updated = PersonalTask(
      task.id,
      version,
      draft,
      createdAt: task.createdAt,
      done: done,
      completedAt: completedAt,
    );
    final queued =
        task.id.startsWith('local-') ||
        syncStates[task.id] == TaskSyncState.pendingSync ||
        syncStates[task.id] == TaskSyncState.conflict;
    final ops = [if (remote != null) _op(task, kind)];
    await _apply(rows: [_local(updated)], pending: ops);
    if (remote == null || queued) return updated;
    return await _syncChanges(updated, ops) ?? updated;
  }

  @override
  Future<void> delete(PersonalTask task) => _serial(() async {
    if (remote == null) {
      await _apply(deleted: [task.id]);
      return;
    }
    final snapshot = await store.loadAll(ownerKey);
    pendingOutboxCount = snapshot.outbox.length;
    final previous = snapshot.outbox
        .where((op) => op.taskId == task.id)
        .toList();
    final ops = [if (!task.id.startsWith('local-')) _op(task, 'delete')];
    await _apply(
      deleted: [task.id],
      acknowledged: ops.isEmpty ? previous : [],
      pending: ops,
    );
    if (ops.isNotEmpty) await _syncChanges(null, [...previous, ...ops]);
  });
}

/// Explicit, user-confirmed Guest -> Account task import (never automatic).
Future<int> importGuestTasksToAccount({
  required LocalTaskStore store,
  required PersonalTasks target,
  required List<PersonalTask> selected,
}) async {
  if (selected.isEmpty) return 0;
  var imported = 0;
  for (final t in selected) {
    final created = await target.add(t.draft);
    if (t.done) {
      await target.setDone(created, true, completedAt: t.completedAt);
    }
    await store.deleteTask(
      guestOwnerKey,
      t.id,
      DateTime.now().millisecondsSinceEpoch,
    );
    imported++;
  }
  return imported;
}
