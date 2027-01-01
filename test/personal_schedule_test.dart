import 'test_settle.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/kaamdown_app.dart';
import 'package:kaamdown/app/navigation/wind_up_menu.dart';
import 'package:kaamdown/features/tasks/personal_schedule.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/tasks/task_change.dart';
import 'package:kaamdown/features/tasks/task_filter.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final five = DateTime(2026, 12, 31, 17);
  final later = five.add(const Duration(minutes: 30));
  final midnight = DateTime(2027);
  PersonalTask row(
    String id, {
    DateTime? due,
    String? date,
    bool done = false,
    DateTime? created,
  }) => PersonalTask(
    id,
    '1',
    TaskDraft(id, instant: due?.toUtc(), date: date),
    createdAt: created ?? five,
    done: done,
  );

  test('only open timed rows qualify, including now, then creation and ID', () {
    final excluded = [
      row('past', due: five.subtract(const Duration(minutes: 1))),
      row('done', due: five.add(const Duration(minutes: 10)), done: true),
      row('calendar', date: '2027-01-01'),
      row('undated'),
    ];
    expect(nextTimedTask(excluded, five), isNull);
    final ties = [
      row('0', due: later, created: five.add(const Duration(seconds: 1))),
      row('b', due: later),
      row('a', due: later),
    ];
    expect(nextTimedTask([...excluded, ...ties], five)?.id, 'a');
    expect(
      nextTimedTask([...ties.reversed, row('now', due: five)], five)?.id,
      'now',
    );
    for (final status in ['dropped', 'rescheduled']) {
      expect(() => PersonalTask.fromRow({'status': status}), throwsStateError);
    }
  });

  testWidgets(
    'counts match filtered rows after edits, completion, Undo and midnight',
    (tester) async {
      var now = five;
      final schedule = PersonalSchedule(clock: () => now);
      expect(schedule.count(TaskFilter.active), isNull);
      schedule.replace([]);
      expect(schedule.count(TaskFilter.active), 0);
      final open = row('today', due: later);
      final future = row('today', due: midnight);
      final done = row('today', due: midnight, done: true);
      schedule.replace([
        open,
        row('past', date: '2026-12-30'),
        row('none'),
        row('calendar', date: '2027-01-01'),
      ]);
      void check(int active, int upcoming, int completed) {
        final filters = [
          TaskFilter.active,
          TaskFilter.upcoming,
          TaskFilter.done,
        ];
        expect(filters.map((filter) => schedule.count(filter)), [
          active,
          upcoming,
          completed,
        ]);
        for (final filter in filters) {
          expect(
            schedule.count(filter),
            filter.select(schedule.tasks!, schedule.day, schedule.day).length,
          );
        }
      }

      check(3, 1, 0);
      for (final change in [
        TaskChange(open, future),
        TaskChange(future, done),
        TaskChange(done, future),
      ]) {
        schedule.replace(change.apply(schedule.tasks!));
        check(2, change.after!.done ? 1 : 2, change.after!.done ? 1 : 0);
      }
      now = midnight;
      await tester.pump(midnight.difference(five));
      check(4, 0, 0);
      schedule.dispose();
      expect(schedule.tasks, isNull);
      expect(schedule.next, isNull);
    },
  );

  testWidgets('open menu follows one deadline, clock changes and resume', (
    tester,
  ) async {
    var now = five;
    final schedule = PersonalSchedule(clock: () => now);
    schedule.replace([
      row('first', due: later),
      row('tomorrow', due: midnight),
    ]);
    var opened = false;
    await tester.pumpWidget(
      KaamdownApp(
        home: PersonalScope(
          schedule: schedule,
          openTasks: () {
            opened = true;
          },
          child: const Scaffold(body: Center(child: WindUpMenu())),
        ),
      ),
    );
    await tester.tap(find.byType(WindUpMenu));
    await settleFrames(tester);
    expect(find.textContaining('first'), findsOneWidget);
    now = later.add(const Duration(milliseconds: 1));
    await tester.pump(now.difference(five));
    expect(find.textContaining('tomorrow'), findsOneWidget);
    schedule.visible(false);
    now = five;
    schedule.visible(true);
    await tester.pump();
    expect(find.textContaining('first'), findsOneWidget);
    now = midnight.add(const Duration(seconds: 1));
    schedule.refresh();
    await tester.pump();
    await tester.tap(find.textContaining('No upcoming timed tasks'));
    await settleFrames(tester);
    expect(opened, isTrue);
    await tester.pumpWidget(const SizedBox());
    schedule.dispose();
  });
}
