import 'package:material_ui/material_ui.dart';

import '../../features/tasks/personal_schedule.dart';
import '../../features/tasks/task_deadline.dart';
import '../../features/workspaces/workspace_scope.dart';
import '../theme/honey_pot.dart';
import 'knob.dart';
import 'menu_sheet.dart';

const _turnMs = 110;
const _unfoldMs = 200;
const _duration = Duration(milliseconds: _turnMs + _unfoldMs);
const _pivot = _turnMs / (_turnMs + _unfoldMs);

/// A dialog route keeps the current tab mounted while Back reverses the motion.
class WindUpMenu extends StatefulWidget {
  const WindUpMenu({
    this.nextTitle,
    this.nextTime,
    this.compact = true,
    this.onHeader = false,
    super.key,
  });
  final String? nextTitle, nextTime;
  final bool compact;
  final bool onHeader;

  @override
  State<WindUpMenu> createState() => _WindUpMenuState();
}

class _WindUpMenuState extends State<WindUpMenu> {
  Animation<double>? _turn;
  final _focus = FocusNode();

  Future<void> _open() async {
    if (_turn != null) return;
    final still = MediaQuery.disableAnimationsOf(context);
    final personal = context.getInheritedWidgetOfExactType<PersonalScope>();
    final workspaces = context.getInheritedWidgetOfExactType<WorkspaceScope>();
    final schedule = personal?.schedule;
    schedule?.menuVisible(true);
    final route = RawDialogRoute<void>(
      barrierDismissible: false,
      barrierColor: null,
      transitionDuration: still ? Duration.zero : _duration,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      transitionBuilder: (context, animation, secondary, child) => child,
      pageBuilder: (context, animation, secondary) {
        Widget buildSheet(BuildContext sheetContext) {
          final next = schedule?.next;
          final due = next?.draft.instant;
          final isNow =
              schedule != null && due != null && !due.isAfter(schedule.now);
          final time = isNow ? 'Now' : next?.time?.format(sheetContext);
          return MenuSheet(
            nextTitle: schedule == null ? widget.nextTitle : next?.title,
            nextTime: schedule == null
                ? widget.nextTime
                : next == null
                ? null
                : (isNow || next.day == schedule.day)
                ? time
                : '${dayLabel(next.day!)} · $time',
            onOpenNext: personal?.openTask != null && next != null
                ? () {
                    Navigator.pop(sheetContext);
                    if (mounted) personal!.openTask!(next);
                  }
                : null,
            onEmpty:
                personal != null &&
                    next == null &&
                    personal.schedule.tasks != null
                ? () {
                    Navigator.pop(sheetContext);
                    if (mounted) personal.openTasks();
                  }
                : null,
            animation: animation,
            still: still,
            turnEnd: _pivot,
          );
        }

        Widget sheet = schedule == null
            ? buildSheet(context)
            : ListenableBuilder(
                listenable: schedule,
                builder: (context, _) => buildSheet(context),
              );
        if (personal != null) {
          sheet = PersonalScope(
            schedule: personal.schedule,
            openTasks: personal.openTasks,
            openFilter: personal.openFilter,
            openInsights: personal.openInsights,
            openSearch: personal.openSearch,
            openShared: personal.openShared,
            openTask: personal.openTask,
            child: sheet,
          );
        }
        if (workspaces != null) {
          sheet = WorkspaceScope(
            repository: workspaces.repository,
            sharedBadge: workspaces.sharedBadge,
            child: sheet,
          );
        }
        if (still) return sheet;
        return AnimatedBuilder(
          animation: animation,
          child: sheet,
          builder: (context, child) {
            // The full-screen teal layer appears only after the knob has turned.
            return animation.value <= _pivot ? const SizedBox.shrink() : child!;
          },
        );
      },
    );
    Navigator.of(context).push(route);
    setState(() {
      _turn = still
          ? const AlwaysStoppedAnimation(0.0)
          : route.animation!
                .drive(
                  CurveTween(
                    curve: const Interval(0, _pivot, curve: Curves.easeInOut),
                  ),
                )
                .drive(Tween(begin: 0.0, end: .25));
    });
    // Keep the original button disabled until the reverse transition is over.
    await route.completed;
    schedule?.menuVisible(false);
    if (!mounted) return;
    setState(() => _turn = null);
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final onHeader = widget.onHeader;
    final corners = compact
        ? BorderRadius.circular(12)
        : const BorderRadius.horizontal(left: Radius.circular(15));
    final knob = RotationTransition(
      turns: _turn ?? const AlwaysStoppedAnimation(0),
      child: const Knob(),
    );
    final bgColor = onHeader ? HoneyPot.vanilla : HoneyPot.surface(context);
    const labelColor = HoneyPot.teal;
    return Semantics(
      expanded: _turn != null,
      button: true,
      label: 'Menu',
      child: Material(
        color: bgColor,
        borderRadius: corners,
        child: InkWell(
          focusNode: _focus,
          onTap: _open,
          borderRadius: corners,
          child: Container(
            constraints: BoxConstraints(
              minWidth: compact ? 48 : 74,
              minHeight: compact ? 48 : 84,
            ),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: corners,
              border: compact
                  ? Border.fromBorderSide(
                      onHeader
                          ? const BorderSide(color: HoneyPot.teal, width: 1.0)
                          : HoneyPot.outline(context),
                    )
                  : Border(
                      left: HoneyPot.outline(context),
                      top: HoneyPot.outline(context),
                      bottom: HoneyPot.outline(context),
                      right: const BorderSide(
                        color: HoneyPot.teal,
                        style: BorderStyle.none,
                      ),
                    ),
            ),
            child: Flex(
              direction: compact ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                if (compact)
                  SizedBox.square(dimension: 22, child: FittedBox(child: knob))
                else
                  knob,
                Text(
                  'Menu',
                  style: HoneyPot.type(
                    14,
                    700,
                    color: onHeader ? labelColor : HoneyPot.ink(context),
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
