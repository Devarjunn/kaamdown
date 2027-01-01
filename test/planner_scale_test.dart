import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/features/tasks/completion_activity.dart';
import 'package:kaamdown/features/tasks/local_task_store.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/tasks/task_filter.dart';

void main() {
  test('Calendar grid covers every date once, all week starts, leap years and century rollover', () {
    for (final year in [1999, 2000, 2024, 2026, 2027, 2028, 2099, 2100]) {
      for (var month = 1; month <= 12; month++) {
        final key = calendarDay(DateTime(year, month, 1));
        for (final mode in ActivityRangeMode.values) {
          for (var offset = 0; offset < 7; offset++) {
            final data = CompletionActivityData.compute(
              tasks: const [],
              todayKey: key,
              selectedDayKey: key,
              mode: mode,
              firstDayOfWeekIndex: offset,
            );
            final days = data.weeks
                .expand((w) => w)
                .whereType<ActivityDay>()
                .toList();
            final expected = mode == ActivityRangeMode.calendarMonth
                ? DateTime(year, month + 1, 0).day
                : 31;
            expect(days.map((d) => d.dayKey).toSet(), hasLength(expected));
            expect(days.first.dayKey, calendarDay(data.rangeStart));
            expect(days.last.dayKey, calendarDay(data.rangeEnd));
            expect(
              data.weeks.first.indexOf(days.first),
              (days.first.date.weekday - offset + 7) % 7,
            );
            expect(days.where((d) => d.isToday), hasLength(1));
          }
        }
      }
    }
  });
  test('All eight filters preserve source order and independent completion history', () {
    const day = '2026-12-31';
    final rows = [
      for (final (id, date, done) in const [
        ('early', '2026-12-30', false),
        ('now', day, false),
        ('next', '2027-01-01', false),
        ('later', null, false),
        ('done', day, true),
      ])
        PersonalTask(
          id,
          'v',
          TaskDraft(id, date: date),
          createdAt: DateTime(2026),
          done: done,
        ),
    ];
    final expected = {
      TaskFilter.open: ['early', 'now', 'next', 'later'],
      TaskFilter.today: ['now', 'done'],
      TaskFilter.overdue: ['early'],
      TaskFilter.upcoming: ['next'],
      TaskFilter.undated: ['later'],
      TaskFilter.pick: ['next'],
      TaskFilter.done: ['done'],
      TaskFilter.active: ['early', 'now', 'later'],
    };
    for (final filter in TaskFilter.values) {
      expect(
        filter.select(rows, day, '2027-01-01').map((t) => t.id),
        unorderedEquals(expected[filter]!),
      );
    }
    expect(rows.map((t) => t.id), ['early', 'now', 'next', 'later', 'done']);
    expect(rows.where((t) => t.done), hasLength(1));
  });
  for (final n in [10, 100, 1000, 5000, 10000]) {
    test('Load, merge, filter and aggregate $n synthetic tasks', () async {
      final store = InMemoryLocalTaskStore();
      final remote = LocalFirstTasks(ownerKey: 'remote-fixture', store: store);
      final repo = LocalFirstTasks(
        ownerKey: 'cache',
        store: store,
        remote: remote,
      );
      final time = DateTime(2026, 12, 1);
      await store.replaceOwnerTasks('remote-fixture', [
        for (var i = 0; i < n; i++)
          LocalTaskRecord(
            task: PersonalTask(
              'id-$i',
              'v',
              TaskDraft(
                'পরীক্ষা $i',
                date: calendarDay(DateTime(2026, 12, 1 + i % 31)),
              ),
              createdAt: time.add(Duration(seconds: i)),
              done: i.isEven,
              completedAt: i.isEven
                  ? time.add(Duration(days: i % 31)).toUtc()
                  : null,
            ),
            syncState: TaskSyncState.synced,
          ),
      ]);
      final measures = <int>[];
      for (var i = 0; i < 6; i++) {
        final watch = Stopwatch()..start();
        final rows = await repo.load();
        final open = TaskFilter.open.select(rows, '2026-12-31', '2026-12-31');
        final data = CompletionActivityData.compute(
          tasks: rows,
          todayKey: '2026-12-31',
          selectedDayKey: '2026-12-31',
          mode: ActivityRangeMode.calendarMonth,
        );
        watch.stop();
        expect(open, hasLength(n ~/ 2));
        expect(data.totalCompleted, n ~/ 2);
        expect(rows.map((r) => r.id).toSet(), hasLength(n));
        if (i > 0) measures.add(watch.elapsedMicroseconds);
      }
      measures.sort();
      // Informational VM timings, independent of machine-specific pass thresholds.
      printOnFailure('microseconds $measures');
      if (const bool.fromEnvironment('REPORT_QA_TIMING')) {
        // ignore: avoid_print
        print('QA rows=$n median_us=${measures[2]} max_us=${measures.last}');
      }
    });
  }
}
