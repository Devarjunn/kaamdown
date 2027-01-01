import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/ask/ask_client.dart';
import 'package:kaamdown/features/ask/reply_review.dart';
import 'package:kaamdown/features/ask/router/local_router.dart';
import 'package:kaamdown/features/ask/router/router_models.dart';
import 'package:kaamdown/features/capture/review_note.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/tasks/local_task_store.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/tasks/quick_create_sheet.dart';
import 'package:kaamdown/features/tasks/task_review.dart';
import 'package:material_ui/material_ui.dart';

import 'test_settle.dart';

void main() {
  const date = '2026-12-31';
  const flowers = AiDraftTask(
    draftId: 'a',
    title: 'Buy flowers',
    dateExpression: 'today',
    time: '08:00',
  );
  const copy = AiDraftTask(
    draftId: 'b',
    title: ' buy   FLOWERS ',
    dateExpression: date,
    time: '08:00',
  );
  AiReply review(
    String now, {
    String text = 'Buy flowers today at 8',
    AiDraftTask second = copy,
    String language = 'English',
  }) => reviewAssistantReply(
    AiReply(message: 'दो कार्य बनाए गए हैं।', tasks: [flowers, second]),
    text: text,
    intent: 'extract',
    language: language,
    localTime: now,
    localDate: date,
  );

  test(
    'Duplicate model cards collapse before reviewing the clock and wording',
    () {
      final early = review('00:20', language: 'Hindi');
      expect(early.message, reviewMessage('Hindi'));
      final card = early.tasks.single;
      expect(card.draftId, 'a');
      expect(card.time, isNull);
      expect(card.clarifications.single.options, ['08:00', '20:00']);
      expect(review('08:00').tasks.single.time, '20:00');
      expect(review('20:00').tasks, isEmpty);
      expect(review('23:59').tasks, isEmpty);
      expect(
        review('00:20', language: 'Bengali').message,
        reviewMessage('Bengali'),
      );
    },
  );

  test('Explicit repeats and meaningful differences survive review', () {
    expect(review('00:20', text: 'Add this twice').tasks, hasLength(2));
    for (final other in [
      copy.copyWith(notes: 'For home'),
      copy.copyWith(dateExpression: 'tomorrow'),
      copy.copyWith(time: '20:00'),
      copy.copyWith(reminderType: 'alarm'),
      copy.copyWith(
        clarifications: const [
          AiClarification(field: 'time', question: 'When?', inputType: 'text'),
        ],
      ),
    ]) {
      expect(review('00:20', second: other).tasks, hasLength(2));
    }
  });

  test('No alarm wins over a provider guess without losing the deadline', () {
    final reply = reviewAssistantReply(
      AiReply(
        message: 'Review',
        tasks: [flowers.copyWith(reminderType: 'alarm')],
      ),
      text: 'Buy flowers today at 8 am. No alarm.',
      intent: 'extract',
      language: 'English',
    );
    expect(reply.tasks.single.reminderType, isNull);
    expect(reply.tasks.single.time, '08:00');
  });

  RouterDecision route(String text, [List<RouterTask> tasks = const []]) =>
      routeTurn(
        RouterInput(
          text: text,
          localDate: date,
          localTime: '13:30',
          tasks: tasks,
        ),
      );

  test(
    'A move must match its source and must never offer a completion picker',
    () {
      const task = RouterTask(
        id: 'a',
        title: 'Buy chocolate',
        day: date,
        time: '22:00',
        reminder: RouterReminder.alarm,
      );
      const untimed = RouterTask(id: 'b', title: 'Buy chocolate', day: date);
      for (final phrase in [
        'from 7pm',
        'from 19:00',
        'from tomorrow at 10pm',
        'from nonsense',
      ]) {
        final result = route('Shift Buy chocolate $phrase to today at 11pm', [
          task,
        ]);
        expect(result.proposal, isNull, reason: phrase);
        expect(result.draft, isNull);
        expect(result.candidateIds, isEmpty);
      }
      final valid = route('Shift Buy chocolate from 10pm to 11pm', [
        task,
        untimed,
      ]);
      expect(valid.proposal?.taskId, 'a');
      expect(valid.proposal?.preservedReminder, RouterReminder.alarm);
      expect(valid.proposal?.set['time'], '23:00');
    },
  );

  test('Negative instructions, multiple schedules and New Year', () {
    expect(
      route('Do not modify Buy chocolate please.').route,
      RouterRouteKind.localRead,
    );
    expect(
      route('Buy apples today at 6pm. No alarm.').draft?.reminder,
      RouterReminder.none,
    );
    final pack = route(
      'Pack the cello at 1 PM on the first day of the new year. No alarm.',
    ).draft!;
    expect(pack.day, '2027-01-01');
    expect(pack.time, '13:00');
    expect(pack.reminder, RouterReminder.none);
    for (final message in [
      'Buy apples tomorrow at 9am. Also file the bill today at 6pm, no reminder.',
      'कल सुबह ९ बजे डाकघर जाना है. आज शाम ६ बजे पौधों को पानी देना है',
      'நாளை காலை 9 மணிக்கு அஞ்சலகம் செல்ல வேண்டும். இன்று மாலை 6 மணிக்கு செடிகளுக்கு தண்ணீர் ஊற்ற வேண்டும்',
    ]) {
      final result = route(message);
      expect(result.aiRequest?.operation, RouterAiOperation.extract);
      expect(result.draft, isNull);
    }
    expect(
      route('இன்று மாலை 6 மணிக்கு செடிகளுக்கு தண்ணீர் ஊற்ற வேண்டும்')
          .draft
          ?.time,
      '18:00',
    );
  });

  final at = DateTime(2032, 1, 1, 10);
  final draft = TaskDraft('Water plants', instant: at);
  final config = ReminderConfig(at: at);
  PersonalTask row(String id, TaskDraft d, {bool done = false}) =>
      PersonalTask(id, 'v1', d, createdAt: at, done: done);
  test(
    'Compare dates, notes, alert mode, offset, vibration, snooze and sound',
    () {
      Object key(TaskDraft d, ReminderConfig? c) =>
          taskDetailsKey((draft: d, reminder: c));
      final expected = key(draft, config);
      expect(
        key(TaskDraft(' water  PLANTS ', instant: at.toUtc()), config),
        expected,
      );
      for (final c in [
        null,
        config.copyWith(at: at.subtract(const Duration(minutes: 10))),
        config.copyWith(mode: ReminderAlertType.alarm),
        config.copyWith(vibrate: false),
        config.copyWith(snoozeMinutes: 10),
        config.copyWith(soundUri: 'alternate'),
      ]) {
        expect(key(draft, c), isNot(expected));
      }
      expect(
        key(TaskDraft(draft.title, instant: at, notes: 'Outside'), config),
        isNot(expected),
      );
      expect(
        key(TaskDraft(draft.title, date: calendarDay(at)), null),
        isNot(key(draft, null)),
      );
    },
  );

  test(
    'A reordered capture consumes unreminded twins before assigning alerts',
    () {
      ReviewDraft card(bool remind) => ReviewDraft(
        draft.title,
        day: calendarDay(at),
        time: TimeOfDay.fromDateTime(at),
        remind: remind,
      );
      final saved = ReviewedSave(
        ReviewNote(CaptureSource.text, '', [
          card(false),
          const ReviewDraft('Mail'),
          card(true),
        ]),
        [
          row('mail', const TaskDraft('Mail')),
          row('first', draft),
          row('second', draft),
        ],
      );
      expect(saved.reminders.single.id, 'second');
    },
  );

  testWidgets(
    'Quick add keeps the draft on Go back and requires explicit consent for another copy',
    (tester) async {
      final store = LocalFirstTasks(
        ownerKey: 'test',
        store: InMemoryLocalTaskStore(),
      );
      final today = calendarDay(DateTime.now());
      final original = await store.add(TaskDraft('Water plants', date: today));
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showQuickCreateSheet(
                  context,
                  tasks: store,
                  initialDay: today,
                  checks: TaskReview(() => [original], null),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder button) async {
        await tester.tap(button);
        await settleFrames(tester);
      }

      await tap(find.text('Open'));
      await tester.enterText(
        find.byKey(const ValueKey('quick_create_title')),
        'Water   PLANTS',
      );
      final save = find.byKey(const ValueKey('quick_create_save'));
      await tap(save);
      await tap(find.text('Go back'));
      expect(await store.load(), hasLength(1));
      expect(find.text('Water   PLANTS'), findsOneWidget);
      await tap(save);
      await tap(find.text('Save another'));
      expect(await store.load(), hasLength(2));
    },
  );

  testWidgets(
    'Ignore completed tasks and the edited row. Recheck changes during a dialog',
    (tester) async {
      final tasks = [row('done', draft, done: true), row('self', draft)];
      final checks = TaskReview(() => tasks, null);
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      final entry = (draft: draft, reminder: null);
      expect(await checks.approve(context, [entry], excludeId: 'self'), isTrue);
      final pending = checks.approve(context, [entry]);
      await tester.pumpAndSettle();
      tasks.removeLast();
      await tester.tap(find.text('Save another'));
      await tester.pumpAndSettle();
      expect(await pending, isFalse);
      final repeated = checks.approve(context, [entry, entry]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(await repeated, isFalse);
    },
  );
}
