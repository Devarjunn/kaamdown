import 'test_channels.dart';
import 'test_settle.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/app/kaamdown_app.dart';
import 'package:kaamdown/app/local_planner.dart';
import 'package:kaamdown/app/navigation/wind_up_menu.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/auth/welcome.dart';
import 'package:kaamdown/features/capture/review_note.dart';
import 'package:kaamdown/features/insights/insight_totals.dart';
import 'package:kaamdown/features/insights/insights_dashboard.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/settings/profile_page.dart';
import 'package:kaamdown/features/tasks/personal_planner.dart';
import 'package:kaamdown/features/tasks/personal_schedule.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/tasks/task_filter.dart';
import 'package:kaamdown/features/tasks/task_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

class _Tasks implements PersonalTasks {
  final saved = <PersonalTask>[];
  bool offline = true;

  int loads = 0;
  @override
  Future<List<PersonalTask>> load() async {
    loads++;
    return [...saved];
  }

  int writes = 0;

  PersonalTask _write(
    TaskDraft draft,
    bool done, [
    PersonalTask? old,
    DateTime? completedAt,
  ]) {
    if (offline) throw StateError('Disconnected');
    final version = (++writes).toString();
    final nextCompleted = done
        ? (completedAt ??
              (old?.done == true ? old?.completedAt : null) ??
              DateTime.now().toUtc())
        : null;
    final task = PersonalTask(
      old?.id ?? version,
      version,
      draft,
      createdAt: old?.createdAt ?? DateTime.now().toUtc(),
      done: done,
      completedAt: nextCompleted,
    );
    if (old == null) {
      saved.add(task);
    } else {
      saved[saved.indexOf(old)] = task;
    }
    return task;
  }

  @override
  Future<PersonalTask> add(TaskDraft draft) async => _write(draft, false);

  CaptureSource? source;
  int attempts = 0;

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource origin,
  ) async {
    attempts++;
    source = origin;
    return [for (final draft in drafts) _write(draft, false)];
  }

  @override
  Future<Set<String>> undoReviewed(List<PersonalTask> batch) async {
    if (offline) throw StateError('Disconnected');
    return {
      for (final task in batch)
        if (saved.remove(task)) task.id,
    };
  }

  @override
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft) async =>
      _write(draft, task.done, task);

  @override
  Future<PersonalTask> setDone(
    PersonalTask task,
    bool done, {
    DateTime? completedAt,
  }) async => _write(task.draft, done, task, completedAt);

  @override
  Future<void> delete(PersonalTask task) async {
    if (offline || !saved.remove(task)) throw StateError('Delete failed');
    writes++;
  }
}

class _NetworkEvents extends MockStreamHandler {
  late MockStreamHandlerEventSink sink;
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    sink = events;
  }

  @override
  void onCancel(Object? arguments) {}
}

void main() {
  setUp(installOptionalChannelMocks);
  tearDown(clearOptionalChannelMocks);

  testWidgets('Foreground reconnect revalidates once before refreshing tasks', (
    tester,
  ) async {
    final network = _NetworkEvents();
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('kaamdown/network'),
      network,
    );
    final gate = Completer<void>();
    var attempts = 0;
    final store = _Tasks();
    await tester.pumpWidget(
      KaamdownApp(
        home: PersonalPlanner(
          tasks: store,
          hosted: true,
          onSignOut: () {},
          reconnect: () {
            attempts++;
            return gate.future;
          },
        ),
      ),
    );
    await settleFrames(tester);
    expect(store.loads, 1);
    final planner = tester.state(find.byType(PersonalPlanner));
    network.sink.success('offline');
    network.sink.success('online');
    network.sink.success('online');
    await tester.pump();
    expect(attempts, 1);
    expect(store.loads, 1);
    gate.complete();
    await settleFrames(tester);
    expect(store.loads, 2);
    expect(tester.state(find.byType(PersonalPlanner)), same(planner));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('V2-02 changing accounts discards counts and next task', (
    tester,
  ) async {
    final first = _Tasks()..offline = false;
    await first.add(const TaskDraft('undated'));
    await first.add(
      TaskDraft(
        'private',
        instant: DateTime.now().add(const Duration(days: 1)),
      ),
    );
    Future<PersonalSchedule> show(_Tasks store) async {
      await tester.pumpWidget(
        KaamdownApp(
          key: ObjectKey(store),
          home: PersonalPlanner(tasks: store, onSignOut: () {}),
        ),
      );
      await settleFrames(tester);
      return tester.widget<PersonalScope>(find.byType(PersonalScope)).schedule;
    }

    final a = await show(first);
    expect(a.count(TaskFilter.active), 1);
    expect(a.next?.title, 'private');
    final b = await show(_Tasks());
    expect(a.tasks, isNull);
    expect(a.next, isNull);
    expect(b.count(TaskFilter.active), 0);
    expect(b.next, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  group('V1-07', () {
    test('creation windows use local dates and a separate previous week', () {
      const today = '2027-01-04';
      PersonalTask row(int offset, bool done) => PersonalTask.fromRow({
        'id': 'row-$offset',
        'title': 'Task $offset',
        'status': done ? 'done' : 'open',
        'created_at': DateTime(2027, 1, 4 + offset).toUtc().toIso8601String(),
        'updated_at': '2027-01-04T12:00:00Z',
        'due_date': offset == 0 ? null : '2027-02-01',
      });
      final rows = [
        row(0, true),
        row(-1, false),
        row(-6, true),
        row(-7, true),
        row(-13, true),
        row(-14, true),
        row(-29, false),
        row(-30, true),
        row(1, false),
      ];
      final week = InsightTotals.forPeriod(rows, InsightPeriod.week, today);
      expect((week.created, week.completed, week.percent), (3, 2, 67));
      expect(week.previousCompleted, 2);
      final month = InsightTotals.forPeriod(rows, InsightPeriod.month, today);
      expect((month.created, month.completed, month.percent), (7, 5, 71));
      final all = InsightTotals.forPeriod(rows, InsightPeriod.all, today);
      expect((all.created, all.completed, all.percent), (8, 6, 75));
      final next = InsightTotals.forPeriod(
        rows,
        InsightPeriod.week,
        '2027-01-05',
      );
      expect((next.created, next.completed), (3, 1));
      expect(next.previousCompleted, 2);
    });

    testWidgets('empty periods stay usable at 200% on a compact screen', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: const Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: Size(360, 760),
                textScaler: TextScaler.linear(2),
              ),
              child: CustomScrollView(
                slivers: [InsightsDashboard(tasks: [], today: '2027-01-04')],
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('No personal tasks created in the last 7 days.'),
        findsOneWidget,
      );
      for (final period in InsightPeriod.values) {
        await tester.tap(find.text(period.label));
        await settleFrames(tester);
        expect(find.text('Open'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('0%'), findsOneWidget);
        final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(bar.value, 0);
        expect(bar.semanticsValue, '0%');
      }
      // Unavailable Evening check-in action removed in UI-08.
      expect(find.text('Evening check-in'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'browsing is read-only and completion and Undo refresh the selected period',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final now = DateTime.now();
        final store = _Tasks()..offline = false;
        await store.add(TaskDraft('Take a walk', date: calendarDay(now)));
        store.saved.addAll([
          PersonalTask(
            'older',
            'old',
            const TaskDraft('Undated'),
            createdAt: DateTime(now.year, now.month, now.day - 10),
            done: true,
          ),
          PersonalTask(
            'oldest',
            'old',
            const TaskDraft('Earlier'),
            createdAt: DateTime(now.year, now.month, now.day - 40),
            done: false,
          ),
        ]);
        await tester.pumpWidget(
          KaamdownApp(
            home: PersonalPlanner(tasks: store, onSignOut: () {}),
          ),
        );
        await settleFrames(tester);
        Future<void> press(String label) async {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await settleFrames(tester);
          await tester.tap(target);
          await settleFrames(tester);
        }

        // Insights now lives behind the wind-up Menu (UI-02).
        await press('Menu');
        await press('Insights');
        expect(find.text('Preview'), findsNothing);
        expect(
          find.textContaining('0 of 1 tasks created during this period'),
          findsOneWidget,
        );
        await press('All time');
        expect(
          find.textContaining('1 of 3 tasks created during this period'),
          findsOneWidget,
        );
        expect(find.text('33%'), findsOneWidget);
        await press('30 days');
        expect(
          find.textContaining('1 of 2 tasks created during this period'),
          findsOneWidget,
        );
        expect(find.text('50%'), findsOneWidget);
        expect(store.writes, 1);
        await tester.binding.handlePopRoute();
        await settleFrames(tester);
        // Complete Today's untimed task via its row checkbox semantics target.
        await tester.ensureVisible(find.bySemanticsLabel('Take a walk').first);
        await settleFrames(tester);
        await tester.tap(find.bySemanticsLabel('Take a walk').first);
        await settleFrames(tester);
        await press('Menu');
        await press('Insights');
        await press('30 days');
        expect(find.text('100%'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await settleFrames(tester);
        await press('Undo');
        await press('Menu');
        await press('Insights');
        await press('30 days');
        expect(find.text('50%'), findsOneWidget);
        expect(store.writes, 3);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('V1-06', () {
    test('preferred language applies only to prepared examples', () {
      final sample = previewDrafts(
        'Call Mom tomorrow at 7, and buy milk on the way home.',
        '2026-12-31',
        language: 'Tamil',
      );
      expect(sample.first.title, 'அம்மாவை அழைக்கவும்');
      expect(sample.first.day, '2027-01-01');
      expect(sample.first.needsTime, isTrue);
      expect(
        previewDrafts(
          'Return library books',
          '2026-12-31',
          language: 'Tamil',
        ).single.title,
        'Return library books',
      );
    });

    test(
      'quiet hours include the start, exclude the end and can span midnight',
      () {
        expect(inQuietHours(1320, 1320, 420), isTrue);
        expect(inQuietHours(0, 1320, 420), isTrue);
        expect(inQuietHours(420, 1320, 420), isFalse);
        expect(inQuietHours(779, 720, 780), isTrue);
        expect(inQuietHours(780, 720, 780), isFalse);
        expect(inQuietHours(720, 720, 720), isFalse);
      },
    );

    test(
      'review reminders follow matching rows when the server reorders them',
      () {
        final due = DateTime(2099, 1, 7, 14);
        final review = ReviewNote(CaptureSource.text, 'A and B', [
          ReviewDraft(
            'A',
            day: calendarDay(due),
            time: TimeOfDay.fromDateTime(due),
            remind: true,
          ),
          const ReviewDraft('B'),
        ]);
        final batch = ReviewedSave(review, [
          PersonalTask(
            'b',
            '1',
            const TaskDraft('B'),
            createdAt: DateTime(2099),
            done: false,
          ),
          PersonalTask(
            'a',
            '1',
            TaskDraft('A', instant: due.toUtc()),
            createdAt: DateTime(2099),
            done: false,
          ),
        ]);
        expect(batch.reminders.single.id, 'a');
      },
    );

    testWidgets(
      'only confirmed tasks reach Android and Undo cancels the reminder',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 1600);
        addTearDown(tester.view.reset);
        const channel = MethodChannel('kaamdown/reminders');
        final messenger = tester.binding.defaultBinaryMessenger;
        final payloads = <Map<String, dynamic>>[];
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'permission') return false;
          if (call.method == 'sync') {
            expect(call.arguments['owner'], 'owner');
            payloads.add(
              jsonDecode(call.arguments['data']) as Map<String, dynamic>,
            );
          }
          return '{"allowed":false,"start":1320,"end":420}';
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final profile = DeviceProfile('owner');
        addTearDown(profile.dispose);
        final store = _Tasks();
        await tester.pumpWidget(
          ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: KaamdownApp(
              home: PersonalPlanner(
                tasks: store,
                profile: profile,
                onSignOut: () {},
              ),
            ),
          ),
        );
        await settleFrames(tester);
        Future<void> press(String label) async {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await settleFrames(tester);
          await tester.tap(target);
          await settleFrames(tester);
        }

        await press('Menu');
        await press('Profile');
        expect(find.byType(DropdownButton<String>), findsNothing);
        expect(find.text('Settings'), findsOneWidget);
        await tester.tap(find.byTooltip('Close profile'));
        await settleFrames(tester);
        await press('Menu');
        await press('Settings');
        expect(find.text('Preferred task language'), findsOneWidget);
        expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
        expect(profile.language, 'English');
        await press('Notifications');
        await press('Allow notifications');
        expect(profile.allowed, isFalse);
        await tester.fling(find.byType(ListView), const Offset(0, 600), 1000);
        await settleFrames(tester);
        await tester.fling(find.byType(ListView), const Offset(0, 600), 1000);
        await settleFrames(tester);
        await tester.tap(find.byTooltip('Back'));
        await settleFrames(tester);
        await press('Type instead');
        await press('Write multiple tasks');
        await tester.enterText(
          find.byType(TextField),
          'Call Mom tomorrow at 23:15',
        );
        await press('Check your tasks');
        await press('Remind me');
        expect(find.textContaining('Quiet hours.'), findsOneWidget);
        await press('Save 1 task');
        expect(
          payloads.every((data) => (data['entries'] as Map).isEmpty),
          isTrue,
        );
        store.offline = false;
        await press('Retry');
        final saved = store.saved.single;
        final entry = payloads.last['entries'][saved.id] as Map;
        expect(entry['at'], saved.draft.instant!.millisecondsSinceEpoch);
        // Default discreet=false shows the alarm/reminder subject; notes always stay private.
        expect(entry['title'], 'Call Mom');
        expect(entry.containsKey('notes'), isFalse);
        // Explicit discreet=true strips task titles from Android payloads.
        profile.change(() => profile.discreet = true);
        await tester.pump();
        final discreetEntry = payloads.last['entries'][saved.id] as Map;
        expect(discreetEntry.containsKey('title'), isFalse);
        expect(payloads.last.toString(), isNot(contains('Call Mom')));
        await press('Undo');
        expect(payloads.last['entries'], isEmpty);
        expect(find.textContaining('Remind me at'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await profile.signOut();
        expect(calls.last, 'close');
      },
    );
  });

  group('V1-05', () {
    Future<_Tasks> open(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1600);
      addTearDown(tester.view.reset);
      final store = _Tasks();
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: PersonalPlanner(tasks: store, onSignOut: () {}),
        ),
      );
      await settleFrames(tester);
      return store;
    }

    Future<void> press(WidgetTester tester, String label) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await settleFrames(tester);
      await tester.tap(button);
      await settleFrames(tester);
    }

    test('ambiguous days precede times and unknown words stay intact', () {
      final drafts = previewDrafts(
        'Kal 7 baje Mom ko call karna, and buy milk\nکتاب خریدیں',
        '2026-12-31',
      );
      expect(drafts, hasLength(3));
      expect(drafts.first.needsDay, isTrue);
      final answered = drafts.first.answer(date: '2027-01-01');
      expect(answered.needsTime, isTrue);
      expect(answered.toTask, throwsStateError);
      expect(drafts.last.toTask().title, 'کتاب خریدیں');
      expect(drafts[1].toTask().day, isNull);
      final dayOnly = previewDrafts(
        'Plan tomorrow',
        '2026-12-31',
      ).single.toTask();
      expect(dayOnly.date, '2027-01-01');
      expect(dayOnly.instant, isNull);
      expect(previewDrafts(' ... ', '2026-12-31'), isEmpty);
    });

    testWidgets('review, clarify, retain edits on failure and undo the batch', (
      tester,
    ) async {
      final store = await open(tester);
      await press(tester, 'Type instead');
      await press(tester, 'Write multiple tasks');
      await tester.enterText(
        find.byType(TextField),
        'Call Mom tomorrow at 7, and buy milk.',
      );
      await press(tester, 'Check your tasks');
      expect(find.text('Save 2 tasks'), findsNothing);
      await press(tester, '7 PM');
      await tester.tap(find.text('Edit').last);
      await settleFrames(tester);
      await tester.enterText(find.byType(TextField).first, 'Buy oat milk');
      await tester.enterText(find.byType(TextField).last, 'One litre');
      await press(tester, 'Apply edit');
      expect(store.attempts, 0);
      await press(tester, 'Save 2 tasks');
      expect(store.saved, isEmpty);
      expect(find.text('One litre'), findsOneWidget);
      store.offline = false;
      await press(tester, 'Retry');
      expect(store.attempts, 2);
      expect(store.source, CaptureSource.text);
      expect(store.saved.first.time?.hour, 19);
      expect(store.saved.last.notes, 'One litre');
      expect(find.text('2 tasks saved'), findsOneWidget);
      await press(tester, 'Undo');
      expect(store.saved, isEmpty);
      expect(find.text('Buy oat milk'), findsOneWidget);
      expect(find.text('Save 2 tasks'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      await press(tester, 'Keep editing');
      expect(find.text('One litre'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final keepDate in [false, true]) {
      testWidgets(
        keepDate
            ? 'R-05 clear an ambiguous time and keep the selected date'
            : 'R-05 clear an ambiguous deadline before choosing a date',
        (tester) async {
          final store = await open(tester);
          store.offline = false;
          await press(tester, 'Type instead');
          await press(tester, 'Write multiple tasks');
          await tester.enterText(
            find.byType(TextField),
            'Kal 7 baje Mom ko call karna',
          );
          await press(tester, 'Check your tasks');
          await press(tester, 'Edit');
          await tester.enterText(find.byType(TextField).first, 'Call Mom');
          if (keepDate) {
            await press(tester, 'Reschedule');
            await press(tester, 'Tomorrow');
          }
          await press(tester, 'Apply edit');
          final question = keepDate
              ? 'Morning or evening?'
              : 'Which day did you mean?';
          expect(find.text(question), findsOneWidget);
          expect(find.text('Save 1 task'), findsNothing);

          await press(tester, 'Edit');
          await press(tester, keepDate ? 'Clear time' : 'Clear date & time');
          await press(tester, 'Apply edit');
          expect(find.text(question), findsNothing);
          expect(store.attempts, 0);
          await press(tester, 'Save 1 task');
          final saved = store.saved.single.draft;
          expect(saved.title, 'Call Mom');
          expect(
            saved.date,
            keepDate ? tomorrow(calendarDay(DateTime.now())) : null,
          );
          expect(saved.instant, isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    for (final denied in [true, false]) {
      testWidgets(
        denied
            ? 'denied mic switches to typing'
            : 'voice transcript requires review',
        (tester) async {
          const channel = MethodChannel('kaamdown/device_speech');
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (call) async {
            if (call.method != 'listen') return null;
            if (denied) throw PlatformException(code: 'denied');
            return 'Pack bag today';
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          final store = await open(tester);
          store.offline = false;
          await tester.tap(find.bySemanticsLabel('Tap to talk'));
          await settleFrames(tester);
          if (denied) {
            expect(find.text('Open settings'), findsOneWidget);
            await press(tester, 'Type instead');
            await tester.enterText(find.byType(TextField), 'Pack bag today');
            await press(tester, 'Check your tasks');
          }
          expect(find.text('Pack bag'), findsOneWidget);
          expect(store.attempts, 0);
          await press(tester, 'Save 1 task');
          expect(
            store.source,
            denied ? CaptureSource.text : CaptureSource.voice,
          );
          expect(store.saved.single.day, calendarDay(DateTime.now()));
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  });

  group('V1-04-r2', () {
    test('app and disposable transports reject each other’s port', () async {
      const app = 'http://127.0.0.1:54321';
      const review = 'http://127.0.0.1:56321';
      final sent = <String>[];
      final mock = MockClient((request) async {
        expect(request.followRedirects, isFalse);
        sent.add(request.url.origin);
        return http.Response('', 200);
      });
      final normal = LoopbackClient(mock);
      final disposable = LoopbackClient.forReview(mock);
      addTearDown(mock.close);
      for (final (client, allowed, denied) in [
        (normal, app, review),
        (disposable, review, app),
      ]) {
        await expectLater(
          client.get(Uri.parse(denied)),
          throwsA(isA<http.ClientException>()),
        );
        await client.get(Uri.parse(allowed));
      }
      expect(sent, [app, review]);
    });

    testWidgets('midnight survives save and can be cleared to a calendar day', (
      tester,
    ) async {
      final store = _Tasks()..offline = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
          home: PersonalPlanner(tasks: store, onSignOut: () {}),
        ),
      );
      await settleFrames(tester);
      Future<void> press(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await settleFrames(tester);
        await tester.tap(button);
        await settleFrames(tester);
      }

      await press('Type instead');
      await press('Full editor');
      await tester.enterText(find.byType(TextField).first, 'Midnight task');
      await press('Choose time');
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await settleFrames(tester);
      final fields = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.first, '00');
      await tester.enterText(fields.last, '00');
      await press('OK');
      expect(find.text('Time · 00:00'), findsOneWidget);
      await press('Save task');
      final saved = store.saved.single;
      expect(saved.draft.fields['due_date'], isNull);
      expect(
        DateTime.parse(saved.draft.fields['due_at']).toLocal(),
        DateTime.parse(saved.day!),
      );
      expect(find.text('00:00'), findsOneWidget);
      await press('Midnight task');
      await press('Edit');
      await press('Clear time');
      await press('Save changes');
      expect(store.saved.single.draft.date, saved.day);
      expect(store.saved.single.draft.fields['due_at'], isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('V1-04', () {
    test('six filters preserve source order and date boundaries', () {
      const day = '2026-12-31';
      final next = tomorrow(day);
      expect(next, '2027-01-01');
      PersonalTask row(
        String title, {
        String? date,
        bool done = false,
        DateTime? time,
      }) => PersonalTask(
        title,
        'v1',
        TaskDraft(title, date: date, instant: time),
        createdAt: DateTime.parse(day),
        done: done,
      );
      final list = [
        row('later', date: '2027-01-02'),
        row('finished', date: day, done: true),
        row('any time', date: day),
        row('midnight', time: DateTime(2026, 12, 31).toUtc()),
        row('before', date: '2026-12-30'),
        row('no date'),
        row('next', date: next),
        row('finished tomorrow', date: next, done: true),
      ];
      final original = [...list];
      Iterable<String> titles(TaskFilter filter) =>
          filter.select(list, day, next).map((t) => t.title);
      expect(titles(TaskFilter.today), ['midnight', 'any time', 'finished']);
      expect(titles(TaskFilter.pick), ['next', 'finished tomorrow']);
      expect(titles(TaskFilter.upcoming), ['next', 'later']);
      expect(titles(TaskFilter.overdue), ['before']);
      expect(titles(TaskFilter.done), ['finished', 'finished tomorrow']);
      expect(titles(TaskFilter.undated), ['no date']);
      expect(list, original);
      expect(list[3].draft.fields['due_date'], isNull);
      expect(list[3].draft.fields['due_at'], endsWith('Z'));
      expect(list[2].draft.fields['due_at'], isNull);
    });

    testWidgets('browse, reschedule, undo, complete and reopen across tabs', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final tasks = _Tasks()..offline = false;
      final day = calendarDay(DateTime.now());
      await tasks.add(TaskDraft('Pack lunch', date: day));
      await tester.pumpWidget(
        KaamdownApp(
          home: PersonalPlanner(tasks: tasks, onSignOut: () {}),
        ),
      );
      await settleFrames(tester);
      Future<void> press(Finder finder) async {
        await tester.ensureVisible(finder);
        await settleFrames(tester);
        await tester.tap(finder);
        await settleFrames(tester);
      }

      Future<void> selectFilter(TaskFilter filter) async {
        await press(find.byKey(const ValueKey('tasks_filter_button')));
        await press(find.byKey(ValueKey('filter_option_${filter.name}')));
      }

      await press(find.text('View all'));
      await selectFilter(TaskFilter.upcoming);
      await selectFilter(TaskFilter.today);
      await press(find.text('Pack lunch'));
      expect(tasks.writes, 1);
      await press(find.text('Reschedule'));
      await press(find.text('Tomorrow'));
      expect(tasks.saved.single.day, day);
      await press(find.text('Save changes'));
      expect(tasks.saved.single.day, tomorrow(day));
      expect(find.text('No tasks for today. Enjoy the space.'), findsOneWidget);
      await press(find.text('Undo'));
      expect(tasks.saved.single.day, day);
      await press(find.byType(Checkbox));
      expect(tasks.saved.single.done, isTrue);
      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      expect(find.text('All done for today'), findsOneWidget);
      await press(find.text('Undo'));
      expect(tasks.saved.single.done, isFalse);
      await press(find.bySemanticsLabel('Pack lunch').first);
      expect(tasks.saved.single.done, isTrue);
      await press(find.text('Tasks'));
      await selectFilter(TaskFilter.done);
      await press(find.byType(Checkbox));
      expect(tasks.saved.single.done, isFalse);
      expect(find.text(TaskFilter.done.empty), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'undated creation, edit, failed save, cancel deletion and undo',
      (tester) async {
        final tasks = _Tasks()..offline = false;
        await tester.pumpWidget(
          KaamdownApp(
            home: PersonalPlanner(tasks: tasks, onSignOut: () {}),
          ),
        );
        await settleFrames(tester);
        Future<void> press(String label) async {
          final button = find.text(label).first;
          await tester.ensureVisible(button);
          await settleFrames(tester);
          await tester.tap(button);
          await settleFrames(tester);
        }

        await press('Type instead');
        await press('Full editor');
        await tester.enterText(find.byType(TextField).first, 'Visit library');
        await press('Clear date & time');
        await press('Save task');
        expect(tasks.saved.single.day, isNull);
        await press('Tasks · No date set');
        await press('Visit library');
        await press('Edit');
        await press('Delete task');
        await press('Keep task');
        expect(tasks.writes, 1);
        await tester.enterText(find.byType(TextField).first, 'Visit museum');
        tasks.offline = true;
        await press('Save changes');
        expect(find.text('Visit museum'), findsOneWidget);
        expect(tasks.saved.single.title, 'Visit library');
        tasks.offline = false;
        await press('Cancel');
        await press('Undo');
        expect(tasks.saved, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('V1-03 large text', () {
    Future<void> showPage(WidgetTester tester, Widget page) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: page,
        ),
      );
      await settleFrames(tester);
    }

    Future<void> press(WidgetTester tester, String label) async {
      final button = find.text(label).last;
      await tester.ensureVisible(button);
      await settleFrames(tester);
      await tester.tap(button);
      await settleFrames(tester);
    }

    testWidgets(
      'V1-04-r2 expanded task at 200% with Urdu title and English notes',
      (tester) async {
        const title = 'کتابیں واپس لانی ہیں۔';
        const notes = 'Bring the library card.';
        final store = _Tasks()..offline = false;
        await store.add(
          TaskDraft(title, notes: notes, date: calendarDay(DateTime.now())),
        );
        await showPage(tester, PersonalPlanner(tasks: store, onSignOut: () {}));
        await press(tester, 'Tasks');
        await tester.scrollUntilVisible(find.text(title), 260);
        await press(tester, title);
        expect(
          tester.widget<Text>(find.text(title)).textDirection,
          TextDirection.rtl,
        );
        expect(
          tester.widget<Text>(find.text(notes)).textDirection,
          TextDirection.ltr,
        );
        await press(tester, 'Edit');
        final fields = find.byType(TextField);
        expect(
          tester.widget<TextField>(fields.first).textDirection,
          TextDirection.rtl,
        );
        expect(
          tester.widget<TextField>(fields.last).textDirection,
          TextDirection.ltr,
        );
        await press(tester, 'Cancel');
        expect(store.writes, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('Welcome handles empty and rejected sign-in', (tester) async {
      var attempts = 0;
      final auth = GoTrueClient(
        url: 'http://127.0.0.1:54321/auth/v1',
        autoRefreshToken: false,
        httpClient: MockClient((_) async {
          attempts++;
          return http.Response(
            '{"error_code":"invalid_credentials","msg":"Invalid login credentials"}',
            400,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(auth.dispose);
      await showPage(tester, Welcome(auth: auth));
      await press(tester, 'Sign in');
      expect(find.textContaining('Fill in each field'), findsOneWidget);
      expect(attempts, 0);
      await tester.enterText(
        find.byType(TextField).first,
        'tester@example.com',
      );
      await tester.enterText(find.byType(TextField).last, 'incorrect');
      await press(tester, 'Sign in');
      expect(attempts, 1);
      expect(find.textContaining('Sign-in failed'), findsOneWidget);
      expect(find.text('Create account'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Add task and details use independent title and note directions',
      (tester) async {
        const title = 'Collect books';
        const notes = '3 — کتابیں واپس لانی ہیں۔';
        final tasks = _Tasks();
        await showPage(
          tester,
          TaskEditor(tasks: tasks, initialDay: '2026-12-22'),
        );
        final fields = find.byType(TextField);
        await tester.enterText(fields.first, title);
        await tester.enterText(fields.last, notes);
        await settleFrames(tester);
        expect(
          tester.widget<TextField>(fields.first).textDirection,
          TextDirection.ltr,
        );
        expect(
          tester.widget<TextField>(fields.last).textDirection,
          TextDirection.rtl,
        );
        await press(tester, 'Save task');
        expect(find.textContaining('Save not confirmed'), findsOneWidget);
        expect(tester.takeException(), isNull);

        tasks.offline = false;
        final task = await tasks.add(
          const TaskDraft(title, notes: notes, date: '2026-12-22'),
        );
        await showPage(tester, TaskDetails(task));
        expect(
          tester.widget<Text>(find.text(title)).textDirection,
          TextDirection.ltr,
        );
        expect(
          tester.widget<Text>(find.text(notes)).textDirection,
          TextDirection.rtl,
        );
        await tester.ensureVisible(find.text('Back'));
        await settleFrames(tester);
        expect(find.text('Back').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  test('local transport refuses other origins and redirects', () async {
    var sent = 0;
    final client = LoopbackClient(
      MockClient((request) async {
        sent++;
        expect(request.followRedirects, isFalse);
        return http.Response('', 200);
      }),
    );
    addTearDown(client.close);
    for (final origin in ['https://example.org', 'http://127.0.0.1:54322']) {
      await expectLater(
        client.get(Uri.parse(origin)),
        throwsA(isA<http.ClientException>()),
      );
    }
    await client.get(Uri.parse('http://127.0.0.1:54321/rest/v1/tasks'));
    expect(sent, 1);
  });

  testWidgets(
    'V1-03 retains failed drafts and reopens a saved task on a fresh planner',
    (tester) async {
      final tasks = _Tasks();
      Future<void> start(PersonalTasks store) async {
        await tester.pumpWidget(
          KaamdownApp(
            key: UniqueKey(),
            home: PersonalPlanner(tasks: store, onSignOut: () {}),
          ),
        );
        await settleFrames(tester);
      }

      Future<void> press(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settleFrames(tester);
      }

      await start(tasks);
      await press('Type instead');
      await press('Full editor');
      await press('Save task');
      expect(find.text('Give this task a title.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '  Pack lunch  ');
      await tester.enterText(find.byType(TextField).last, 'Bring fruit');
      await press('Save task');
      expect(find.textContaining('Save not confirmed'), findsOneWidget);
      expect(find.text('Bring fruit'), findsOneWidget);
      expect(tasks.saved, isEmpty);
      tasks.offline = false;
      await press('Save task');
      expect(tasks.saved.single.title, 'Pack lunch');
      expect(find.text('Pack lunch'), findsOneWidget);

      await start(_Tasks());
      expect(find.text('Pack lunch'), findsNothing);
      await start(tasks);
      await press('Pack lunch');
      expect(find.text('Bring fruit'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'V2-04 Profile opens filtered Tasks, updates on complete and Undo, preserves scroll and clears on sign-out',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 760);
      addTearDown(tester.view.reset);
      final tasks = _Tasks()..offline = false;
      final today = calendarDay(DateTime.now());
      await tasks.add(TaskDraft('Buy milk', date: today));
      await tasks.add(TaskDraft('Doctor visit', date: tomorrow(today)));
      var profile = DeviceProfile(
        'owner-1',
        email: 'owner@example.invalid',
        name: 'Demouser',
      )..ready = true;
      addTearDown(() => profile.dispose());
      var signedOut = false;

      Widget buildApp() => ProfileScope(
        key: ObjectKey(profile),
        profile: profile,
        onSignOut: () => signedOut = true,
        child: KaamdownApp(
          key: ObjectKey(profile),
          home: signedOut
              ? const Scaffold(body: Text('Signed out'))
              : PersonalPlanner(
                  tasks: tasks,
                  name: profile.name,
                  profile: profile,
                  onSignOut: () => signedOut = true,
                ),
        ),
      );

      await tester.pumpWidget(buildApp());
      await settleFrames(tester);

      await tester.ensureVisible(find.byType(WindUpMenu));
      await tester.tap(find.byType(WindUpMenu));
      await settleFrames(tester);
      await tester.tap(find.text('Profile'));
      await settleFrames(tester);
      expect(find.byType(ProfilePage), findsOneWidget);

      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -180),
      );
      await settleFrames(tester);
      await tester.ensureVisible(find.text('Open'));
      await settleFrames(tester);
      final savedOffset = tester
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!
          .offset;
      expect(savedOffset, greaterThanOrEqualTo(0));

      await tester.tap(find.text('Open'));
      await settleFrames(tester);
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.text('Buy milk'), findsOneWidget);
      expect(find.text('Doctor visit'), findsOneWidget);

      await tester.ensureVisible(find.byType(Checkbox).first);
      await tester.tap(find.byType(Checkbox).first);
      await settleFrames(tester);
      expect(find.text('Buy milk'), findsNothing);

      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(
        tester
            .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
            .controller!
            .offset,
        closeTo(savedOffset, 1),
      );
      expect(
        find.bySemanticsLabel('1 Open. Open Open in Personal Tasks'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('1 Upcoming. Open Upcoming in Personal Tasks'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('1 Done. Open Done in Personal Tasks'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Done'));
      await tester.tap(find.text('Done'));
      await settleFrames(tester);
      expect(find.text('Buy milk'), findsOneWidget);
      await tester.ensureVisible(find.text('Undo').first);
      await tester.tap(find.text('Undo').first);
      await settleFrames(tester);

      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      expect(
        find.bySemanticsLabel('2 Open. Open Open in Personal Tasks'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('0 Done. Open Done in Personal Tasks'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Sign out'));
      await tester.tap(find.text('Sign out'));
      await settleFrames(tester);
      await tester.tap(find.text('Sign out').last);
      await settleFrames(tester);
      expect(signedOut, isTrue);

      profile = DeviceProfile('owner-2')..ready = true;
      await tester.pumpWidget(buildApp());
      await settleFrames(tester);
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.text('Demouser'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
