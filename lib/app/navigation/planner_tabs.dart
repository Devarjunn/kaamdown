import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/planner_art.dart';
import '../feature_flags.dart';
import '../theme/honey_pot.dart';
import 'honey_shape.dart';

enum PlannerTab {
  today('Today', 'Sun'),
  ask('Ask', 'Sparkles'),
  tasks('Tasks', 'ListChecks'),
  shared('Shared', 'UsersRound');

  const PlannerTab(this.label, this.icon);
  final String label, icon;

  /// Active navigation order. Shared is appended as a 4th tab only when restored.
  static List<PlannerTab> get visibleTabs =>
      enableShared ? PlannerTab.values : const [today, ask, tasks];
}

/// Labels and hit targets stay still. Only the clipped icon strip animates.
class PlannerTabs extends StatelessWidget {
  const PlannerTabs({
    required this.selected,
    required this.onSelect,
    this.sharedBadgeCount = 0,
    super.key,
  });
  final PlannerTab selected;
  final ValueChanged<PlannerTab> onSelect;
  final int sharedBadgeCount;

  @override
  Widget build(BuildContext context) {
    final instant =
        MediaQuery.disableAnimationsOf(context) ||
        ModalRoute.isCurrentOf(context) == false;
    final large = HoneyPot.largeText(context);
    final tabs = PlannerTab.visibleTabs;
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final showBadge =
              enableShared &&
              sharedBadgeCount > 0 &&
              tabs.contains(PlannerTab.shared);
          return Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final tab in tabs)
                    Expanded(
                      child: Semantics(
                        selected: selected == tab,
                        button: true,
                        label: tab == PlannerTab.shared && sharedBadgeCount > 0
                            ? 'Shared, $sharedBadgeCount ${sharedBadgeCount == 1 ? 'request' : 'requests'} needing your response'
                            : null,
                        child: InkWell(
                          onTap: () => onSelect(tab),
                          borderRadius: BorderRadius.circular(14),
                          focusColor: HoneyPot.vanilla.withValues(alpha: .2),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 72),
                            padding: EdgeInsets.fromLTRB(
                              4,
                              44,
                              4,
                              large ? 14 : 8,
                            ),
                            child: Text(
                              tab.label,
                              textAlign: TextAlign.center,
                              style: HoneyPot.type(
                                14,
                                selected == tab ? 750 : 600,
                                height: 1.25,
                                color: HoneyPot.vanilla,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 4,
                height: 40,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Icons(tabs: tabs, color: HoneyPot.vanilla),
                        // A resized or covered bar starts at rest at its new centre.
                        _Selection(
                          key: ValueKey((width, instant, tabs.length)),
                          width: width,
                          tabs: tabs,
                          selected: selected,
                          instant: instant,
                        ),
                        if (showBadge)
                          Positioned(
                            right: (width / tabs.length) * 0.5 - 24,
                            top: 2,
                            child: _NavBadge(count: sharedBadgeCount),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _NavBadge extends StatelessWidget {
  const _NavBadge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: HoneyPot.brick,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: HoneyPot.vanilla, width: 1.2),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: HoneyPot.type(11, 800, color: HoneyPot.vanilla, height: 1.0),
      ),
    );
  }
}

class _Icons extends StatelessWidget {
  const _Icons({required this.tabs, required this.color});
  final List<PlannerTab> tabs;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final tab in tabs)
        Expanded(
          child: Center(
            child: tab == PlannerTab.ask
                ? Icon(Icons.auto_awesome_rounded, size: 23, color: color)
                : PlannerIcon(tab.icon, size: 23, color: color),
          ),
        ),
    ],
  );
}

class _Selection extends StatefulWidget {
  const _Selection({
    required this.width,
    required this.tabs,
    required this.selected,
    required this.instant,
    super.key,
  });
  final double width;
  final List<PlannerTab> tabs;
  final PlannerTab selected;
  final bool instant;

  double get center {
    final idx = tabs.indexOf(selected);
    final safeIdx = idx < 0 ? 0 : idx;
    return width * (safeIdx + .5) / tabs.length;
  }

  @override
  State<_Selection> createState() => _SelectionState();
}

class _SelectionState extends State<_Selection>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this);
  HoneyJourney? _journey;
  late HoneyShape _rest;

  @override
  void initState() {
    super.initState();
    _rest = HoneyShape.atRest(widget.center);
  }

  HoneyShape get _visible => _journey?.at(_controller.value) ?? _rest;

  @override
  void didUpdateWidget(_Selection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected == widget.selected) return;
    if (widget.instant) {
      _rest = HoneyShape.atRest(widget.center);
      return;
    }
    // Sample before resetting the clock so even a mid-pull reversal is continuous.
    _journey = HoneyJourney(_visible, widget.center);
    final oldIdx = widget.tabs.indexOf(oldWidget.selected);
    final newIdx = widget.tabs.indexOf(widget.selected);
    final steps = (oldIdx - newIdx).abs();
    _controller.duration = Duration(
      milliseconds: 360 + (steps > 1 ? (steps - 1) * 55 : 0),
    );
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: ColoredBox(
      color: HoneyPot.honey,
      child: _Icons(tabs: widget.tabs, color: HoneyPot.teal),
    ),
    builder: (context, child) =>
        ClipPath(clipper: _HoneyClip(_visible), child: child),
  );
}

class _HoneyClip extends CustomClipper<Path> {
  const _HoneyClip(this.shape);
  final HoneyShape shape;

  @override
  Path getClip(Size size) => shape.path(size.height / 2);

  @override
  bool shouldReclip(_HoneyClip oldClipper) => shape != oldClipper.shape;
}
