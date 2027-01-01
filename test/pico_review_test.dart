import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/features/ask/ask_client.dart';
import 'package:kaamdown/features/ask/ask_page.dart';
import 'package:kaamdown/features/ask/reply_review.dart';
import 'package:kaamdown/features/ask/router/intent_guard.dart';
import 'package:kaamdown/features/ask/router/local_router.dart';
import 'package:kaamdown/features/ask/router/router_models.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/tasks/local_task_store.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:material_ui/material_ui.dart';

import 'test_settle.dart';

void main() {
  final prompts = (jsonDecode(
    File('test/fixtures/pico_conversations.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();
  final recording = jsonDecode(
    File('test/fixtures/pico_v8_synthetic.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final recordedCases = recording['cases'] as Map<String, dynamic>;
  test('old gateway cannot report an unconfirmed save or expose task refs', () {
    final original = AiReply.fromJson(recordedCases['P3']['reply']);
    final safe = reviewAssistantReply(
      original,
      text: prompts[2]['text'],
      intent: 'assistant',
      language: 'Bengali',
    );
    expect(safe.message, reviewMessage('Bengali'));
    for (final q in [
      'Can you delete Buy milk?',
      'What do I have scheduled?',
      'दूध खरीदने का काम हटा दो।',
    ]) {
      final reviewed = reviewAssistantReply(
        const AiReply(
          message: 'I have added it.',
          tasks: [AiDraftTask(draftId: 'a', title: 'Buy milk')],
          proposals: [AiProposal(taskRef: 't1', action: 'complete')],
        ),
        text: q,
        intent: 'assistant',
        language: 'English',
      );
      expect(reviewed.tasks, isEmpty);
      expect(reviewed.proposals, isEmpty);
      expect(reviewed.message, isNot(contains('added it')));
    }
  });
  test(
    'clock reply requires a unique match and keeps the other cards intact',
    () {
      const choices = [
        AiClarification(
          field: 'time',
          question: 'When?',
          inputType: 'single_choice',
          options: ['07:00', '19:00'],
        ),
      ];
      const drafts = [
        AiDraftTask(
          draftId: 'a',
          title: 'Call dentist',
          dateExpression: 'tomorrow',
          clarifications: choices,
        ),
        AiDraftTask(
          draftId: 'b',
          title: 'Call tutor',
          dateExpression: 'today',
          clarifications: choices,
        ),
      ];
      expect(resolveTimeAnswer(drafts, '7 pm'), isNull);
      expect(resolveTimeAnswer(drafts, 'Cancel dentist at 7 pm'), isNull);
      expect(
        resolveTimeAnswer(drafts, 'Call dentist 7 pm and tutor 9 pm'),
        isNull,
      );
      final revised = resolveTimeAnswer(drafts, 'Dentist 7 pm')!;
      expect(revised.first.time, '19:00');
      expect(revised.first.dateExpression, 'tomorrow');
      expect(revised.last, same(drafts.last));
    },
  );
  test(
    'completion date and relative reminders use the current local calendar',
    () {
      RouterDecision ask(String text) => routeTurn(
        RouterInput(
          text: text,
          localDate: '2026-12-31',
          localTime: '23:45',
          tasks: const [
            RouterTask(
              id: 'x',
              title: 'Submit',
              day: '2026-12-30',
              done: true,
              completedDay: '2026-12-31',
            ),
            RouterTask(
              id: 'y',
              title: 'Read',
              day: '2026-12-31',
              done: true,
              completedDay: '2026-12-30',
            ),
          ],
        ),
      );
      expect(ask('What did I finish today?').resultIds, ['x']);
      final relative = ask('Call Dad in 45 minutes').draft!;
      expect(relative.day, '2027-01-01');
      expect(relative.time, '00:30');
      expect(ask('Buy milk on 2027-02-29').reason, 'INVALID_DATE');
      expect(ask('Call Mom on February 30').reason, 'INVALID_DATE');
      expect(ask('Call Mom on February 29, 2027').reason, 'INVALID_DATE');
      expect(ask('Call Mom on February 29, 2028').reason, 'COMPLEX_DATE');
      expect(ask('Move Read to April 31st at 8 pm').reason, 'INVALID_DATE');
      expect(ask('Buy milk on 2028-02-29').draft?.day, '2028-02-29');
      expect(ask('നാളെ രാവിലെ ഒൻപതിന് പാൽ വാങ്ങണം.').draft?.time, '09:00');
      expect(
        ask('ನಾಳೆ ಬೆಳಿಗ್ಗೆ ಎಂಟು ಗಂಟೆಗೆ ಕರೆ ಮಾಡಬೇಕು.').draft?.time,
        '08:00',
      );
    },
  );
  // Keep recorded context for local turns. Only turns that still need a model
  // receive a simulated HTTP reply, with no network access.
  for (final scenario in [
    for (final q in prompts.where((q) => q['id'] != 'P2'))
      (id: q['id'] as String, mode: 'simulation'),
    for (final id in recordedCases.keys) (id: id, mode: 'replay'),
    (id: 'P5', mode: 'replay cancel'),
  ]) {
    final id = scenario.id;
    final q = prompts.singleWhere((item) => item['id'] == id);
    final capture = scenario.mode == 'simulation'
        ? null
        : recordedCases[id] as Map<String, dynamic>;
    testWidgets('Ask ${scenario.mode} $id · ${q["language"]}', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = LocalFirstTasks(
        ownerKey: 'synthetic',
        store: InMemoryLocalTaskStore(),
      );
      final current = calendarDay(DateTime.now());
      final next = tomorrow(current);
      final tasks = <PersonalTask>[];
      if (capture == null) {
        for (final title in ['Gym', 'Dentist', 'Buy milk']) {
          tasks.add(await store.add(TaskDraft(title, date: next)));
        }
      } else {
        // Rebase the synthetic calendar so "tomorrow" continues to be tomorrow.
        for (final row in capture['tasks'] as List) {
          final offset = DateTime.parse('${row["due_date"]}T00:00Z')
              .difference(DateTime.parse('${recording["local_date"]}T00:00Z'))
              .inDays;
          final day = calendarDay(
            DateTime.parse('${current}T00:00Z').add(Duration(days: offset)),
          );
          final time = row['due_time'];
          final task = await store.add(
            TaskDraft(
              row['title'],
              date: time == null ? day : null,
              instant: time == null ? null : DateTime.parse('${day}T$time'),
            ),
          );
          tasks.add(
            row['done'] == true ? await store.setDone(task, true) : task,
          );
        }
      }
      final profile = DeviceProfile('synthetic')
        ..aiContextConsent = true
        ..spokenLocale = q['locale']
        ..language = q['language'];
      addTearDown(profile.dispose);
      final sent = <Map<String, dynamic>>[];
      final client = AskClient(
        accessToken: () => 'fixture',
        publishableKey: 'sb_publishable_test',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/availability')) {
            return http.Response(
              '{"available":true,"time_zone":"Asia/Kolkata","groq_ready":true}',
              200,
            );
          }
          if (req.url.path.endsWith('/consent')) {
            return http.Response('{"ok":true}', 200);
          }
          final payload =
              jsonDecode(utf8.decode(req.bodyBytes)) as Map<String, dynamic>;
          sent.add(payload);
          final reply =
              capture?['reply'] ??
              <String, dynamic>{
                'message': 'Review simulation $id',
                if (id == 'P1')
                  'tasks': [
                    {
                      'draft_id': 'a',
                      'title': 'असाइनमेंट जमा करना',
                      'date_expression': 'tomorrow',
                      'time': '09:00',
                      'reminder_type': 'alarm',
                    },
                    {
                      'draft_id': 'b',
                      'title': 'दूध खरीदना',
                      'date_expression': 'tomorrow',
                    },
                  ],
                if (id == 'P3')
                  'tasks': [
                    {
                      'draft_id': 'a',
                      'title': 'ডাক্তারকে ফোন',
                      'date_expression': 'tomorrow',
                      'time': '19:00',
                    },
                    {
                      'draft_id': 'b',
                      'title': 'বই ফেরত',
                      'date_expression': 'tomorrow',
                      'time': '16:00',
                    },
                  ],
                if (id == 'P5')
                  'proposals': [
                    {
                      'task_ref': (payload['tasks'] as List).firstWhere(
                        (row) => row['title'] == 'Gym',
                      )['ref'],
                      'change': {
                        'action': 'reschedule',
                        'date_expression': 'tomorrow',
                        'time': '18:00',
                      },
                    },
                  ],
              };
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reply': reply,
                'availability': {'available': true},
                'provider': 'groq',
                'fallback_used': false,
              }),
            ),
            200,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: Scaffold(
              body: AskPage(client: client, tasks: store, currentTasks: tasks),
            ),
          ),
        ),
      );
      await settleFrames(tester);
      Future<void> send(String text) async {
        await tester.enterText(find.byType(TextField), text);
        await tester.tap(find.byKey(const ValueKey('ask_send_button')));
        await settleFrames(tester);
      }

      if (id == 'P3') {
        // Neither turn should need a model to disambiguate a pending clock.
        await send(prompts.singleWhere((q) => q['id'] == 'P2')['text']);
        expect(sent, isEmpty);
        expect(find.text('7:00 AM'), findsOneWidget);
        expect(find.text('7:00 PM'), findsOneWidget);
      }
      await send(q['text']);
      if (id == 'P6') {
        expect(sent, isEmpty);
        expect(find.text(manualRemovalMessage('Urdu')), findsOneWidget);
        expect(find.text('Confirm'), findsNothing);
        expect((await store.load()).length, tasks.length);
        return;
      }
      if (id == 'P3' || id == 'P4') {
        expect(sent, isEmpty);
      } else {
        final payload = sent.single;
        expect(payload['spoken_locale'], q['locale']);
        expect(payload['output_language'], q['language']);
        expect(payload['text'], q['text']);
        expect(payload.containsKey('tasks'), id != 'P1');
      }
      if (id == 'P1') expect(find.text(reviewMessage('Hindi')), findsOneWidget);
      if (id == 'P5' && capture != null) {
        expect(find.textContaining('மருத்துவர் சந்திப்பு'), findsOneWidget);
        expect(find.textContaining('(t2)'), findsNothing);
      }
      if (id == 'P4' && capture != null) {
        expect(find.textContaining('बिजली बिल'), findsWidgets);
        expect(find.textContaining('17:00'), findsWidgets);
        expect(find.textContaining('दवा खरीदना'), findsNothing);
        expect(find.textContaining('योग'), findsNothing);
      }
      expect(find.text('Delete'), findsNothing);
      if (id == 'P1' || id == 'P3') {
        await tester.scrollUntilVisible(
          find.text('Confirm 2 tasks'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Confirm 2 tasks'), findsOneWidget);
      } else {
        expect(find.text('Confirm 2 tasks'), findsNothing);
      }
      expect(
        find.text('Confirm change'),
        id == 'P5' ? findsOneWidget : findsNothing,
      );
      expect(
        (await store.load()).map((t) => t.updatedAt),
        unorderedEquals(tasks.map((t) => t.updatedAt)),
      );
      if (capture == null) return;
      Future<void> choose(String text, {bool up = false}) async {
        final button = find.text(text);
        await tester.scrollUntilVisible(
          button,
          up ? -120 : 120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(button);
        await settleFrames(tester);
        await tester.tap(button);
        await settleFrames(tester);
      }

      switch (id) {
        case 'P1':
          await choose('Confirm 2 tasks');
          expect(await store.load(), isEmpty);
          await choose('6:00 PM', up: true);
          await choose('Confirm 2 tasks');
          final saved = await store.load();
          expect(saved, hasLength(2));
          final study = saved.singleWhere(
            (t) => t.title == 'Submit assignment',
          );
          final milk = saved.singleWhere((t) => t.title == 'Buy milk');
          expect(study.day, next);
          expect(study.time, const TimeOfDay(hour: 9, minute: 0));
          expect(profile.configFor(study.id)?.mode, ReminderAlertType.alarm);
          expect(milk.day, next);
          expect(milk.time, const TimeOfDay(hour: 18, minute: 0));
          expect(profile.configFor(milk.id), isNull);
        case 'P3':
          expect(find.text('7:00 AM'), findsNothing);
          expect(find.text('7:00 PM'), findsOneWidget);
          expect(find.textContaining('তৈরি করা হলো'), findsNothing);
          expect(find.text('4:00 PM'), findsOneWidget);
          await choose('Confirm 2 tasks');
          final batch = await store.load();
          expect(batch, hasLength(2));
          expect(batch.every((t) => t.day == next), isTrue);
          expect(
            batch.singleWhere((t) => t.title.contains('ডাক্তার')).time?.hour,
            19,
          );
          expect(
            batch.singleWhere((t) => t.title.contains('বই')).time?.hour,
            16,
          );
        case 'P4':
          expect(find.text('Confirm 1 task'), findsNothing);
          expect(find.text('Confirm'), findsNothing);
          expect((await store.load()).where((t) => t.done).single.title, 'योग');
        case 'P5':
          final cancel = scenario.mode == 'replay cancel';
          expect(sent.single['tasks'][0]['title'], 'ஜிம்');
          await choose('Confirm');
          expect(find.text('Schedule conflict'), findsOneWidget);
          expect(
            (await store.load())
                .singleWhere((t) => t.id == tasks.first.id)
                .time
                ?.hour,
            17,
          );
          await tester.tap(find.text(cancel ? 'Go back' : 'Keep both'));
          await settleFrames(tester);
          final saved = await store.load();
          expect(saved, hasLength(2));
          final gym = saved.singleWhere((t) => t.id == tasks.first.id);
          expect(gym.day, next);
          expect(gym.time, TimeOfDay(hour: cancel ? 17 : 18, minute: 0));
          expect(
            saved.singleWhere((t) => t.id == tasks.last.id).updatedAt,
            tasks.last.updatedAt,
          );
      }
    });
  }
  testWidgets('Hindi fallback requires both title answers and keeps times', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(440, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = LocalFirstTasks(
      ownerKey: 'synthetic',
      store: InMemoryLocalTaskStore(),
    );
    final today = calendarDay(DateTime.now());
    const question =
        'Kal subah 9 baje post office jaana hai. Kal shaam 6 baje plants ko paani dena hai';
    final profile = DeviceProfile('synthetic')
      ..aiContextConsent = true
      ..spokenLocale = 'hi-IN'
      ..language = 'Hindi';
    addTearDown(profile.dispose);
    var calls = 0;
    final client = AskClient(
      accessToken: () => 'fixture',
      publishableKey: 'sb_publishable_test',
      client: MockClient((req) async {
        if (req.url.path.endsWith('/availability')) {
          return http.Response(
            '{"available":true,"time_zone":"Asia/Kolkata","groq_ready":true}',
            200,
          );
        }
        if (req.url.path.endsWith('/consent')) {
          return http.Response('{"ok":true}', 200);
        }
        calls++;
        final reply = {
          'message': reviewMessage('Hindi'),
          'tasks': [
            for (final (id, title, time) in [
              ('d1', 'Post office visit', '09:00'),
              ('d2', 'Water the plants', '18:00'),
            ])
              {
                'draft_id': id,
                'title': title,
                'date_expression': 'tomorrow',
                'time': time,
                'clarifications': [
                  {
                    'field': 'title',
                    'input_type': 'text',
                    'options': <String>[],
                    'question': 'इस काम का नाम हिंदी में क्या होना चाहिए?',
                  },
                ],
              },
          ],
        };
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'reply': reply,
              'availability': {'available': true},
              'provider': 'groq',
              'fallback_used': false,
            }),
          ),
          200,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: Scaffold(
            body: AskPage(client: client, tasks: store, currentTasks: const []),
          ),
        ),
      ),
    );
    await settleFrames(tester);
    Future<void> choose(String s) async {
      await tester.ensureVisible(find.text(s));
      await settleFrames(tester);
      await tester.tap(find.text(s));
      await settleFrames(tester);
    }

    await tester.enterText(find.byType(TextField), question);
    await tester.tap(find.byKey(const ValueKey('ask_send_button')));
    await settleFrames(tester);

    expect(calls, 1);
    expect(find.text('Edit title'), findsNWidgets(2));
    await choose('Confirm 2 tasks');
    expect(await store.load(), isEmpty);
    await tester.tap(find.text('Edit title').first);
    await settleFrames(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel'),
      ),
    );
    await settleFrames(tester);
    expect(find.text('Edit title'), findsNWidgets(2));
    for (final title in ['डाकघर जाना', 'पौधों को पानी देना']) {
      await tester.tap(find.text('Edit title').first);
      await settleFrames(tester);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        title,
      );
      await choose('Save');
      expect(await store.load(), isEmpty);
    }
    expect(find.text('Edit title'), findsNothing);
    await choose('Confirm 2 tasks');
    final rows = await store.load();
    expect(rows, hasLength(2));
    final first = rows.singleWhere((r) => r.title == 'डाकघर जाना');
    final second = rows.singleWhere((r) => r.title == 'पौधों को पानी देना');
    expect(first.day, tomorrow(today));
    expect(first.time, const TimeOfDay(hour: 9, minute: 0));
    expect(second.day, tomorrow(today));
    expect(second.time, const TimeOfDay(hour: 18, minute: 0));
    expect(calls, 1);
  });

  for (final action in [
    'confirm deletion',
    'cancel deletion',
    'decline edit',
    'complete',
    'reschedule',
    'rename',
    'spoof delete',
    'invented ref',
    'inquiry',
    'cancel drafts',
    'save drafts',
    'offline',
    'skip memory',
    'save memory',
    'context off',
    'context on',
  ]) {
    testWidgets('Ask review protects saved work · $action', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = LocalFirstTasks(
        ownerKey: 'tester',
        store: InMemoryLocalTaskStore(),
      );
      final original = await store.add(
        const TaskDraft('Buy milk', notes: 'preserve', date: '2034-01-12'),
      );
      final profile = DeviceProfile('tester')
        ..aiContextConsent = action != 'context off';
      addTearDown(profile.dispose);
      var calls = 0;
      var memories = 0;
      final memory = action.endsWith('memory');
      final conversation = action.startsWith('context');
      final sent = <Map<String, dynamic>>[];
      final delete = action.endsWith('deletion');
      final draft = action.endsWith('drafts');
      final change = switch (action) {
        'spoof delete' => {'action': 'delete'},
        'rename' => {'action': 'edit', 'title': 'Buy milk and eggs'},
        'reschedule' => {
          'action': 'reschedule',
          'date_expression': '2034-02-11',
          'time': '17:30',
        },
        _ => {'action': 'complete'},
      };
      final client = AskClient(
        accessToken: () => 'fixture',
        publishableKey: 'sb_publishable_test',
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/availability') || path.endsWith('/usage')) {
            return http.Response(
              '{"available":true,"time_zone":"Asia/Kolkata","groq_ready":true}',
              200,
            );
          }
          if (path.endsWith('/consent')) {
            return http.Response('{"ok":true}', 200);
          }
          if (path.endsWith('/memory')) {
            memories++;
            expect(jsonDecode(req.body), {
              'kind': 'preference',
              'fact': 'I prefer morning calls.',
            });
            return http.Response('{}', 201);
          }
          calls++;
          sent.add(jsonDecode(req.body) as Map<String, dynamic>);
          if (action == 'offline') return http.Response('{}', 503);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reply': {
                  'message': 'Synthetic review',
                  if (draft)
                    'tasks': [
                      {'draft_id': 'd1', 'title': 'কিতাব ফেরত'},
                      {'draft_id': 'd2', 'title': 'Call home'},
                    ],
                  if (memory)
                    'memory_suggestions': [
                      {'kind': 'preference', 'fact': 'I prefer morning calls.'},
                    ],
                  if (!draft && !memory && !conversation && action != 'inquiry')
                    'proposals': [
                      {
                        'task_ref': action == 'invented ref' ? 't2' : 't1',
                        'change': change,
                      },
                    ],
                },
                'availability': {
                  'available': true,
                  'time_zone': 'Asia/Kolkata',
                },
                'provider': 'groq',
                'fallback_used': false,
              }),
            ),
            200,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: Scaffold(
              body: AskPage(
                client: client,
                tasks: store,
                currentTasks: [original],
              ),
            ),
          ),
        ),
      );
      await settleFrames(tester);
      final question = memory
          ? 'I prefer morning calls.'
          : conversation
          ? 'Feeling overwhelmed.'
          : delete
          ? 'Delete task Buy milk'
          : draft
          ? 'Call home\nReturn the book'
          : switch (action) {
              'inquiry' => 'Could you summarize what is still pending?',
              'spoof delete' => 'Can you delete Buy milk?',
              'reschedule' =>
                'Could you move the milk errand to a different time?',
              'rename' => 'Could you change the name of the milk errand?',
              _ => 'Could you check off the dairy errand for me?',
            };
      await tester.enterText(find.byType(TextField), question);
      await tester.tap(find.byKey(const ValueKey('ask_send_button')));
      await settleFrames(tester);
      expect(calls, delete || action == 'spoof delete' ? 0 : 1);
      expect((await store.load()).single.updatedAt, original.updatedAt);
      Future<void> tap(String label) async {
        final button = find.text(label);
        await tester.scrollUntilVisible(
          button,
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settleFrames(tester);
      }

      if (memory) {
        expect(memories, 0);
        await tap(action == 'save memory' ? 'Save' : 'Skip');
        expect(memories, action == 'save memory' ? 1 : 0);
        expect(find.text('Save to memory (preference)?'), findsNothing);
      } else if (conversation) {
        await tester.enterText(find.byType(TextField), 'Maybe later.');
        await tester.tap(find.byKey(const ValueKey('ask_send_button')));
        await settleFrames(tester);
        expect(sent, hasLength(2));
        final last = sent.last;
        expect(last['tasks'], hasLength(action == 'context on' ? 1 : 0));
        expect(last['recent_turns'], hasLength(action == 'context on' ? 2 : 0));
        expect(jsonEncode(last), isNot(contains('preserve')));
        expect(jsonEncode(last), isNot(contains(original.id)));
        if (action == 'context on') {
          expect(last['recent_turns'][0]['text'], question);
          expect(last['recent_turns'][1]['text'], 'Synthetic review');
        }
      } else if (action == 'confirm deletion') {
        await tap('Delete');
        expect(await store.load(), isEmpty);
        return;
      } else if (action.startsWith('cancel') || action == 'decline edit') {
        await tap('Cancel');
      } else if (action == 'save drafts') {
        await tap('Confirm 2 tasks');
        expect(
          (await store.load()).map((t) => t.title),
          unorderedEquals(['Buy milk', 'কিতাব ফেরত', 'Call home']),
        );
        return;
      } else if (['complete', 'rename', 'reschedule'].contains(action)) {
        await tap('Confirm');
        final changed = (await store.load()).single;
        expect(changed.id, original.id);
        expect(changed.notes, 'preserve');
        expect(changed.done, action == 'complete');
        expect(
          changed.day,
          action == 'reschedule' ? '2034-02-11' : '2034-01-12',
        );
        expect(
          changed.title,
          action == 'rename' ? 'Buy milk and eggs' : 'Buy milk',
        );
        if (action == 'reschedule') {
          expect(changed.time, const TimeOfDay(hour: 17, minute: 30));
        }
        return;
      } else if (action == 'offline') {
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller?.text,
          question,
        );
      } else {
        expect(
          find.text(
            action == 'spoof delete'
                ? manualRemovalMessage('English')
                : 'Synthetic review',
          ),
          findsOneWidget,
        );
        expect(find.text('Confirm'), findsNothing);
        expect(find.text('Delete'), findsNothing);
      }
      expect((await store.load()).single.updatedAt, original.updatedAt);
    });
  }
}
