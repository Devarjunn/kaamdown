import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import 'personal_tasks.dart';
import 'task_deadline.dart';

/// Unified personal task row (UI-04):
/// - Checkbox toggles completion / reopen directly (48x48 target).
/// - Tap title/main row opens task details (or expands when caller supplies).
/// - Tap due date label opens rescheduling directly.
/// - Optional right-swipe shortcut triggers toggle with Undo without removing the row.
class TaskRow extends StatelessWidget {
  const TaskRow({
    required this.task,
    required this.expanded,
    required this.showDate,
    required this.onExpand,
    required this.onEdit,
    required this.onReschedule,
    required this.onToggle,
    required this.onView,
    this.grouped = false,
    this.today,
    this.enableSwipe = false,
    super.key,
  });
  final PersonalTask task;
  final bool expanded, showDate, grouped, enableSwipe;
  final String? today;
  final VoidCallback onExpand, onEdit, onReschedule, onToggle, onView;

  String? _dateText(BuildContext context) {
    final parts = <String>[];
    if (showDate && task.day != null) {
      final ref = today;
      if (ref != null && task.day == ref) {
        parts.add('Today');
      } else if (ref != null && task.day == tomorrow(ref)) {
        parts.add('Tomorrow');
      } else if (ref != null &&
          task.day ==
              calendarDay(
                DateTime.parse(ref).subtract(const Duration(days: 1)),
              )) {
        parts.add('Yesterday');
      } else {
        parts.add(dayLabel(task.day!).split(' · ').first);
      }
    } else if (showDate && task.day == null) {
      parts.add('No date');
    }
    if (task.done) {
      parts.add('Done');
    } else if (task.time != null) {
      parts.add(task.time!.format(context));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final isOverdue =
        !task.done &&
        today != null &&
        task.day != null &&
        task.day!.compareTo(today!) < 0;
    final dateText = _dateText(context);
    final metaColor = isOverdue
        ? Theme.of(context).colorScheme.error
        : HoneyPot.mutedInk(context);
    final large = HoneyPot.largeText(context);

    final core = Padding(
      padding: EdgeInsets.fromLTRB(4, large ? 6 : 2, 12, large ? 6 : 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox.square(
            dimension: 48,
            child: Checkbox(
              semanticLabel: task.title,
              value: task.done,
              activeColor: HoneyPot.honey,
              checkColor: HoneyPot.teal,
              side: BorderSide(color: HoneyPot.ink(context), width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
              onChanged: (_) => onToggle(),
            ),
          ),
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onView,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.centerLeft,
                  child: Flex(
                    direction: large ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: large
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    spacing: large ? 2 : 10,
                    children: [
                      if (large)
                        Text(
                          task.title,
                          textDirection: task.direction,
                          style:
                              HoneyPot.type(
                                16,
                                task.done ? 500 : 650,
                                color: task.done
                                    ? HoneyPot.mutedInk(context)
                                    : HoneyPot.ink(context),
                                height: 1.35,
                              ).copyWith(
                                decoration: task.done
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                        )
                      else
                        Expanded(
                          child: Text(
                            task.title,
                            textDirection: task.direction,
                            style:
                                HoneyPot.type(
                                  16,
                                  task.done ? 500 : 650,
                                  color: task.done
                                      ? HoneyPot.mutedInk(context)
                                      : HoneyPot.ink(context),
                                  height: 1.35,
                                ).copyWith(
                                  decoration: task.done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                          ),
                        ),
                      if (dateText != null)
                        Semantics(
                          button: !task.done,
                          label: task.done ? dateText : 'Reschedule $dateText',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: task.done ? null : onReschedule,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Text(
                                dateText,
                                style: HoneyPot.type(
                                  13,
                                  isOverdue ? 700 : 500,
                                  color: metaColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final row = enableSwipe
        ? Dismissible(
            key: ValueKey('swipe_${task.id}'),
            direction: DismissDirection.startToEnd,
            confirmDismiss: (_) async {
              onToggle();
              // Keep row mounted so state updates authoritatively via repository + Undo.
              return false;
            },
            background: Container(
              color: HoneyPot.honey.withValues(alpha: 0.35),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.centerLeft,
              child: Row(
                spacing: 8,
                children: [
                  Icon(
                    task.done ? Icons.undo : Icons.check,
                    color: HoneyPot.teal,
                    size: 20,
                  ),
                  Text(
                    task.done ? 'Reopen' : 'Done',
                    style: HoneyPot.type(14, 750, color: HoneyPot.teal),
                  ),
                ],
              ),
            ),
            child: core,
          )
        : core;

    if (grouped) return row;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: HoneyPot.groupedCard(context, radius: 14),
      child: row,
    );
  }
}
