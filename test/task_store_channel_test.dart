import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/features/tasks/local_task_store.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kaamdown/local_db');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const store = SqliteLocalTaskStore();
  const owner = 'hosted:isolated';
  final when = DateTime.utc(2027, 1, 1, 0, 12, 43, 75);
  const op = OutboxOp(
    opId: 'op',
    taskId: 'fixture',
    opKind: 'setDone',
    payloadJson: '{}',
    expectedUpdatedAt: 'version',
    createdAtMs: 123456,
    attempts: 2,
  );
  final row = LocalTaskRecord(
    task: PersonalTask(
      'fixture',
      'version',
      TaskDraft('বাংলা 📝', instant: when, notes: 'اردو'),
      createdAt: when,
      done: true,
      completedAt: when,
    ),
    syncState: TaskSyncState.pendingSync,
  );
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'Task, UTC completion, outbox and tombstones round trip over one channel',
    () async {
      final calls = <String>[];
      var payload = '';
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        final args = call.arguments as Map;
        expect(args['owner'], owner);
        switch (call.method) {
          case 'loadAll':
            return payload;
          case 'applyChanges':
            expect(args['acknowledged'], ['old']);
            payload = jsonEncode({
              'tasks': args['tasks'],
              'outbox': args['pending'],
              'tombstones': args['deleted'],
            });
            return true;
          case 'countTasks':
            return 1;
          default:
            return true;
        }
      });
      expect((await store.loadAll(owner)).tasks, isEmpty);
      await store.applyChanges(
        owner,
        rows: [row],
        deleted: ['removed'],
        pending: [op],
        acknowledged: ['old'],
      );
      expect(calls, ['loadAll', 'applyChanges']);
      final snapshot = await store.loadAll(owner);
      expect(snapshot.tasks.single.toChannelMap(), row.toChannelMap());
      expect(snapshot.outbox.single.toChannelMap(), op.toChannelMap());
      expect(snapshot.tombstones, {'removed'});
      expect(await store.countTasks(owner), 1);
      await store.upsertTask(owner, row);
      await store.enqueueOp(owner, op);
      await store.removeOp(owner, 'op');
      await store.replaceOwnerTasks(owner, [row]);
      await store.deleteTask(owner, 'fixture', 123456);
      await store.clearOwner(owner);
      expect(calls.skip(4), [
        'upsertTask',
        'enqueueOp',
        'removeOp',
        'replaceOwnerTasks',
        'deleteTask',
        'clearOwner',
      ]);
    },
  );

  test('Legacy records with no completion date do not invent a completion', () {
    final old = row.toChannelMap()
      ..remove('completed_at_utc')
      ..remove('sync_state');
    final legacy = LocalTaskRecord.fromMap(old);
    expect(legacy.syncState, TaskSyncState.localOnly);
    expect(legacy.task.completedAt, isNull);
    final pending = OutboxOp.fromMap(
      op.toChannelMap()
        ..remove('attempts')
        ..remove('created_at_ms'),
    );
    expect(pending.attempts, 0);
    expect(pending.createdAtMs, 0);
  });

  test(
    'Storage error fails the save, leaves no success state, then permits retry',
    () async {
      var failed = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (failed) throw PlatformException(code: 'db_error');
        return true;
      });
      final repo = LocalFirstTasks(ownerKey: guestOwnerKey, store: store);
      await expectLater(
        repo.add(const TaskDraft('First')),
        throwsA(isA<PlatformException>()),
      );
      expect(repo.syncStates, isEmpty);
      failed = false;
      expect((await repo.add(const TaskDraft('Second'))).title, 'Second');
      expect(repo.syncStates, hasLength(1));
    },
  );

  test(
    'Owner clear is scoped and preserves another account’s queued operations',
    () async {
      final db = InMemoryLocalTaskStore();
      for (final key in [owner, guestOwnerKey]) {
        await db.upsertTask(key, row);
        await db.enqueueOp(key, op);
        expect(await db.countTasks(key), 1);
      }
      await db.clearOwner(owner);
      expect(await db.countTasks(owner), 0);
      expect((await db.loadAll(guestOwnerKey)).outbox.single, op);
      await db.removeOp(guestOwnerKey, 'op');
      expect((await db.loadAll(guestOwnerKey)).outbox, isEmpty);
      expect(await db.countTasks(guestOwnerKey), 1);
    },
  );
}
