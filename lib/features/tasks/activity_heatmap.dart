import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import 'completion_activity.dart';

/// GitHub-inspired completion activity heatmap (V3 Tasks scheduler).
/// - Uses muted empty tile + 4 accessible teal shades (dark-mode tuned).
/// - Weekday-aligned 7-column grid respecting localized first day of week.
/// - Non-color inspection via tap-to-open bottom sheet + accessible List view toggle.
/// - Never modifies scheduler selection or scroll position when inspecting a day.
class ActivityHeatmap extends StatefulWidget {
  const ActivityHeatmap({
    required this.data,
    required this.mode,
    required this.onModeChanged,
    required this.onJumpToSchedule,
    this.collapsed = false,
    this.onToggleExpand,
    super.key,
  });

  final CompletionActivityData data;
  final ActivityRangeMode mode;
  final ValueChanged<ActivityRangeMode> onModeChanged;
  final ValueChanged<String> onJumpToSchedule;
  final bool collapsed;
  final VoidCallback? onToggleExpand;

  /// Accessible teal ramp for completion counts: 0, 1, 2, 3–4, 5+.
  static Color levelColor(BuildContext context, int level) {
    final dark = HoneyPot.isDark(context);
    if (dark) {
      return switch (level) {
        0 => const Color(0xFF123F46),
        1 => const Color(0xFF1B646D),
        2 => const Color(0xFF2B8C96),
        3 => const Color(0xFF56B8B8),
        _ => HoneyPot.honey,
      };
    }
    return switch (level) {
      0 => const Color(0xFFECE7C2),
      1 => const Color(0xFFAED7DB),
      2 => const Color(0xFF66B2B9),
      3 => const Color(0xFF258089),
      _ => HoneyPot.teal,
    };
  }

  @override
  State<ActivityHeatmap> createState() => _ActivityHeatmapState();
}

class _ActivityHeatmapState extends State<ActivityHeatmap> {
  bool _listMode = false;

  Future<void> _inspectDay(ActivityDay day) async {
    final l10n = MaterialLocalizations.of(context);
    final dateText = l10n.formatFullDate(day.date);
    final countText = day.isFuture
        ? 'Future date · unavailable for activity'
        : day.count == 0
        ? 'No tasks completed on this day'
        : day.count == 1
        ? '1 task completed'
        : '${day.count} tasks completed';

    final jump = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.heightOf(sheetCtx) * 0.68,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(dateText, style: HoneyPot.type(18, 750)),
                Text(
                  countText,
                  style: HoneyPot.type(
                    14,
                    600,
                    color: HoneyPot.mutedInk(sheetCtx),
                  ),
                ),
                if (day.tasks.isNotEmpty)
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: day.tasks.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: HoneyPot.dividerColor(sheetCtx),
                      ),
                      itemBuilder: (_, idx) {
                        final task = day.tasks[idx];
                        final completedLocal = task.completedAt?.toLocal();
                        final timeLabel = completedLocal == null
                            ? null
                            : TimeOfDay.fromDateTime(completedLocal)
                                  .format(sheetCtx);
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          leading: Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: HoneyPot.isDark(sheetCtx)
                                ? HoneyPot.honey
                                : HoneyPot.teal,
                          ),
                          title: Text(
                            task.title,
                            textDirection: task.direction,
                            style: HoneyPot.type(15, 650),
                          ),
                          trailing: timeLabel == null
                              ? null
                              : Text(
                                  timeLabel,
                                  style: HoneyPot.type(
                                    13,
                                    500,
                                    color: HoneyPot.mutedInk(sheetCtx),
                                  ),
                                ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PaperButton(
                      'View schedule',
                      highlighted: true,
                      horizontalPadding: 14,
                      onPressed: () => Navigator.pop(sheetCtx, true),
                    ),
                    PaperButton(
                      'Close',
                      subtle: true,
                      horizontalPadding: 14,
                      onPressed: () => Navigator.pop(sheetCtx, false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || jump != true) return;
    widget.onJumpToSchedule(day.dayKey);
  }

  Future<void> _pickRangeMode() async {
    final chosen = await showModalBottomSheet<ActivityRangeMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          children: [
            Text('Activity range', style: HoneyPot.type(18, 750)),
            const SizedBox(height: 8),
            for (final mode in ActivityRangeMode.values)
              ListTile(
                key: ValueKey('activity_mode_${mode.name}'),
                selected: mode == widget.mode,
                selectedTileColor: HoneyPot.softSurface(sheetCtx),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                title: Text(
                  mode.label,
                  style: HoneyPot.type(16, mode == widget.mode ? 750 : 600),
                ),
                subtitle: Text(
                  mode == ActivityRangeMode.calendarMonth
                      ? 'Shows the full selected month'
                      : '15 days before and after selected day (31 days)',
                  style: HoneyPot.type(
                    13,
                    500,
                    color: HoneyPot.mutedInk(sheetCtx),
                  ),
                ),
                trailing: mode == widget.mode
                    ? Icon(Icons.check, color: HoneyPot.ink(sheetCtx))
                    : null,
                onTap: () => Navigator.pop(sheetCtx, mode),
              ),
          ],
        ),
      ),
    );
    if (mounted && chosen != null && chosen != widget.mode) {
      widget.onModeChanged(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final l10n = MaterialLocalizations.of(context);
    final firstDow = l10n.firstDayOfWeekIndex;
    final weekdays = l10n.narrowWeekdays;
    final orderedWeekdays = [
      for (var i = 0; i < 7; i++) weekdays[(firstDow + i) % 7],
    ];

    final rangeLabel = widget.mode == ActivityRangeMode.calendarMonth
        ? fullMonthName(data.rangeStart.month)
        : formatDateSpan(data.rangeStart, data.rangeEnd);

    if (widget.collapsed) {
      return Semantics(
        button: true,
        label: 'Activity. ${data.summaryText}. Tap to expand.',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('activity_collapsed_bar'),
            borderRadius: BorderRadius.circular(14),
            onTap: widget.onToggleExpand,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              decoration: HoneyPot.groupedCard(context, radius: 14),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text('Activity', style: HoneyPot.type(15, 750)),
                        Text(
                          data.summaryText,
                          style: HoneyPot.type(
                            13,
                            500,
                            color: HoneyPot.mutedInk(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.keyboard_arrow_down_rounded),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final compact =
        MediaQuery.sizeOf(context).width < 360 || HoneyPot.largeText(context);

    return Container(
      key: const ValueKey('activity_heatmap_card'),
      decoration: HoneyPot.groupedCard(context, radius: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Semantics(
                header: true,
                child: Text('Activity', style: HoneyPot.type(17, 750)),
              ),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PaperButton(
                    rangeLabel,
                    key: const ValueKey('activity_range_button'),
                    subtle: true,
                    horizontalPadding: 10,
                    fontSize: 13,
                    trailing: true,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 17),
                    onPressed: _pickRangeMode,
                  ),
                  if (widget.onToggleExpand != null)
                    IconButton(
                      tooltip: 'Collapse activity',
                      onPressed: widget.onToggleExpand,
                      icon: const Icon(Icons.keyboard_arrow_up_rounded),
                    ),
                ],
              ),
            ],
          ),
          Text(
            data.summaryText,
            style: HoneyPot.type(14, 550, color: HoneyPot.mutedInk(context)),
          ),
          if (widget.mode == ActivityRangeMode.aroundSelected)
            Text(
              'Showing ${formatDateSpan(data.rangeStart, data.rangeEnd)} (31 days)',
              style: HoneyPot.type(12, 500, color: HoneyPot.mutedInk(context)),
            ),

          if (_listMode)
            _buildAccessibleList(context, data, l10n)
          else
            _buildGrid(context, data, orderedWeekdays, l10n),

          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Less',
                    style: HoneyPot.type(
                      12,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  for (var lvl = 0; lvl <= 4; lvl++)
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: ActivityHeatmap.levelColor(context, lvl),
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: HoneyPot.dividerColor(context),
                          width: 0.7,
                        ),
                      ),
                    ),
                  Text(
                    'More',
                    style: HoneyPot.type(
                      12,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                ],
              ),
              if (compact || _listMode)
                PaperButton(
                  _listMode ? 'Grid view' : 'List view',
                  key: const ValueKey('activity_toggle_list_mode'),
                  link: true,
                  fontSize: 13,
                  onPressed: () => setState(() => _listMode = !_listMode),
                )
              else
                Semantics(
                  button: true,
                  label: 'Switch activity to accessible list view',
                  child: InkWell(
                    key: const ValueKey('activity_toggle_list_mode'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(() => _listMode = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        'List view',
                        style: HoneyPot.type(
                          12,
                          700,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),

          if (data.unknownHistoryCount > 0)
            Text(
              data.unknownHistoryCount == 1
                  ? '1 older completed task has no recorded completion date and is excluded.'
                  : '${data.unknownHistoryCount} older completed tasks have no recorded completion date and are excluded.',
              style: HoneyPot.type(12, 500, color: HoneyPot.mutedInk(context)),
            ),
        ],
      ),
    );
  }

  Widget _buildGrid(
    BuildContext context,
    CompletionActivityData data,
    List<String> orderedWeekdays,
    MaterialLocalizations l10n,
  ) => Column(
    spacing: 4,
    children: [
      Row(
        children: [
          for (final w in orderedWeekdays)
            Expanded(
              child: Center(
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
        ],
      ),
      for (final week in data.weeks)
        Row(
          children: [
            for (final day in week)
              Expanded(
                child: day == null
                    ? const SizedBox(height: 44)
                    : _ActivityTile(
                        day: day,
                        fullDate: l10n.formatFullDate(day.date),
                        onTap: () => unawaited(_inspectDay(day)),
                      ),
              ),
          ],
        ),
    ],
  );

  Widget _buildAccessibleList(
    BuildContext context,
    CompletionActivityData data,
    MaterialLocalizations l10n,
  ) {
    final active = data.daysInOrder
        .where((d) => !d.isFuture && d.count > 0)
        .toList();
    if (active.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          'No completed days in this range.',
          style: HoneyPot.type(14, 500, color: HoneyPot.mutedInk(context)),
        ),
      );
    }
    return Column(
      children: [
        for (final day in active.reversed)
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: ActivityHeatmap.levelColor(context, day.level),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              title: Text(
                l10n.formatMediumDate(day.date),
                style: HoneyPot.type(15, 650),
              ),
              trailing: Text('${day.count}', style: HoneyPot.type(15, 750)),
              onTap: () => unawaited(_inspectDay(day)),
            ),
          ),
      ],
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({
    required this.day,
    required this.fullDate,
    required this.onTap,
  });

  final ActivityDay day;
  final String fullDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = day.isFuture
        ? '$fullDate, future date, unavailable for activity'
        : day.count == 0
        ? '$fullDate, 0 tasks completed'
        : day.count == 1
        ? '$fullDate, 1 task completed'
        : '$fullDate, ${day.count} tasks completed';

    final fill = day.isFuture
        ? HoneyPot.dividerColor(context).withValues(alpha: 0.25)
        : ActivityHeatmap.levelColor(context, day.level);

    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        key: ValueKey('activity_day_${day.dayKey}'),
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(7),
                    border: day.isToday
                        ? Border.all(
                            color: HoneyPot.isDark(context)
                                ? HoneyPot.honey
                                : HoneyPot.teal,
                            width: 2,
                          )
                        : day.isFuture
                        ? Border.all(
                            color: HoneyPot.dividerColor(context),
                            width: 0.8,
                          )
                        : null,
                  ),
                ),
                Text(
                  '${day.date.day}',
                  style: HoneyPot.type(
                    11,
                    day.isToday ? 800 : 650,
                    color: day.isFuture
                        ? HoneyPot.mutedInk(context).withValues(alpha: 0.55)
                        : day.level >= 3 && !HoneyPot.isDark(context)
                        ? HoneyPot.vanilla
                        : day.level == 4 && HoneyPot.isDark(context)
                        ? HoneyPot.teal
                        : HoneyPot.ink(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
