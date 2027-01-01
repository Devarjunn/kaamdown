import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/features/tasks/local_task_store.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';

class _FakeRemote implements PersonalTasks {
  bool online = true;
  bool failDone = false;
  bool loseInsertResponse = false;
  final batches = <CaptureSource>[];
  final rows = <String, PersonalTask>{};
  int seq = 1;

  void _check() {
    if (!online) throw Exception('offline');
  }

  void _version(PersonalTask task) {
    _check();
    if (rows[task.id]?.updatedAt != task.updatedAt) {
      throw StateError('conflict');
    }
  }

  @override
  Future<List<PersonalTask>> load() async {
    _check();
    return rows.values.toList();
  }

  @override
  Future<PersonalTask> add(TaskDraft draft) async {
    _check();
    final id = 'r-${seq++}';
    final now = DateTime.now().toUtc();
    final t = PersonalTask(
      id,
      now.toIso8601String(),
      draft,
      createdAt: now,
      done: false,
    );
    rows[id] = t;
    if (loseInsertResponse) throw Exception('lost response');
    return t;
  }

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource source,
  ) async {
    _check();
    batches.add(source);
    final out = <PersonalTask>[];
    for (final d in drafts) {
      out.add(await add(d));
    }
    return out;
  }

  @override
  Future<Set<String>> undoReviewed(List<PersonalTask> saved) async {
    _check();
    final ids = {
      for (final t in saved)
        if (rows[t.id]?.updatedAt == t.updatedAt) t.id,
    };
    rows.removeWhere((k, _) => ids.contains(k));
    return ids;
  }

  @override
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft) async {
    _version(task);
    final updated = PersonalTask(
      task.id,
      'revision-${seq++}',
      draft,
      createdAt: task.createdAt,
      done: rows[task.id]!.done,
      completedAt: rows[task.id]!.completedAt,
    );
    rows[task.id] = updated;
    return updated;
  }

  @override
  Future<PersonalTask> setDone(
    PersonalTask task,
    bool done, {
    DateTime? completedAt,
  }) async {
    _version(task);
    if (failDone) throw Exception('offline');
    final updated = PersonalTask(
      task.id,
      'revision-${seq++}',
      task.draft,
      createdAt: task.createdAt,
      done: done,
      completedAt: done ? (completedAt ?? DateTime.now().toUtc()) : null,
    );
    rows[task.id] = updated;
    return updated;
  }

  @override
  Future<void> delete(PersonalTask task) async {
    _version(task);
    rows.remove(task.id);
  }
}

void main() {
  group('Reconnect', () {
    late InMemoryLocalTaskStore store;
    late _FakeRemote remote;
    LocalFirstTasks start() =>
        LocalFirstTasks(ownerKey: 'owner', store: store, remote: remote);
    setUp(() {
      store = InMemoryLocalTaskStore();
      remote = _FakeRemote();
    });
    test(
      'offline create, edit and completion coalesce on simultaneous refresh',
      () async {
        final repo = start();
        remote.online = false;
        final task = await repo.add(const TaskDraft('A'));
        final edited = await repo.edit(task, const TaskDraft('B'));
        await repo.setDone(edited, true, completedAt: DateTime.utc(2025));
        remote.online = true;
        final next = start();
        await Future.wait([next.load(), next.load()]);
        expect(remote.rows.values.single.title, 'B');
        expect(remote.rows.values.single.completedAt, DateTime.utc(2025));
        expect(next.pendingOutboxCount, 0);
      },
    );
    test('failed completion after insert never repeats the insert', () async {
      final repo = start();
      remote.online = false;
      await repo.setDone(await repo.add(const TaskDraft('A')), true);
      remote.online = true;
      remote.failDone = true;
      expect((await repo.load()).single.done, isTrue);
      remote.failDone = false;
      final next = start();
      expect((await next.load()).single.done, isTrue);
      expect(remote.rows, hasLength(1));
      expect(next.pendingOutboxCount, 0);
    });
    test(
      'several offline edits and status changes use server revisions',
      () async {
        final repo = start();
        final a = await repo.add(const TaskDraft('A'));
        remote.online = false;
        final b = await repo.edit(a, const TaskDraft('B'));
        final c = await repo.edit(b, const TaskDraft('C'));
        final d = await repo.setDone(c, true);
        await repo.setDone(d, false);
        remote.online = true;
        await repo.load();
        expect(remote.rows.values.single.title, 'C');
        expect(remote.rows.values.single.done, isFalse);
        expect(repo.pendingOutboxCount, 0);
      },
    );
    test(
      'lost insert response does not create another server task on restart',
      () async {
        remote.loseInsertResponse = true;
        final local = await start().add(const TaskDraft('Ambiguous'));
        remote.loseInsertResponse = false;
        final after = start();
        await after.load();
        await start().load();
        expect(remote.rows, hasLength(1));
        expect(after.syncStates[local.id], TaskSyncState.conflict);
      },
    );
    test('offline deletes cancel new rows and supersede edits', () async {
      final repo = start();
      final a = await repo.add(const TaskDraft('A'));
      remote.online = false;
      await repo.delete(await repo.add(const TaskDraft('B')));
      expect(repo.pendingOutboxCount, 0);
      await repo.delete(await repo.edit(a, const TaskDraft('C')));
      remote.online = true;
      expect(await repo.load(), isEmpty);
      expect(remote.rows, isEmpty);
      expect(repo.pendingOutboxCount, 0);
    });
    test(
      'conflict keeps both versions and lets unrelated tasks sync',
      () async {
        final repo = start();
        final a = await repo.add(const TaskDraft('A'));
        await remote.edit(a, const TaskDraft('other device'));
        remote.online = false;
        await repo.edit(a, const TaskDraft('local'));
        await repo.add(const TaskDraft('unrelated'));
        remote.online = true;
        expect((await repo.load()).map((t) => t.title), contains('local'));
        expect(repo.syncStates[a.id], TaskSyncState.conflict);
        expect(
          remote.rows.values.map((t) => t.title),
          unorderedEquals(['other device', 'unrelated']),
        );
      },
    );
    for (final online in [true, false]) {
      test(
        'reviewed batch retains source and Undo protects edits, online=$online',
        () async {
          final repo = start();
          remote.online = online;
          final saved = await repo.addReviewed(const [
            TaskDraft('A'),
            TaskDraft('B'),
          ], CaptureSource.voice);
          await repo.edit(saved.first, const TaskDraft('C'));
          expect(await repo.undoReviewed(saved), {saved.last.id});
          remote.online = true;
          expect((await start().load()).single.title, 'C');
          expect(remote.batches, [CaptureSource.voice]);
        },
      );
    }
  });
  test(
    'Guest planner persists locally across restart with zero remote calls',
    () async {
      final store = InMemoryLocalTaskStore();
      final guest1 = LocalFirstTasks(ownerKey: guestOwnerKey, store: store);
      final saved = await guest1.add(const TaskDraft('Offline groceries'));
      expect(saved.id, startsWith('local-'));
      expect(guest1.syncStates[saved.id], TaskSyncState.localOnly);

      // Simulate process restart with new controller reading same SQLite store.
      final guest2 = LocalFirstTasks(ownerKey: guestOwnerKey, store: store);
      final loaded = await guest2.load();
      expect(loaded, hasLength(1));
      expect(loaded.first.title, 'Offline groceries');
    },
  );

  test(
    'Strict owner isolation separates Guest, Account A, and Account B',
    () async {
      final store = InMemoryLocalTaskStore();
      final guest = LocalFirstTasks(ownerKey: guestOwnerKey, store: store);
      final acctA = LocalFirstTasks(ownerKey: 'hosted:a', store: store);
      final acctB = LocalFirstTasks(ownerKey: 'hosted:b', store: store);

      await guest.add(const TaskDraft('Guest secret'));
      await acctA.add(const TaskDraft('Account A task'));

      expect((await guest.load()).map((t) => t.title), ['Guest secret']);
      expect((await acctA.load()).map((t) => t.title), ['Account A task']);
      expect(await acctB.load(), isEmpty);
    },
  );

  test('Offline create & delete stay durable, replay on reconnect, and never resurrect tombstones', () async {
    final store = InMemoryLocalTaskStore();
    final remote = _FakeRemote();
    final seed = await remote.add(const TaskDraft('Existing remote task'));
    final tasks = LocalFirstTasks(
      ownerKey: 'hosted:a',
      store: store,
      remote: remote,
    );

    // Initial online load caches remote row locally.
    expect((await tasks.load()).map((t) => t.title), ['Existing remote task']);

    // Go offline: add a new task + delete the existing remote row.
    remote.online = false;
    final offlineTask = await tasks.add(const TaskDraft('Created on airplane'));
    await tasks.delete(seed);
    expect(tasks.pendingOutboxCount, 2);

    // Reconnect: even if remote still has `seed` before delete completes, tombstone blocks resurrection!
    remote.online = true;
    final synced = await tasks.load();
    expect(synced.map((t) => t.title), ['Created on airplane']);
    expect(remote.rows.values.map((t) => t.title), ['Created on airplane']);
    expect(tasks.pendingOutboxCount, 0);
    expect(offlineTask.title, 'Created on airplane');
  });

  test('Guest -> Account import is explicit and leaves unselected guest tasks untouched', () async {
    final store = InMemoryLocalTaskStore();
    final guest = LocalFirstTasks(ownerKey: guestOwnerKey, store: store);
    final remote = _FakeRemote();
    final account = LocalFirstTasks(
      ownerKey: 'hosted:u1',
      store: store,
      remote: remote,
    );

    final keep = await guest.add(const TaskDraft('Keep on device'));
    final move = await guest.add(const TaskDraft('Move to account'));

    final count = await importGuestTasksToAccount(
      store: store,
      target: account,
      selected: [move],
    );
    expect(count, 1);
    expect((await guest.load()).map((t) => t.title), [keep.title]);
    expect((await account.load()).map((t) => t.title), [move.title]);
  });
}
