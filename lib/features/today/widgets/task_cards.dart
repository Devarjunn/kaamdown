import 'package:material_ui/material_ui.dart';

import '../../../app/theme/honey_pot.dart';
import '../../../shared/widgets/paper_button.dart';
import '../../../shared/widgets/planner_art.dart';
import '../../mascot/mascot_widget.dart';
import '../models/today_task.dart';

class EmptyDay extends StatelessWidget {
  const EmptyDay({
    required this.finished,
    this.overdueCount = 0,
    this.upcomingCount = 0,
    this.onOpenOverdue,
    this.onOpenUpcoming,
    super.key,
  });
  final bool finished;
  final int overdueCount, upcomingCount;
  final VoidCallback? onOpenOverdue, onOpenUpcoming;

  @override
  Widget build(BuildContext context) {
    final hasOverdue = overdueCount > 0;
    final title = hasOverdue
        ? 'Nothing planned today'
        : finished
        ? 'All done for today'
        : 'Nothing planned today';
    final body = hasOverdue
        ? '$overdueCount ${overdueCount == 1 ? 'overdue task is' : 'overdue tasks are'} waiting from earlier days.'
        : finished
        ? 'Enjoy the free time.'
        : upcomingCount > 0
        ? '$upcomingCount ${upcomingCount == 1 ? 'task is' : 'tasks are'} scheduled for later days.'
        : 'Enjoy the free time.';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 46),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            decoration: HoneyPot.paper(context, HoneyPot.cardRadius),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: HoneyPot.type(22, 750, height: 1.22, spacing: -.3),
                  ),
                ),
                Text(
                  body,
                  style: HoneyPot.type(
                    15,
                    500,
                    color: HoneyPot.mutedInk(context),
                  ),
                ),
                if (hasOverdue && onOpenOverdue != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: PaperButton(
                      'Review overdue',
                      link: true,
                      trailing: true,
                      icon: const PlannerIcon('ArrowRight', size: 16),
                      onPressed: onOpenOverdue!,
                    ),
                  )
                else if (!finished &&
                    upcomingCount > 0 &&
                    onOpenUpcoming != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: PaperButton(
                      'View upcoming',
                      link: true,
                      trailing: true,
                      icon: const PlannerIcon('ArrowRight', size: 16),
                      onPressed: onOpenUpcoming!,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Positioned(
          right: 18,
          top: 0,
          child: MascotWidget(
            state: MascotState.sleeping,
            size: 64,
            interactive: false,
          ),
        ),
      ],
    );
  }
}

class TaskTicket extends StatelessWidget {
  const TaskTicket({
    required this.task,
    required this.short,
    this.timeLabel,
    this.badgeLabel = 'UP NEXT',
    this.showMascot = true,
    this.onOpen,
    this.onToggle,
    super.key,
  });
  final TodayTask task;
  final String? timeLabel;
  final String badgeLabel;
  final bool showMascot;
  final ValueChanged<TodayTask>? onOpen, onToggle;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final large = HoneyPot.largeText(context);
    final scheduleText =
        timeLabel ?? task.time?.format(context) ?? 'Any time today';
    final markDone = PaperButton(
      'Mark done',
      horizontalPadding: 14,
      subtle: true,
      icon: const _Tick(false),
      onPressed: onToggle == null
          ? () => showUnavailable(context, 'Complete task')
          : () => onToggle!(task),
    );
    final edit = PaperButton(
      'Edit',
      link: true,
      horizontalPadding: 10,
      onPressed: onOpen == null
          ? () => showUnavailable(context, 'Edit task')
          : () => onOpen!(task),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: EdgeInsets.only(top: showMascot ? 46 : 0),
          child: Container(
            decoration: HoneyPot.paper(context, HoneyPot.cardRadius),
            padding: EdgeInsets.fromLTRB(
              18,
              short ? 14 : 16,
              18,
              short ? 10 : 12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: short ? 8 : 10,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 26),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: HoneyPot.honey,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            child: Text(
                              badgeLabel,
                              style: HoneyPot.type(
                                12,
                                800,
                                height: 1.3,
                                color: HoneyPot.teal,
                                spacing: .5,
                              ),
                            ),
                          ),
                          if (task.team != null)
                            Flexible(
                              child: Text(
                                task.team!,
                                style: HoneyPot.type(
                                  13,
                                  600,
                                  color: HoneyPot.mutedInk(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        scheduleText,
                        style: HoneyPot.type(
                          14,
                          700,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  task.title,
                  textDirection: task.direction,
                  style: HoneyPot.type(23, 750, height: 1.22, spacing: -.3),
                ),
                if (large)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [markDone, edit],
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [markDone, edit],
                  ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 1,
          top: showMascot ? 47 : 1,
          child: const ClipRRect(
            borderRadius: BorderRadius.only(topRight: Radius.circular(15)),
            child: CustomPaint(size: Size.square(32), painter: PaperFold()),
          ),
        ),
        if (showMascot)
          const Positioned(
            right: 38,
            top: 0,
            child: MascotWidget(
              state: MascotState.idle,
              size: 62,
              semanticLabel: 'Play with Pico mascot',
            ),
          ),
      ],
    );
  }
}

class PaperFold extends CustomPainter {
  const PaperFold();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = HoneyPot.teal);
    final fold = Path()
      ..moveTo(.6, 0)
      ..lineTo(size.width, size.height - .6)
      ..lineTo(.6, size.height - .6)
      ..close();
    canvas.drawPath(fold, Paint()..color = HoneyPot.ochre);
    canvas.drawPath(
      fold,
      Paint()
        ..color = HoneyPot.teal
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(PaperFold oldDelegate) => false;
}

class CompactTaskRow extends StatelessWidget {
  const CompactTaskRow({
    required this.task,
    this.onOpen,
    this.onToggle,
    this.grouped = false,
    this.trailingLabel,
    this.highlightTime = false,
    super.key,
  });
  final TodayTask task;
  final ValueChanged<TodayTask>? onOpen, onToggle;
  final bool grouped, highlightTime;
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) {
    final large = HoneyPot.largeText(context);
    final narrow = MediaQuery.widthOf(context) <= 370;
    final meta =
        trailingLabel ?? (task.done ? 'Done' : task.time?.format(context));
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          task.title,
          textDirection: task.direction,
          style: HoneyPot.type(
            16,
            task.done ? 500 : 650,
            color: task.done
                ? HoneyPot.mutedInk(context)
                : HoneyPot.ink(context),
            height: 1.35,
          ).copyWith(decoration: task.done ? TextDecoration.lineThrough : null),
        ),
        if (task.team != null)
          Text(
            task.team!,
            style: HoneyPot.type(13, 600, color: HoneyPot.mutedInk(context)),
          ),
      ],
    );
    final row = Padding(
      padding: EdgeInsets.fromLTRB(
        4,
        large ? 6 : 2,
        narrow ? 12 : 16,
        large ? 6 : 2,
      ),
      child: Row(
        children: [
          Semantics(
            checked: task.done,
            label: task.title,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: onToggle != null
                  ? () => onToggle!(task)
                  : () => showUnavailable(
                      context,
                      task.done ? 'Reopen task' : 'Complete task',
                    ),
              child: SizedBox.square(
                dimension: 48,
                child: Center(child: _Tick(task.done)),
              ),
            ),
          ),
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onOpen == null
                    ? () => showUnavailable(context, 'Edit task')
                    : () => onOpen!(task),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.centerLeft,
                  child: Flex(
                    direction: large ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: large
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    spacing: narrow ? 4 : 10,
                    children: [
                      if (large) title else Expanded(child: title),
                      if (meta != null)
                        Text(
                          meta,
                          style: HoneyPot.type(
                            13,
                            highlightTime ? 700 : 500,
                            color: highlightTime
                                ? Theme.of(context).colorScheme.error
                                : HoneyPot.mutedInk(context),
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
    if (grouped) return row;
    return Container(
      decoration: HoneyPot.groupedCard(context, radius: 14),
      child: row,
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick(this.checked);
  final bool checked;

  @override
  Widget build(BuildContext context) => Container(
    width: 23,
    height: 23,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      border: Border.all(color: HoneyPot.ink(context), width: 1.5),
      borderRadius: BorderRadius.circular(5),
      color: checked ? HoneyPot.honey : HoneyPot.surface(context),
    ),
    child: checked
        ? const PlannerIcon('Check', size: 16, color: HoneyPot.teal)
        : null,
  );
}
