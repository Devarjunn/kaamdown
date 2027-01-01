import 'package:material_ui/material_ui.dart';

import '../../../app/theme/honey_pot.dart';
import '../../../shared/widgets/paper_button.dart';
import '../../../shared/widgets/planner_art.dart';
import '../../tasks/personal_schedule.dart';
import '../../tasks/personal_tasks.dart';
import '../../tasks/task_deadline.dart';
import '../models/today_task.dart';
import '../widgets/task_cards.dart';
import '../widgets/today_header.dart';
import '../widgets/voice_handover_hero.dart';

/// Calm personal-first Today screen using shared scheduling from [TodayPlan].
/// Falls back to [tasks] for unconfigured previews.
class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.tasks,
    required this.onViewAll,
    this.plan,
    this.onOpenOverdue,
    this.onOpenUpcoming,
    this.onAdd,
    this.onType,
    this.onVoice,
    this.onOpen,
    this.onToggle,
    this.feedback,
    this.name,
    this.zone,
    this.fixedTime,
  });
  final List<TodayTask> tasks;
  final TodayPlan? plan;
  final VoidCallback onViewAll;
  final VoidCallback? onOpenOverdue, onOpenUpcoming, onAdd, onType, onVoice;
  final ValueChanged<TodayTask>? onOpen, onToggle;
  final Widget? feedback;
  final String? name, zone;
  final DateTime? fixedTime;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  final _viewportKey = GlobalKey();
  final _heroMicKey = GlobalKey();
  final _scroll = ScrollController();
  bool _showCompleted = false;
  bool _scrolledPastHero = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_checkHeroMicVisibility);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _checkHeroMicVisibility(),
    );
  }

  @override
  void didUpdateWidget(TodayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _checkHeroMicVisibility(),
    );
  }

  @override
  void dispose() {
    _scroll.removeListener(_checkHeroMicVisibility);
    _scroll.dispose();
    super.dispose();
  }

  void _checkHeroMicVisibility() {
    if (!mounted) return;
    if (!_scroll.hasClients || _scroll.offset <= 16.0) {
      if (_scrolledPastHero) setState(() => _scrolledPastHero = false);
      return;
    }
    final viewport =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    final hero = _heroMicKey.currentContext?.findRenderObject() as RenderBox?;
    var past = _scroll.offset >= 260.0;
    if (viewport != null &&
        hero != null &&
        viewport.attached &&
        hero.attached &&
        hero.hasSize) {
      final bottomY =
          hero.localToGlobal(Offset.zero, ancestor: viewport).dy +
          hero.size.height;
      past = bottomY <= 4.0 || _scroll.offset >= 260.0;
    }
    if (past != _scrolledPastHero) {
      setState(() => _scrolledPastHero = past);
    }
  }

  String _formatTicketTime(BuildContext context, TodayTask task, TodayPlan? p) {
    final t = task.time?.format(context);
    if (p != null &&
        p.isUpNextFuture &&
        task is PersonalTask &&
        task.day != null) {
      final today = p.today;
      final dayName = task.day == tomorrow(today)
          ? 'Tomorrow'
          : dayLabel(task.day!).split(' · ').first;
      return t == null ? dayName : '$dayName · $t';
    }
    return t ?? 'Any time today';
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final short = MediaQuery.heightOf(context) <= 780;

    // Derive non-overlapping buckets from either TodayPlan or preview tasks.
    final TodayTask? upNext;
    final List<TodayTask> earlier;
    final List<TodayTask> todayOpen;
    final List<TodayTask> completedToday;
    final int overdueCount;
    final int upcomingCount;
    final int totalToday;
    final bool isFutureUpNext;
    final bool isDayCompleted;

    if (plan != null) {
      upNext = plan.upNext;
      earlier = plan.earlierToday;
      todayOpen = plan.anytimeToday;
      completedToday = plan.completedToday;
      overdueCount = plan.overdue.length;
      upcomingCount = plan.upcomingCount;
      totalToday = plan.totalTodayCount;
      isFutureUpNext = plan.isUpNextFuture;
      isDayCompleted = plan.isDayCompleted;
    } else {
      final open = widget.tasks.where((t) => !t.done).toList();
      final done = widget.tasks.where((t) => t.done).toList();
      upNext = open.isEmpty ? null : open.first;
      earlier = const [];
      todayOpen = open.length > 1 ? open.sublist(1) : const [];
      completedToday = done;
      overdueCount = 0;
      upcomingCount = 0;
      totalToday = widget.tasks.length;
      isFutureUpNext = false;
      isDayCompleted = widget.tasks.isNotEmpty && open.isEmpty;
    }

    final doneCount = completedToday.length;
    final nextTimeLabel = upNext == null
        ? null
        : _formatTicketTime(context, upNext, plan);

    return Stack(
      key: _viewportKey,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            _checkHeroMicVisibility();
            return false;
          },
          child: CustomScrollView(
            controller: _scroll,
            primary: false,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TodayHeader(
                      short: short,
                      name: widget.name,
                      zone: widget.zone,
                      fixedTime: widget.fixedTime,
                      nextTitle: upNext?.title,
                      nextTime: nextTimeLabel,
                    ),
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Lightened Today teal band behind the voice handover stage.
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 76,
                          child: ColoredBox(
                            color: HoneyPot.headerSurface(context),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: HoneyPot.gutter,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: short ? 12 : 14,
                            children: [
                              if (widget.feedback != null) widget.feedback!,
                              VoiceHandoverHero(
                                short: short,
                                micButtonKey: _heroMicKey,
                                onVoice: widget.onVoice,
                                onType: widget.onAdd ?? widget.onType,
                              ),
                              if (upNext != null)
                                TaskTicket(
                                  task: upNext,
                                  short: short,
                                  showMascot: false,
                                  badgeLabel: isFutureUpNext
                                      ? 'UPCOMING'
                                      : 'UP NEXT',
                                  timeLabel: nextTimeLabel,
                                  onOpen: widget.onOpen,
                                  onToggle: widget.onToggle,
                                )
                              else if (earlier.isEmpty && todayOpen.isEmpty)
                                EmptyDay(
                                  finished: isDayCompleted,
                                  overdueCount: overdueCount,
                                  upcomingCount: upcomingCount,
                                  onOpenOverdue: widget.onOpenOverdue,
                                  onOpenUpcoming: widget.onOpenUpcoming,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  HoneyPot.gutter,
                  16,
                  HoneyPot.gutter,
                  88,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      if (overdueCount > 0)
                        _SummaryNavRow(
                          label: 'Overdue',
                          count: overdueCount,
                          urgent: true,
                          onTap: widget.onOpenOverdue ?? widget.onViewAll,
                        ),
                      if (earlier.isNotEmpty)
                        _GroupedSection(
                          title: 'Earlier today',
                          tasks: earlier,
                          highlightTime: true,
                          onOpen: widget.onOpen,
                          onToggle: widget.onToggle,
                        ),
                      if (totalToday > 0)
                        _TodayProgressHeader(
                          done: doneCount,
                          total: totalToday,
                        ),
                      if (todayOpen.isNotEmpty)
                        _GroupedSection(
                          title: null,
                          tasks: todayOpen,
                          onOpen: widget.onOpen,
                          onToggle: widget.onToggle,
                        ),
                      if (completedToday.isNotEmpty)
                        _CompletedSection(
                          tasks: completedToday,
                          expanded: _showCompleted,
                          onToggleExpand: () =>
                              setState(() => _showCompleted = !_showCompleted),
                          onOpen: widget.onOpen,
                          onToggle: widget.onToggle,
                        ),
                      if (totalToday > 0 ||
                          overdueCount > 0 ||
                          upcomingCount > 0)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: PaperButton(
                            'View all',
                            link: true,
                            trailing: true,
                            icon: const PlannerIcon('ArrowRight'),
                            onPressed: widget.onViewAll,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_scrolledPastHero)
          Positioned(
            right: HoneyPot.gutter,
            bottom: 16,
            child: Tooltip(
              message: 'Tap to talk',
              child: Semantics(
                key: const Key('today_floating_mic'),
                button: true,
                label: 'Tap to talk shortcut',
                excludeSemantics: true,
                child: Material(
                  color: HoneyPot.honey,
                  shape: const CircleBorder(
                    side: BorderSide(color: HoneyPot.teal, width: 1.75),
                  ),
                  elevation: 4,
                  shadowColor: HoneyPot.teal.withValues(alpha: 0.25),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap:
                        widget.onVoice ??
                        () => showUnavailable(context, 'Tap to talk'),
                    child: const SizedBox.square(
                      dimension: 56,
                      child: Center(
                        child: Icon(
                          Icons.mic_rounded,
                          size: 26,
                          color: HoneyPot.teal,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryNavRow extends StatelessWidget {
  const _SummaryNavRow({
    required this.label,
    required this.count,
    required this.onTap,
    this.urgent = false,
  });
  final String label;
  final int count;
  final VoidCallback onTap;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final accent = urgent
        ? Theme.of(context).colorScheme.error
        : HoneyPot.ink(context);
    return Semantics(
      button: true,
      label: '$label, $count ${count == 1 ? 'task' : 'tasks'}',
      excludeSemantics: true,
      child: Material(
        color: HoneyPot.groupSurface(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: urgent
                ? accent.withValues(alpha: 0.40)
                : HoneyPot.outlineSoft(context).color,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: HoneyPot.type(16, 700, color: accent),
                    ),
                  ),
                  Text('$count', style: HoneyPot.type(15, 750, color: accent)),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, size: 20, color: accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayProgressHeader extends StatelessWidget {
  const _TodayProgressHeader({required this.done, required this.total});
  final int done, total;

  @override
  Widget build(BuildContext context) {
    final fraction = total == 0 ? 0.0 : done / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Semantics(
              header: true,
              child: Text('Today', style: HoneyPot.type(18, 750)),
            ),
            Text(
              '$done of $total',
              style: HoneyPot.type(14, 600, color: HoneyPot.mutedInk(context)),
            ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 6,
            backgroundColor: HoneyPot.ink(context).withValues(alpha: 0.12),
            color: HoneyPot.honey,
            semanticsLabel: 'Today progress',
            semanticsValue: '${(fraction * 100).round()}%',
          ),
        ),
      ],
    );
  }
}

class _GroupedSection extends StatelessWidget {
  const _GroupedSection({
    required this.title,
    required this.tasks,
    this.highlightTime = false,
    this.onOpen,
    this.onToggle,
  });
  final String? title;
  final List<TodayTask> tasks;
  final bool highlightTime;
  final ValueChanged<TodayTask>? onOpen, onToggle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (title != null)
        Semantics(
          header: true,
          child: Text(
            title!,
            style: HoneyPot.type(
              14,
              700,
              color: highlightTime
                  ? Theme.of(context).colorScheme.error
                  : HoneyPot.mutedInk(context),
            ),
          ),
        ),
      Container(
        decoration: HoneyPot.groupedCard(context, radius: 14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < tasks.length; i++) ...[
              if (i > 0)
                Divider(height: 1, color: HoneyPot.dividerColor(context)),
              CompactTaskRow(
                task: tasks[i],
                grouped: true,
                highlightTime: highlightTime,
                onOpen: onOpen,
                onToggle: onToggle,
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _CompletedSection extends StatelessWidget {
  const _CompletedSection({
    required this.tasks,
    required this.expanded,
    required this.onToggleExpand,
    this.onOpen,
    this.onToggle,
  });
  final List<TodayTask> tasks;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final ValueChanged<TodayTask>? onOpen, onToggle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Semantics(
        button: true,
        expanded: expanded,
        label: 'Completed, ${tasks.length}',
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onToggleExpand,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  Icon(
                    Icons.check,
                    size: 18,
                    color: HoneyPot.mutedInk(context),
                  ),
                  Expanded(
                    child: Text(
                      'Completed',
                      style: HoneyPot.type(
                        15,
                        650,
                        color: HoneyPot.mutedInk(context),
                      ),
                    ),
                  ),
                  Text(
                    '${tasks.length}',
                    style: HoneyPot.type(
                      14,
                      600,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  Icon(
                    expanded ? Icons.keyboard_arrow_down : Icons.chevron_right,
                    size: 20,
                    color: HoneyPot.mutedInk(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (expanded)
        _GroupedSection(
          title: null,
          tasks: tasks,
          onOpen: onOpen,
          onToggle: onToggle,
        ),
    ],
  );
}
