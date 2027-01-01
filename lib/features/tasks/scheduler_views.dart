import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import 'completion_activity.dart';
import 'personal_tasks.dart';

enum SchedulerViewMode {
  list('List'),
  hours('Hours'),
  month('Month');

  const SchedulerViewMode(this.label);
  final String label;
}

/// Start of the localized week containing [date], using [firstDayOfWeekIndex] (0=Sun..6=Sat).
DateTime startOfWeek(DateTime date, int firstDayOfWeekIndex) {
  final sunZero = date.weekday % 7;
  final delta = (sunZero - firstDayOfWeekIndex + 7) % 7;
  return DateTime(date.year, date.month, date.day - delta);
}

/// Shifts [date] by one month while clamping day to the target month's last day (leap-day safe).
DateTime shiftMonthKeepingDay(DateTime date, int monthDelta) {
  final totalMonths = date.year * 12 + (date.month - 1) + monthDelta;
  final targetYear = totalMonths ~/ 12;
  final targetMonth = (totalMonths % 12) + 1;
  final maxDay = DateTime(targetYear, targetMonth + 1, 0).day;
  final clampedDay = date.day > maxDay ? maxDay : date.day;
  return DateTime(targetYear, targetMonth, clampedDay);
}

/// Compact calm scheduler header inspired by the desktop weekly reference:
/// - Large clickable date range (opens native date picker)
/// - Accessible previous / next controls + Jump-to-Today + optional Search
/// - List | Hours | Month segmented pill switcher
/// - Localized 7-day swipeable week strip (in List & Hours modes)
class SchedulerHeader extends StatelessWidget {
  const SchedulerHeader({
    required this.selectedDay,
    required this.today,
    required this.mode,
    required this.scheduledDays,
    required this.onSelectDay,
    required this.onShift,
    required this.onJumpToday,
    required this.onPickDate,
    required this.onModeChanged,
    this.onSearch,
    super.key,
  });

  final String selectedDay;
  final String today;
  final SchedulerViewMode mode;
  final Set<String> scheduledDays;
  final ValueChanged<String> onSelectDay;
  final ValueChanged<int> onShift;
  final VoidCallback onJumpToday;
  final VoidCallback onPickDate;
  final ValueChanged<SchedulerViewMode> onModeChanged;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    final firstDow = l10n.firstDayOfWeekIndex;
    final selectedDate = DateTime.parse(selectedDay);
    final weekStart = startOfWeek(selectedDate, firstDow);
    final weekEnd = DateTime(
      weekStart.year,
      weekStart.month,
      weekStart.day + 6,
    );
    final rangeLabel = mode == SchedulerViewMode.month
        ? '${fullMonthName(selectedDate.month)} ${selectedDate.year}'
        : formatDateSpan(weekStart, weekEnd);
    final isTodaySelected = selectedDay == today;
    final dark = HoneyPot.isDark(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        // Top row: Date range (picker trigger) + Today + optional Search.
        Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: 'Choose date. Currently showing $rangeLabel',
                child: InkWell(
                  key: const ValueKey('scheduler_range_button'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: onPickDate,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          rangeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HoneyPot.type(
                            21,
                            800,
                            color: HoneyPot.ink(context),
                            spacing: -0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!isTodaySelected)
              PaperButton(
                'Today',
                key: const ValueKey('scheduler_today_button'),
                subtle: true,
                horizontalPadding: 10,
                fontSize: 13,
                onPressed: onJumpToday,
              ),
            if (onSearch != null)
              IconButton(
                tooltip: 'Search tasks',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: onSearch,
                icon: const Icon(Icons.search_rounded),
              ),
          ],
        ),

        // Second row: Segmented List | Hours | Month switcher + prev/next arrows.
        Row(
          children: [
            IconButton(
              key: const ValueKey('scheduler_prev_button'),
              tooltip: mode == SchedulerViewMode.month
                  ? 'Previous month'
                  : 'Previous week',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => onShift(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: HoneyPot.softSurface(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.fromBorderSide(HoneyPot.outlineSoft(context)),
                ),
                child: Row(
                  children: [
                    for (final option in SchedulerViewMode.values)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: option == mode,
                          child: InkWell(
                            key: ValueKey('scheduler_mode_${option.name}'),
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => onModeChanged(option),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: option == mode
                                    ? (dark ? HoneyPot.honey : HoneyPot.teal)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Text(
                                option.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HoneyPot.type(
                                  13,
                                  option == mode ? 800 : 650,
                                  color: option == mode
                                      ? (dark
                                            ? HoneyPot.teal
                                            : HoneyPot.vanilla)
                                      : HoneyPot.mutedInk(context),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('scheduler_next_button'),
              tooltip: mode == SchedulerViewMode.month
                  ? 'Next month'
                  : 'Next week',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => onShift(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),

        // Aligned 7-day swipeable strip (List & Hours modes only).
        if (mode != SchedulerViewMode.month)
          GestureDetector(
            key: const ValueKey('scheduler_week_strip'),
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v < -180) onShift(1);
              if (v > 180) onShift(-1);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              decoration: HoneyPot.groupedCard(context, radius: 14),
              child: Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: () {
                        final date = DateTime(
                          weekStart.year,
                          weekStart.month,
                          weekStart.day + i,
                        );
                        final key = calendarDay(date);
                        final isSelected = key == selectedDay;
                        final isToday = key == today;
                        final hasWork = scheduledDays.contains(key);
                        final weekday = l10n.narrowWeekdays[(firstDow + i) % 7];
                        return _DayStripCell(
                          key: ValueKey('week_day_$key'),
                          weekdayLabel: weekday,
                          dayNumber: date.day,
                          fullDate: l10n.formatFullDate(date),
                          isSelected: isSelected,
                          isToday: isToday,
                          hasScheduled: hasWork,
                          onTap: () => onSelectDay(key),
                        );
                      }(),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _DayStripCell extends StatelessWidget {
  const _DayStripCell({
    required this.weekdayLabel,
    required this.dayNumber,
    required this.fullDate,
    required this.isSelected,
    required this.isToday,
    required this.hasScheduled,
    required this.onTap,
    super.key,
  });

  final String weekdayLabel;
  final int dayNumber;
  final String fullDate;
  final bool isSelected;
  final bool isToday;
  final bool hasScheduled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = HoneyPot.isDark(context);
    final label = [
      fullDate,
      if (isToday) 'today',
      if (isSelected) 'selected',
      if (hasScheduled) 'has scheduled tasks',
    ].join(', ');

    final bg = isSelected ? HoneyPot.honey : Colors.transparent;
    final numColor = isSelected
        ? HoneyPot.teal
        : isToday
        ? (dark ? HoneyPot.honey : HoneyPot.teal)
        : HoneyPot.ink(context);

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: isToday && !isSelected
                ? Border.all(
                    color: dark ? HoneyPot.honey : HoneyPot.teal,
                    width: 1.5,
                  )
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              if (weekdayLabel.isNotEmpty)
                Text(
                  weekdayLabel,
                  style: HoneyPot.type(
                    11,
                    700,
                    color: isSelected
                        ? HoneyPot.teal
                        : HoneyPot.mutedInk(context),
                  ),
                ),
              Text(
                '$dayNumber',
                style: HoneyPot.type(
                  15,
                  isSelected || isToday ? 800 : 650,
                  color: numColor,
                ),
              ),
              SizedBox(
                height: 5,
                child: hasScheduled
                    ? Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isSelected
                              ? HoneyPot.teal
                              : (dark ? HoneyPot.honey : HoneyPot.teal),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full month grid aligned to localized first day of week, with subtle scheduled dots.
class MonthCalendarGrid extends StatelessWidget {
  const MonthCalendarGrid({
    required this.selectedDay,
    required this.today,
    required this.scheduledDays,
    required this.onSelectDay,
    super.key,
  });

  final String selectedDay;
  final String today;
  final Set<String> scheduledDays;
  final ValueChanged<String> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    final firstDow = l10n.firstDayOfWeekIndex;
    final selectedDate = DateTime.parse(selectedDay);
    final firstOfMonth = DateTime(selectedDate.year, selectedDate.month, 1);
    final daysInMonth = DateTime(
      selectedDate.year,
      selectedDate.month + 1,
      0,
    ).day;
    final leadingBlanks = (firstOfMonth.weekday % 7 - firstDow + 7) % 7;

    final weeks = <List<DateTime?>>[];
    var row = List<DateTime?>.filled(7, null);
    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(selectedDate.year, selectedDate.month, day);
      final col = (leadingBlanks + day - 1) % 7;
      row[col] = date;
      if (col == 6) {
        weeks.add(row);
        row = List<DateTime?>.filled(7, null);
      }
    }
    if ((leadingBlanks + daysInMonth) % 7 != 0) weeks.add(row);

    final weekdays = [
      for (var i = 0; i < 7; i++) l10n.narrowWeekdays[(firstDow + i) % 7],
    ];

    return Container(
      key: const ValueKey('scheduler_month_grid'),
      decoration: HoneyPot.groupedCard(context, radius: 16),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Column(
        spacing: 2,
        children: [
          Row(
            children: [
              for (final w in weekdays)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        w,
                        style: HoneyPot.type(
                          11,
                          700,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          for (final week in weeks)
            Row(
              children: [
                for (final date in week)
                  Expanded(
                    child: date == null
                        ? const SizedBox(height: 48)
                        : () {
                            final key = calendarDay(date);
                            final isSelected = key == selectedDay;
                            final isToday = key == today;
                            final hasWork = scheduledDays.contains(key);
                            return _DayStripCell(
                              key: ValueKey('month_day_$key'),
                              weekdayLabel: '',
                              dayNumber: date.day,
                              fullDate: l10n.formatFullDate(date),
                              isSelected: isSelected,
                              isToday: isToday,
                              hasScheduled: hasWork,
                              onTap: () => onSelectDay(key),
                            );
                          }(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Single-day vertical Hours timeline (point deadlines, no invented durations).
/// - Anytime strip at top for date-only tasks on [selectedDay].
/// - Current-time line shown ONLY when viewing [today].
/// - Simultaneous tasks render side-by-side cleanly inside each hour bucket.
/// - Tapping an empty hour opens creation prefilled with that date & hour.
class HoursTimelineView extends StatelessWidget {
  const HoursTimelineView({
    required this.selectedDay,
    required this.today,
    required this.dayTasks,
    required this.onAddAtHour,
    required this.onViewTask,
    required this.onToggleTask,
    super.key,
  });

  final String selectedDay;
  final String today;
  final List<PersonalTask> dayTasks;
  final void Function(String day, TimeOfDay time) onAddAtHour;
  final ValueChanged<PersonalTask> onViewTask;
  final ValueChanged<PersonalTask> onToggleTask;

  @override
  Widget build(BuildContext context) {
    final anytime = <PersonalTask>[];
    final byHour = <int, List<PersonalTask>>{};
    var minHour = 7;
    var maxHour = 21;

    for (final t in dayTasks) {
      final tm = t.time;
      if (tm == null) {
        anytime.add(t);
      } else {
        if (tm.hour < minHour) minHour = tm.hour;
        if (tm.hour > maxHour) maxHour = tm.hour;
        (byHour[tm.hour] ??= []).add(t);
      }
    }
    for (final list in byHour.values) {
      list.sort((a, b) {
        final am = a.time!.hour * 60 + a.time!.minute;
        final bm = b.time!.hour * 60 + b.time!.minute;
        return am == bm ? a.title.compareTo(b.title) : am.compareTo(bm);
      });
    }

    final isToday = selectedDay == today;
    final nowTime = TimeOfDay.now();
    final dark = HoneyPot.isDark(context);

    return Container(
      key: const ValueKey('scheduler_hours_view'),
      decoration: HoneyPot.groupedCard(context, radius: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (anytime.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    'Anytime · ${anytime.length}',
                    style: HoneyPot.type(
                      12,
                      750,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final t in anytime)
                        _TimelineTaskPill(
                          task: t,
                          showTime: false,
                          onTap: () => onViewTask(t),
                          onToggle: () => onToggleTask(t),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: HoneyPot.dividerColor(context)),
          ],
          for (var hour = minHour; hour <= maxHour; hour++) ...[
            if (hour > minHour)
              Divider(height: 1, color: HoneyPot.dividerColor(context)),
            () {
              final slotTime = TimeOfDay(hour: hour, minute: 0);
              final label = slotTime.format(context);
              final items = byHour[hour] ?? const <PersonalTask>[];
              final isNowHour = isToday && nowTime.hour == hour;
              return Stack(
                children: [
                  InkWell(
                    key: ValueKey('hour_slot_$hour'),
                    onTap: () => onAddAtHour(selectedDay, slotTime),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 50),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 10,
                          children: [
                            SizedBox(
                              width: 64,
                              child: Text(
                                label,
                                style: HoneyPot.type(
                                  12,
                                  isNowHour ? 800 : 600,
                                  color: isNowHour
                                      ? (dark ? HoneyPot.honey : HoneyPot.teal)
                                      : HoneyPot.mutedInk(context),
                                ),
                              ),
                            ),
                            Expanded(
                              child: items.isEmpty
                                  ? Align(
                                      alignment: Alignment.centerLeft,
                                      child: Semantics(
                                        label: 'Add task at $label',
                                        child: Text(
                                          '+ Add',
                                          style: HoneyPot.type(
                                            11,
                                            500,
                                            color: HoneyPot.mutedInk(context)
                                                .withValues(alpha: 0.4),
                                          ),
                                        ),
                                      ),
                                    )
                                  : Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final t in items)
                                          _TimelineTaskPill(
                                            task: t,
                                            showTime: true,
                                            onTap: () => onViewTask(t),
                                            onToggle: () => onToggleTask(t),
                                          ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (isNowHour)
                    Positioned(
                      left: 72,
                      right: 8,
                      top: (nowTime.minute / 60.0) * 44.0 + 3,
                      child: IgnorePointer(
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: HoneyPot.brick,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const Expanded(
                              child: SizedBox(
                                height: 2,
                                child: ColoredBox(color: HoneyPot.brick),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            }(),
          ],
        ],
      ),
    );
  }
}

class _TimelineTaskPill extends StatelessWidget {
  const _TimelineTaskPill({
    required this.task,
    required this.showTime,
    required this.onTap,
    required this.onToggle,
  });

  final PersonalTask task;
  final bool showTime;
  final VoidCallback onTap;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final dark = HoneyPot.isDark(context);
    final bg = task.done
        ? HoneyPot.softSurface(context)
        : (dark
              ? HoneyPot.teal.withValues(alpha: 0.72)
              : HoneyPot.honey.withValues(alpha: 0.34));
    final fg = task.done
        ? HoneyPot.mutedInk(context)
        : (dark ? HoneyPot.vanilla : HoneyPot.teal);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              InkWell(
                onTap: onToggle,
                child: Icon(
                  task.done
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color: fg,
                ),
              ),
              Flexible(
                child: Text(
                  showTime && task.time != null
                      ? '${task.time!.format(context)} · ${task.title}'
                      : task.title,
                  textDirection: task.direction,
                  style: HoneyPot.type(13, task.done ? 500 : 700, color: fg)
                      .copyWith(
                        decoration: task.done
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact Later tray trigger row showing ONLY undated open tasks (`!done && day == null`).
class LaterTrayRow extends StatelessWidget {
  const LaterTrayRow({required this.count, required this.onTap, super.key});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: count == 0
        ? 'Later. No undated tasks. Tap to open.'
        : 'Later. $count undated task${count == 1 ? '' : 's'}. Tap to open.',
    child: InkWell(
      key: const ValueKey('later_tray_row'),
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        decoration: HoneyPot.groupedCard(context, radius: 14),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Later',
                style: HoneyPot.type(15, 750, color: HoneyPot.ink(context)),
              ),
            ),
            Text(
              '$count',
              style: HoneyPot.type(14, 700, color: HoneyPot.mutedInk(context)),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              color: HoneyPot.mutedInk(context),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Persistent sidebar panel for wide screens (desktop-reference parity) or bottom sheet content.
class LaterPaneContent extends StatelessWidget {
  const LaterPaneContent({
    required this.tasks,
    required this.onAddForLater,
    required this.onSchedule,
    required this.onView,
    required this.onToggle,
    this.isSheet = false,
    super.key,
  });

  final List<PersonalTask> tasks;
  final VoidCallback onAddForLater;
  final ValueChanged<PersonalTask> onSchedule;
  final ValueChanged<PersonalTask> onView;
  final ValueChanged<PersonalTask> onToggle;
  final bool isSheet;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: isSheet ? MainAxisSize.min : MainAxisSize.max,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text('Later', style: HoneyPot.type(18, 800)),
              Text(
                'Things with no day yet.',
                style: HoneyPot.type(
                  13,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            ],
          ),
          PaperButton(
            'Add for later',
            key: const ValueKey('later_add_button'),
            highlighted: true,
            horizontalPadding: 12,
            fontSize: 13,
            onPressed: onAddForLater,
          ),
        ],
      ),
      if (tasks.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Nothing waiting for a date.',
            style: HoneyPot.type(14, 500, color: HoneyPot.mutedInk(context)),
          ),
        )
      else
        Flexible(
          fit: FlexFit.loose,
          child: ListView.separated(
            shrinkWrap: isSheet,
            itemCount: tasks.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: HoneyPot.dividerColor(context)),
            itemBuilder: (_, idx) {
              final task = tasks[idx];
              return Material(
                type: MaterialType.transparency,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                  leading: IconButton(
                    tooltip: 'Mark ${task.title} done',
                    icon: const Icon(Icons.radio_button_unchecked_rounded),
                    onPressed: () => onToggle(task),
                  ),
                  title: Text(
                    task.title,
                    textDirection: task.direction,
                    style: HoneyPot.type(15, 650),
                  ),
                  trailing: PaperButton(
                    'Schedule',
                    subtle: true,
                    horizontalPadding: 10,
                    fontSize: 12,
                    onPressed: () => onSchedule(task),
                  ),
                  onTap: () => onView(task),
                ),
              );
            },
          ),
        ),
    ],
  );
}
