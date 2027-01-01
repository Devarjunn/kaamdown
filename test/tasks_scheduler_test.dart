import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/tasks/completion_activity.dart';
import 'package:kaamdown/features/tasks/local_task_store.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/tasks/scheduler_views.dart';
import 'package:kaamdown/features/tasks/task_change.dart';
import 'package:kaamdown/features/tasks/task_filter.dart';
import 'package:kaamdown/features/tasks/task_list.dart';
import 'package:material_ui/material_ui.dart';

import 'test_channels.dart';
import 'test_settle.dart';

class _DelayedMidnightRemote implements PersonalTasks {
  _DelayedMidnightRemote(this.serverTime);
  DateTime serverTime;
  bool online = false;
  final rows = <String, PersonalTask>{};
  int setDoneCalls = 0;

  @override
  Future<List<PersonalTask>> load() async {
    if (!online) throw StateError('offline');
    return List.of(rows.values);
  }

  @override
  Future<PersonalTask> add(TaskDraft draft) async {
    if (!online) throw StateError('offline');
    final t = PersonalTask(
      'srv-${rows.length + 1}',
      serverTime.toUtc().toIso8601String(),
      draft,
      createdAt: serverTime.toUtc(),
      done: false,
    );
    rows[t.id] = t;
    return t;
  }

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource source,
  ) async => [for (final d in drafts) await add(d)];

  @override
  Future<Set<String>> undoReviewed(List<PersonalTask> saved) async {
    for (final t in saved) {
      rows.remove(t.id);
    }
    return {for (final t in saved) t.id};
  }

  @override
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft) async {
    if (!online) throw StateError('offline');
    final updated = PersonalTask(
      task.id,
      serverTime.toUtc().toIso8601String(),
      draft,
      createdAt: task.createdAt,
      done: task.done,
      // Mirrors Supabase trigger: preserves completed_at when staying done.
      completedAt: rows[task.id]?.completedAt ?? task.completedAt,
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
    if (!online) throw StateError('offline');
    setDoneCalls++;
    // Mirrors current Supabase trigger: stamps receipt time (serverTime)!
    final updated = PersonalTask(
      task.id,
      serverTime.toUtc().toIso8601String(),
      task.draft,
      createdAt: task.createdAt,
      done: done,
      completedAt: done ? serverTime.toUtc() : null,
    );
    rows[task.id] = updated;
    return updated;
  }

  @override
  Future<void> delete(PersonalTask task) async {
    if (!online) throw StateError('offline');
    rows.remove(task.id);
  }
}

Future<void> _captureIfRequested(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  const dir = String.fromEnvironment('SCHEDULER_PREVIEW_DIR');
  if (dir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    final outDir = Directory(dir)..createSync(recursive: true);
    File('${outDir.path}/$name.png')
        .writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

void main() {
  setUp(installOptionalChannelMocks);
  tearDown(clearOptionalChannelMocks);

  test(
    'Task due Monday, completed Wednesday, edited Friday lights ONLY Wednesday',
    () {
      final wednesday = DateTime(2026, 12, 30, 14, 15).toUtc();
      final task = PersonalTask(
        't-1',
        DateTime(2027, 1, 1, 10, 0).toUtc().toIso8601String(), // edited Friday
        const TaskDraft(
          'Submit lab report (edited)',
          date: '2026-12-28',
        ), // due Monday
        createdAt: DateTime(2026, 12, 27, 9, 0).toUtc(),
        done: true,
        completedAt: wednesday,
      );

      final data = CompletionActivityData.compute(
        tasks: [task],
        todayKey: '2027-01-01',
        selectedDayKey: '2026-12-30',
        mode: ActivityRangeMode.aroundSelected,
        firstDayOfWeekIndex: 0,
      );

      expect(data.totalCompleted, 1);
      expect(data.activeDays, 1);
      expect(data.byDay['2026-12-28'], isNull); // Monday (due date)
      expect(data.byDay['2026-12-30']?.length, 1); // Wednesday (completed!)
      expect(data.byDay['2027-01-01'], isNull); // Friday (edited date)
    },
  );

  test('Reopen clears contribution, Undo restores original Wednesday timestamp, unknown history excluded', () async {
    final store = InMemoryLocalTaskStore();
    final repo = LocalFirstTasks(ownerKey: guestOwnerKey, store: store);
    final wednesday = DateTime(2026, 12, 30, 11, 0).toUtc();

    final created = await repo.add(
      const TaskDraft('Call dentist', date: '2026-12-30'),
    );
    final completed = await repo.setDone(created, true, completedAt: wednesday);

    final legacyUnknown = PersonalTask(
      'legacy-1',
      DateTime(2026, 12, 29).toUtc().toIso8601String(),
      const TaskDraft('Old task with no completed_at', date: '2026-12-29'),
      createdAt: DateTime(2026, 12, 29).toUtc(),
      done: true,
      completedAt: null,
    );

    // Reopen on Friday
    final reopened = await repo.setDone(completed, false);
    expect(reopened.done, isFalse);
    expect(reopened.completedAt, isNull);

    final whileOpen = CompletionActivityData.compute(
      tasks: [reopened, legacyUnknown],
      todayKey: '2027-01-01',
      selectedDayKey: '2026-12-30',
      mode: ActivityRangeMode.aroundSelected,
    );
    expect(whileOpen.totalCompleted, 0);
    expect(whileOpen.unknownHistoryCount, 1);

    // Undo reopen restores original Wednesday completedAt!
    final reopenChange = TaskChange(completed, reopened);
    final undoChange = await reopenChange.undo(repo);
    expect(undoChange.after?.done, isTrue);
    expect(undoChange.after?.completedAt, wednesday);

    final afterUndo = CompletionActivityData.compute(
      tasks: [undoChange.after!, legacyUnknown],
      todayKey: '2027-01-01',
      selectedDayKey: '2026-12-30',
      mode: ActivityRangeMode.aroundSelected,
    );
    expect(afterUndo.totalCompleted, 1);
    expect(afterUndo.byDay['2026-12-30']?.length, 1);
    expect(afterUndo.unknownHistoryCount, 1);
  });

  test('Delayed offline sync across midnight preserves actual offline completion day without double counting', () async {
    final store = InMemoryLocalTaskStore();
    final remote = _DelayedMidnightRemote(DateTime(2026, 12, 29, 10, 0));
    remote.online = true;
    final seeded = await remote.add(
      const TaskDraft('Pack bag', date: '2026-12-29'),
    );
    remote.online = false;

    const owner = 'hosted:demo:u1';
    final session1 = LocalFirstTasks(
      ownerKey: owner,
      store: store,
      remote: remote,
    );
    await session1.load();

    // Complete offline just before midnight local time (2026-12-29 23:50).
    final beforeMidnight = DateTime(2026, 12, 29, 23, 50).toUtc();
    final offlineDone = await session1.setDone(
      seeded,
      true,
      completedAt: beforeMidnight,
    );
    expect(offlineDone.completedAt, beforeMidnight);

    // Restart still offline -> exact offline timestamp survives!
    final session2 = LocalFirstTasks(
      ownerKey: owner,
      store: store,
      remote: remote,
    );
    final loadedOffline = await session2.load();
    expect(loadedOffline.single.done, isTrue);
    expect(loadedOffline.single.completedAt, beforeMidnight);

    // Account switch isolation: guest/u2 sees 0 tasks.
    final otherOwner = LocalFirstTasks(
      ownerKey: 'hosted:demo:u2',
      store: store,
    );
    expect(await otherOwner.load(), isEmpty);

    // Next morning server comes online and trigger stamps receipt time (2026-12-30 09:00).
    remote.online = true;
    remote.serverTime = DateTime(2026, 12, 30, 9, 0).toUtc();
    final session3 = LocalFirstTasks(
      ownerKey: owner,
      store: store,
      remote: remote,
    );
    final afterSync = await session3.load();
    expect(afterSync.length, 1); // zero double counting
    expect(afterSync.single.done, isTrue);
    expect(
      afterSync.single.completedAt,
      beforeMidnight,
    ); // reconciled to actual offline day!
    expect(remote.setDoneCalls, 1);

    // Duplicate retry / reload keeps count strictly 1 with zero extra writes.
    final afterReload = await session3.load();
    expect(afterReload.length, 1);
    expect(remote.setDoneCalls, 1);
  });

  test('Calendar math: cross-year span, leap day, 31-day aroundSelected, future dates, Monday start', () {
    expect(
      formatDateSpan(DateTime(2026, 12, 27), DateTime(2027, 1, 2)),
      'Dec 27, 2026 – Jan 2, 2027',
    );
    expect(
      shiftMonthKeepingDay(DateTime(2028, 1, 31), 1),
      DateTime(2028, 2, 29),
    );
    expect(
      shiftMonthKeepingDay(DateTime(2027, 1, 31), 1),
      DateTime(2027, 2, 28),
    );

    final leapData = CompletionActivityData.compute(
      tasks: [
        PersonalTask(
          'lp-1',
          'v1',
          const TaskDraft('Leap day check', date: '2028-02-29'),
          createdAt: DateTime(2028, 2, 28).toUtc(),
          done: true,
          completedAt: DateTime(2028, 2, 29, 12, 0).toUtc(),
        ),
        // Future completion shouldn't count against today=2028-02-28.
        PersonalTask(
          'fut-1',
          'v1',
          const TaskDraft('Future test', date: '2028-03-01'),
          createdAt: DateTime(2028, 2, 28).toUtc(),
          done: true,
          completedAt: DateTime(2028, 3, 1, 12, 0).toUtc(),
        ),
      ],
      todayKey: '2028-02-28',
      selectedDayKey: '2028-02-29',
      mode: ActivityRangeMode.aroundSelected,
      firstDayOfWeekIndex: 1, // Monday start
    );
    expect(leapData.daysInOrder.length, 31);
    expect(leapData.totalCompleted, 0);
    expect(
      leapData.daysInOrder.firstWhere((d) => d.dayKey == '2028-02-29').isFuture,
      isTrue,
    );
  });

  testWidgets(
    'TaskList scheduler views, Later tray, Activity inspect & wide/compact/RTL renders',
    (tester) async {
      final captureKey = GlobalKey();
      String? addedDay = 'unset';
      TimeOfDay? addedHour;

      final tasks = [
        PersonalTask(
          '1',
          'v1',
          TaskDraft('Call the dentist', instant: DateTime(2026, 12, 30, 9, 0)),
          createdAt: DateTime(2026, 12, 28).toUtc(),
          done: false,
        ),
        PersonalTask(
          '2',
          'v1',
          TaskDraft(
            'Submit lab report',
            instant: DateTime(2026, 12, 30, 16, 30),
          ),
          createdAt: DateTime(2026, 12, 28).toUtc(),
          done: false,
        ),
        PersonalTask(
          '3',
          'v1',
          TaskDraft('Team sync', instant: DateTime(2026, 12, 30, 16, 30)),
          createdAt: DateTime(2026, 12, 28).toUtc(),
          done: false,
        ),
        PersonalTask(
          '4',
          'v1',
          const TaskDraft('Buy milk', date: '2026-12-30'),
          createdAt: DateTime(2026, 12, 28).toUtc(),
          done: false,
        ),
        // Undated open -> MUST appear in Later (count = 2)
        PersonalTask(
          '5',
          'v1',
          const TaskDraft('Organise bookshelf'),
          createdAt: DateTime(2026, 12, 28).toUtc(),
          done: false,
        ),
        PersonalTask(
          '6',
          'v1',
          const TaskDraft('Read novel'),
          createdAt: DateTime(2026, 12, 28).toUtc(),
          done: false,
        ),
        // Future scheduled -> MUST NOT appear in Later!
        PersonalTask(
          '7',
          'v1',
          const TaskDraft('Future January task', date: '2027-01-05'),
          createdAt: DateTime(2026, 12, 28).toUtc(),
          done: false,
        ),
        // Completed on Dec 28 & Dec 29 & Dec 30
        PersonalTask(
          '8',
          'v1',
          const TaskDraft('Renew pass', date: '2026-12-28'),
          createdAt: DateTime(2026, 12, 26).toUtc(),
          done: true,
          completedAt: DateTime(2026, 12, 28, 12, 0).toUtc(),
        ),
        PersonalTask(
          '9',
          'v1',
          const TaskDraft('Pay rent', date: '2026-12-29'),
          createdAt: DateTime(2026, 12, 26).toUtc(),
          done: true,
          completedAt: DateTime(2026, 12, 29, 10, 0).toUtc(),
        ),
        PersonalTask(
          '10',
          'v1',
          const TaskDraft('Morning walk', date: '2026-12-30'),
          createdAt: DateTime(2026, 12, 26).toUtc(),
          done: true,
          completedAt: DateTime(2026, 12, 30, 7, 30).toUtc(),
        ),
      ];

      Future<void> pumpScheduler({
        Size size = const Size(390, 844),
        Brightness brightness = Brightness.light,
        double textScale = 1.0,
        TextDirection direction = TextDirection.ltr,
      }) async {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          MaterialApp(
            theme: brightness == Brightness.dark
                ? HoneyPot.darkTheme
                : HoneyPot.theme,
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
              ),
              child: Directionality(
                textDirection: direction,
                child: RepaintBoundary(
                  key: captureKey,
                  child: Scaffold(
                    body: SafeArea(
                      child: CustomScrollView(
                        slivers: [
                          TaskList(
                            tasks: tasks,
                            day: '2026-12-30',
                            initialFilter: TaskFilter.open,
                            onAdd: (d) => addedDay = d,
                            onAddAtHour: (d, t) {
                              addedDay = d;
                              addedHour = t;
                            },
                            onEdit: (_, _) {},
                            onToggle: (_) {},
                            onView: (_) {},
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await settleFrames(tester);
      }

      // 1. Portrait light mode (390x844) + capture preview!
      await pumpScheduler();
      expect(find.text('Dec 27, 2026 – Jan 2, 2027'), findsOneWidget);
      expect(find.text('Call the dentist'), findsOneWidget);
      expect(find.text('Buy milk'), findsOneWidget);
      expect(find.text('Completed · 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('later_tray_row')), findsOneWidget);
      expect(
        find.text('2'),
        findsWidgets,
      ); // Later count = 2 (excludes Future Jan 5!)
      expect(find.text('3 tasks finished across 3 days'), findsOneWidget);
      await _captureIfRequested(tester, captureKey, 'scheduler_list_light');

      // 2. Tap Activity tile Dec 28 -> opens sheet WITHOUT changing selected day.
      await tester.ensureVisible(
        find.byKey(const ValueKey('activity_day_2026-12-28')),
      );
      await settleFrames(tester);
      await tester.tap(find.byKey(const ValueKey('activity_day_2026-12-28')));
      await settleFrames(tester);
      expect(find.text('Renew pass'), findsOneWidget);
      expect(find.text('View schedule'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await settleFrames(tester);
      expect(
        find.text('Call the dentist'),
        findsOneWidget,
      ); // selected day unchanged!

      // 3. Open Later sheet -> Add for later passes null day!
      await tester.ensureVisible(find.byKey(const ValueKey('later_tray_row')));
      await settleFrames(tester);
      await tester.tap(find.byKey(const ValueKey('later_tray_row')));
      await settleFrames(tester);
      expect(find.text('Organise bookshelf'), findsOneWidget);
      expect(find.text('Future January task'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('later_add_button')));
      await settleFrames(tester);
      expect(addedDay, isNull);

      // 4. Switch to Hours view (dark mode preview!) + tap empty hour slot!
      await pumpScheduler(brightness: Brightness.dark);
      await tester.ensureVisible(
        find.byKey(const ValueKey('scheduler_mode_hours')),
      );
      await settleFrames(tester);
      await tester.tap(find.byKey(const ValueKey('scheduler_mode_hours')));
      await settleFrames(tester);
      expect(
        find.byKey(const ValueKey('scheduler_hours_view')),
        findsOneWidget,
      );
      expect(find.textContaining('Submit lab report'), findsOneWidget);
      await _captureIfRequested(tester, captureKey, 'scheduler_hours_dark');
      await tester.ensureVisible(find.byKey(const ValueKey('hour_slot_11')));
      await settleFrames(tester);
      await tester.tap(find.byKey(const ValueKey('hour_slot_11')));
      await settleFrames(tester);
      expect(addedDay, '2026-12-30');
      expect(addedHour, const TimeOfDay(hour: 11, minute: 0));

      // 5. Switch to Month view -> Activity collapses automatically so 2 grids never show!
      await tester.ensureVisible(
        find.byKey(const ValueKey('scheduler_mode_month')),
      );
      await settleFrames(tester);
      await tester.tap(find.byKey(const ValueKey('scheduler_mode_month')));
      await settleFrames(tester);
      expect(
        find.byKey(const ValueKey('scheduler_month_grid')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('activity_collapsed_bar')),
        findsOneWidget,
      );
      await _captureIfRequested(tester, captureKey, 'scheduler_month_dark');

      // 6. Compact 360dp + 200% text + RTL Urdu checks (zero overflows!).
      await pumpScheduler(size: const Size(360, 800));
      await pumpScheduler(size: const Size(430, 932), textScale: 2.0);
      await pumpScheduler(
        size: const Size(390, 844),
        direction: TextDirection.rtl,
      );

      // Recheck all modes with reduced width, and scaled text.
      for (final width in [320, 360, 390, 430, 600, 800]) {
        for (final rtl in [false, true]) {
          await pumpScheduler(
            size: Size(width.toDouble(), 740),
            textScale: 2,
            direction: rtl ? TextDirection.rtl : TextDirection.ltr,
            brightness: rtl ? Brightness.dark : Brightness.light,
          );
          for (final mode in ['list', 'hours', 'month']) {
            final view = find.byKey(ValueKey('scheduler_mode_$mode'));
            await tester.ensureVisible(view);
            await tester.tap(view);
            await settleFrames(tester);
            expect(
              tester.takeException(),
              isNull,
              reason: '$width / $mode / $rtl',
            );
          }
        }
      }

      // 7. Wide screen (840x700) shows persistent Later sidebar pane!
      await pumpScheduler(size: const Size(840, 700));
      expect(find.text('Things with no day yet.'), findsOneWidget);
      expect(find.byKey(const ValueKey('later_tray_row')), findsNothing);
      await _captureIfRequested(tester, captureKey, 'scheduler_wide_light');

      addTearDown(() => tester.binding.setSurfaceSize(null));
    },
  );
}
