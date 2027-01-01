import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kaamdown/app/local_planner.dart';
import 'package:kaamdown/features/tasks/hosted_tasks.dart';
import 'package:kaamdown/features/tasks/local_task_store.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:supabase/supabase.dart';

// Opt in only on a disposable local stack. No admin key or hosted URL.
void main() {
  const enabled = bool.fromEnvironment('RUN_LOCAL_SUPABASE_TEST');
  const key = String.fromEnvironment('LOCAL_SUPABASE_PUBLISHABLE_KEY');

  Future<void> withClient(Future<void> Function(SupabaseClient) run) async {
    final transport = LoopbackClient.forReview(http.Client());
    final client = openLocalSupabase(key, transport);
    try {
      await run(client);
    } finally {
      await client.dispose();
      transport.close();
    }
  }

  test(
    'Local persistence, creation time, reviewed capture and account switch',
    () async {
      final random = Random.secure();
      String suffix() =>
          List.generate(4, (_) => random.nextInt(1 << 30)).join();
      final email = 'planner-${suffix()}@example.com';
      final password = 'Test!${suffix()}';
      final day = calendarDay(DateTime.now());
      late String id;
      late DateTime createdAt;
      await withClient((client) async {
        final result = await client.auth.signUp(
          email: email,
          password: password,
        );
        final store = SupabaseTasks(client, result.session!.user.id);
        final saved = await store.add(
          TaskDraft('Pack lunch', notes: 'Bring fruit', date: day),
        );
        id = saved.id;
        createdAt = saved.createdAt;
      });

      await withClient((client) async {
        expect(client.auth.currentUser, isNull);
        final result = await client.auth.signInWithPassword(
          email: email,
          password: password,
        );
        final first = SupabaseTasks(client, result.session!.user.id);
        final restored = (await first.load()).single;
        expect(restored.id, id);
        expect(restored.createdAt, createdAt);
        expect(restored.day, day);
        expect(restored.title, 'Pack lunch');
        expect(restored.notes, 'Bring fruit');
        final instant = DateTime.utc(2027, 1, 5, 0, 30);
        final timed = await first.edit(
          restored,
          TaskDraft('Pack bag', instant: instant),
        );
        expect(timed.draft.instant, instant);
        expect(timed.draft.date, isNull);
        await expectLater(
          first.setDone(restored, true),
          throwsA(isA<PostgrestException>()),
        );
        final done = await first.setDone(timed, true);
        expect(done.done, isTrue);
        expect(done.createdAt, createdAt);
        final reopened = await first.setDone(done, false);
        expect(reopened.done, isFalse);
        expect(reopened.createdAt, createdAt);
        final undated = await first.edit(reopened, const TaskDraft('Pack bag'));
        expect(undated.day, isNull);
        final original = await first.edit(undated, restored.draft);
        expect(original.day, day);
        final extra = await first.add(const TaskDraft('Disposable'));
        await first.delete(extra);
        expect((await first.load()).single.id, id);
        final batch = await first.addReviewed([
          TaskDraft('Review A', date: day),
          const TaskDraft('Review B'),
        ], CaptureSource.text);
        final sources = await client
            .from('tasks')
            .select('source')
            .inFilter('id', batch.map((task) => task.id).toList());
        expect(sources.map((row) => row['source']), ['text', 'text']);
        final changed = await first.setDone(batch.first, true);
        expect(await first.undoReviewed(batch), {batch.last.id});
        final voice = await first.addReviewed(const [
          TaskDraft('Review C'),
        ], CaptureSource.voice);
        final row = await client
            .from('tasks')
            .select('source')
            .eq('id', voice.single.id)
            .single();
        expect(row['source'], 'voice');
        expect(await first.undoReviewed(voice), {voice.single.id});
        expect(
          (await first.load()).map((task) => task.id),
          unorderedEquals([id, changed.id]),
        );
        // Use the production signed-in adapter, including its session guard.
        final owner = result.session!.user.id;
        final local = InMemoryLocalTaskStore();
        var connected = false;
        LocalFirstTasks planner() => LocalFirstTasks(
          ownerKey: owner,
          store: local,
          remote: HostedTasks(client, owner, () => connected),
        );
        final offline = planner();
        final pending = await offline.addReviewed(const [
          TaskDraft('Voice A'),
          TaskDraft('Voice B'),
        ], CaptureSource.voice);
        final revised = await offline.edit(
          pending.first,
          const TaskDraft('Voice A revised'),
        );
        await offline.setDone(
          revised,
          true,
          completedAt: DateTime.utc(2026, 1, 5),
        );
        connected = true;
        final resumed = planner();
        final synced = await resumed.load();
        expect(resumed.pendingOutboxCount, 0);
        expect(synced, hasLength(4));
        final completed = synced.singleWhere(
          (t) => t.title == 'Voice A revised',
        );
        expect(completed.completedAt, DateTime.utc(2026, 1, 5));
        expect(
          (await client
              .from('tasks')
              .select('source')
              .eq('id', completed.id)
              .single())['source'],
          'voice',
        );
        final stale = await resumed.add(const TaskDraft('Conflict'));
        await first.edit(stale, const TaskDraft('Second device'));
        await resumed.edit(stale, const TaskDraft('Local changes'));
        await resumed.load();
        expect(resumed.syncStates[stale.id], TaskSyncState.conflict);
        expect(
          (await first.load()).singleWhere((t) => t.id == stale.id).title,
          'Second device',
        );
        final many = await first.addReviewed(
          List.generate(205, (i) => TaskDraft('Page $i')),
          CaptureSource.text,
        );
        final pages = await first.load();
        expect(pages.map((t) => t.id).toSet(), hasLength(210));
        expect(await first.undoReviewed(many), hasLength(205));
        await client.auth.signOut();
        final other = await client.auth.signUp(
          email: 'planner-${suffix()}@example.com',
          password: 'Test!${suffix()}',
        );
        await expectLater(first.load(), throwsStateError);
        final second = SupabaseTasks(client, other.session!.user.id);
        expect(await second.load(), isEmpty);
      });
    },
    skip: enabled
        ? false
        : 'Requires an explicitly selected disposable local Supabase stack.',
  );
}
