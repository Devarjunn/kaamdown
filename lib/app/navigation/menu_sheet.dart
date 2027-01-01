import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/insights/insights_dashboard.dart';
import '../../features/mascot/mascot_widget.dart';
import '../../features/settings/device_profile.dart';
import '../../features/settings/profile_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/tasks/personal_schedule.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/planner_art.dart';
import '../theme/honey_pot.dart';
import 'knob.dart';

class MenuSheet extends StatefulWidget {
  const MenuSheet({
    this.onEmpty,
    this.onOpenNext,
    required this.nextTitle,
    required this.nextTime,
    required this.animation,
    required this.turnEnd,
    required this.still,
    super.key,
  });
  final String? nextTitle, nextTime;
  final VoidCallback? onEmpty, onOpenNext;
  final Animation<double> animation;
  final double turnEnd;
  final bool still;

  @override
  State<MenuSheet> createState() => _MenuSheetState();
}

class _MenuSheetState extends State<MenuSheet> {
  static const _perchInset = 50.0;
  static const _shakeChannel = EventChannel('kaamdown/shake');

  // CurvedAnimation retains the current curve if Back interrupts an opening.
  late final _unfold = CurvedAnimation(
    parent: widget.animation,
    curve: Interval(widget.turnEnd, 1, curve: const Cubic(.16, .64, .3, 1)),
    reverseCurve: Interval(widget.turnEnd, 1, curve: Curves.easeOut),
  );
  final _tripCount = ValueNotifier<int>(0);
  StreamSubscription<dynamic>? _shakeSub;

  @override
  void initState() {
    super.initState();
    try {
      _shakeSub = _shakeChannel.receiveBroadcastStream().listen(
        (_) => _tripCount.value++,
        onError: (Object _) {},
      );
    } on MissingPluginException {
      // Tests / non-Android platforms skip shake detection cleanly.
    }
  }

  @override
  void dispose() {
    unawaited(_shakeSub?.cancel());
    _tripCount.dispose();
    _unfold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final large = HoneyPot.largeText(context);
    final narrow = MediaQuery.widthOf(context) <= 370;
    final short = MediaQuery.heightOf(context) <= 570;
    final fixedRail = large || MediaQuery.heightOf(context) <= 480;
    final rail = _CloseRail(still: widget.still);
    final alignedRail = _CloseRail(still: widget.still, topInset: _perchInset);
    final time = widget.nextTime ?? '';
    final summary = widget.nextTitle == null
        ? widget.onEmpty == null
              ? 'Your day at a glance'
              : 'No upcoming timed tasks'
        : 'Up next · Personal: \u2068${widget.nextTitle}\u2069${time.isEmpty ? "" : " · $time"}';
    final leaves = _Leaves(tripSignal: _tripCount);
    final paper = widget.still
        ? leaves
        : ClipRect(
            child: SlideTransition(
              position: Tween(
                begin: const Offset(1, 0),
                end: Offset.zero,
              ).animate(_unfold),
              child: leaves,
            ),
          );

    final mechanism = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: paper),
          const _Hinge(topInset: _perchInset),
          if (!fixedRail) SizedBox(width: narrow ? 62 : 70, child: alignedRail),
        ],
      ),
    );

    // One page-level scroll fallback only when content exceeds the screen at extreme sizes.
    final content = LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _MenuHeader(
                    onEmpty: widget.onEmpty,
                    onOpenNext: widget.onOpenNext,
                    summary: summary,
                    short: short,
                    fixedRail: fixedRail,
                  ),
                  SizedBox(height: short ? 8 : 20),
                  Padding(
                    padding: EdgeInsets.only(left: large ? 12 : 20),
                    child: mechanism,
                  ),
                  const Spacer(),
                  SizedBox(height: short ? 16 : 28),
                ],
              ),
            ),
          ),
        );
      },
    );

    return Semantics(
      namesRoute: true,
      label: 'Menu',
      child: Material(
        color: HoneyPot.teal,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(right: fixedRail ? 92 : 0, child: content),
              if (fixedRail)
                Positioned(right: 0, top: 0, bottom: 0, width: 92, child: rail),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuHeader extends StatelessWidget {
  const _MenuHeader({
    required this.onEmpty,
    required this.onOpenNext,
    required this.summary,
    required this.short,
    required this.fixedRail,
  });
  final String summary;
  final VoidCallback? onEmpty, onOpenNext;
  final bool short, fixedRail;

  @override
  Widget build(BuildContext context) {
    final tap = onOpenNext ?? onEmpty;
    final label = onOpenNext != null
        ? summary
        : onEmpty != null
        ? '$summary · View Personal tasks'
        : summary;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        short ? 14 : 20,
        fixedRail ? 12 : 20,
        short ? 8 : 14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: fixedRail || short ? 10 : 14,
        children: [
          const Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [Sparrow(size: 30), Wordmark()],
          ),
          tap != null
              ? PaperButton(label, inverse: true, onPressed: tap)
              : Text(
                  label,
                  style: HoneyPot.type(
                    short ? 14 : 15,
                    650,
                    color: HoneyPot.vanilla,
                  ),
                ),
        ],
      ),
    );
  }
}

/// UI-02: Exactly four destinations fitted without an inner scroll area.
/// Order: Search, Insights, Profile, Settings.
class _Leaves extends StatelessWidget {
  const _Leaves({this.tripSignal});
  final ValueNotifier<int>? tripSignal;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      const Padding(
        padding: EdgeInsets.only(top: _MenuSheetState._perchInset),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: HoneyPot.ochre,
            borderRadius: BorderRadius.horizontal(left: Radius.circular(20)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              _Leaf('Search', 'Search', first: true),
              _Leaf('Insights', 'BarChart3'),
              _Leaf('Profile', 'UserRound'),
              _Leaf('Settings', 'Settings', last: true),
            ],
          ),
        ),
      ),
      Positioned(
        right: 14,
        top: 0,
        child: MascotWidget(
          state: MascotState.idle,
          size: 64,
          tripSignal: tripSignal,
          semanticLabel: 'Play with Kaamdown mascot',
        ),
      ),
    ],
  );
}

class _Leaf extends StatelessWidget {
  const _Leaf(this.title, this.icon, {this.first = false, this.last = false});
  final String title, icon;
  final bool first, last;

  void _open(BuildContext context) {
    final profile = ProfileScope.of(context);
    final personal = context.getInheritedWidgetOfExactType<PersonalScope>();
    switch (title) {
      case 'Search':
        if (personal?.openSearch != null) {
          Navigator.pop(context);
          personal!.openSearch!();
        } else {
          showUnavailable(context, title);
        }
      case 'Insights':
        if (personal?.openInsights != null) {
          Navigator.pop(context);
          personal!.openInsights!();
        } else if (personal != null && personal.schedule.tasks != null) {
          Navigator.of(context).pushReplacement<void, void>(
            MaterialPageRoute<void>(
              builder: (_) => InsightsPage(
                tasks: personal.schedule.tasks!,
                today: personal.schedule.day,
              ),
            ),
          );
        } else {
          showUnavailable(context, title);
        }
      case 'Profile':
        if (profile != null) {
          Navigator.of(context).pushReplacement<void, void>(
            MaterialPageRoute<void>(
              builder: (_) => personal == null
                  ? const ProfilePage()
                  : PersonalScope(
                      schedule: personal.schedule,
                      openTasks: personal.openTasks,
                      openFilter: personal.openFilter,
                      openInsights: personal.openInsights,
                      openSearch: personal.openSearch,
                      openShared: personal.openShared,
                      openTask: personal.openTask,
                      child: const ProfilePage(),
                    ),
            ),
          );
        } else {
          showUnavailable(context, title);
        }
      case 'Settings':
        if (profile != null) {
          Navigator.of(context).pushReplacement<void, void>(
            MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
          );
        } else {
          showUnavailable(context, title);
        }
      default:
        showUnavailable(context, title);
    }
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.widthOf(context) <= 370;
    final short = MediaQuery.heightOf(context) <= 570;
    final glyphColor = first ? HoneyPot.teal : HoneyPot.ink(context);
    final glyph = Container(
      width: narrow ? 34 : 38,
      height: narrow ? 34 : 38,
      alignment: Alignment.center,
      decoration: HoneyPot.paper(
        context,
        10,
      ).copyWith(color: first ? HoneyPot.honey : HoneyPot.surface(context)),
      child: switch (icon) {
        'Search' => Icon(Icons.search, size: 20, color: glyphColor),
        'Settings' => Icon(
          Icons.settings_outlined,
          size: 20,
          color: glyphColor,
        ),
        'BarChart3' => Icon(
          Icons.insights_outlined,
          size: 20,
          color: glyphColor,
        ),
        _ => PlannerIcon(icon, size: 20, color: glyphColor),
      },
    );
    final description = Text(
      title,
      softWrap: true,
      style: HoneyPot.type(17, 750, height: 1.2),
    );
    const arrow = PlannerIcon('ChevronRight', size: 19);
    return Semantics(
      button: true,
      child: Material(
        color: HoneyPot.surface(context),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: HoneyPot.outline(context),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(first ? 20 : 0),
            bottomLeft: Radius.circular(last ? 20 : 0),
          ),
        ),
        child: InkWell(
          onTap: () => _open(context),
          highlightColor: HoneyPot.accentPanel(context),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsets.fromLTRB(
              narrow ? 12 : 16,
              short ? 10 : 12,
              narrow ? 8 : 12,
              short ? 10 : 12,
            ),
            child: Row(
              spacing: narrow ? 8 : 12,
              children: [
                glyph,
                Expanded(child: description),
                arrow,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Hinge extends StatelessWidget {
  const _Hinge({this.topInset = 0});
  final double topInset;
  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    margin: EdgeInsets.only(top: topInset),
    decoration: const BoxDecoration(
      color: HoneyPot.ochre,
      border: Border.symmetric(horizontal: HoneyPot.edge),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        for (var i = 0; i < 2; i++) Container(height: 12, color: HoneyPot.teal),
      ],
    ),
  );
}

class _CloseRail extends StatelessWidget {
  const _CloseRail({required this.still, this.topInset = 0});
  final bool still;
  final double topInset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: topInset),
    child: Semantics(
      button: true,
      label: 'Close menu',
      child: Material(
        color: HoneyPot.honey,
        child: InkWell(
          autofocus: true,
          onTap: () => Navigator.pop(context),
          child: Container(
            decoration: const BoxDecoration(
              border: Border(left: HoneyPot.edge),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                RotatedBox(quarterTurns: still ? 0 : 1, child: const Knob()),
                Text(
                  'Close',
                  style: HoneyPot.type(14, 750, color: HoneyPot.teal),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
