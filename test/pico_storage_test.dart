// Opt-in only. LoopbackClient.forReview rejects non-local destinations.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kaamdown/app/local_planner.dart';
import 'package:kaamdown/features/ask/ask_client.dart';
import 'package:kaamdown/features/ask/router/local_router.dart';
import 'package:kaamdown/features/ask/router/router_models.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:supabase/supabase.dart';

void main() {
  const key = String.fromEnvironment('LOCAL_SUPABASE_PUBLISHABLE_KEY');
  const enabled = bool.fromEnvironment('RUN_LOCAL_SUPABASE_TEST');
  test(
    'Reviewed conversations persist only confirmed personal changes',
    () async {
      final transport = LoopbackClient.forReview(http.Client());
      final client = openLocalSupabase(key, transport);
      addTearDown(() async {
        await client.dispose();
        transport.close();
      });
      final random = Random.secure();
      String suffix() =>
          List.generate(4, (_) => random.nextInt(1 << 30)).join();
      final login = await client.auth.signUp(
        email: 'planner-${suffix()}@example.com',
        password: 'Test!${suffix()}',
      );
      final store = SupabaseTasks(client, login.session!.user.id);
      final control = await store.add(
        const TaskDraft('Keep unchanged', date: '2030-09-05'),
      );
      var reads = 0;
      Future<List<PersonalTask>> snapshot(int size) async {
        final rows = await store.load();
        expect(rows, hasLength(size));
        expect(
          rows.singleWhere((t) => t.id == control.id).updatedAt,
          control.updatedAt,
        );
        reads++;
        return rows.where((t) => t.id != control.id).toList();
      }

      for (final (i, title) in [
        'Buy milk',
        'किताब लौटाना',
        'ওষুধ কেনা',
        'பால் வாங்கவும்',
        'دودھ خریدنا',
      ].indexed) {
        final parsed = AiReply.fromJson({
          'message': 'Review',
          'tasks': [
            {
              'draft_id': 'q$i',
              'title': title,
              'notes': 'keep',
              'date_expression': '2030-10-01',
            },
          ],
        });
        final draft = parsed.tasks.single;
        await snapshot(1);
        final saved = (await store.addReviewed([
          TaskDraft(
            draft.title,
            notes: draft.notes,
            date: draft.dateExpression,
          ),
        ], CaptureSource.text)).single;
        final original = (await snapshot(2)).single;
        expect(original.id, saved.id);
        expect(original.day, '2030-10-01');
        expect(original.title, title);
        RouterDecision ask(String text) => routeTurn(
          RouterInput(
            text: text,
            localDate: '2030-10-01',
            localTime: '09:00',
            tasks: [RouterTask(id: saved.id, title: title, day: original.day)],
          ),
        );
        expect(ask('Show my tasks today').resultIds, [saved.id]);
        expect((await snapshot(2)).single.updatedAt, saved.updatedAt);
        final instant = DateTime.utc(2030, 10, 2, 10, i);
        final moved = await store.edit(
          saved,
          TaskDraft(title, notes: saved.notes, instant: instant),
        );
        final rescheduled = (await snapshot(2)).single;
        expect(rescheduled.draft.instant, instant);
        expect(rescheduled.notes, 'keep');
        expect(rescheduled.createdAt, saved.createdAt);
        await expectLater(
          store.delete(saved),
          throwsA(isA<PostgrestException>()),
        );
        expect((await snapshot(2)).single.updatedAt, moved.updatedAt);
        final finished = await store.setDone(moved, true);
        final completed = (await snapshot(2)).single;
        expect(completed.done, isTrue);
        expect(completed.completedAt, isNotNull);
        final reopened = await store.setDone(finished, false);
        final active = (await snapshot(2)).single;
        expect(active.completedAt, isNull);
        expect(active.done, isFalse);
        expect(active.draft.instant, instant);
        await store.delete(reopened);
        await snapshot(1);
      }
      expect(reads, 40);
    },
    skip: !enabled,
  );
}
