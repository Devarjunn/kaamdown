import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/navigation/wind_up_menu.dart';
import '../../../app/theme/honey_pot.dart';
import '../../../shared/widgets/planner_art.dart';

/// Time-aware calm greeting with natural fallback when display name is unset.
String timeAwareGreeting(int hour, String? name) {
  final prefix = switch (hour) {
    >= 5 && < 12 => 'Good morning',
    >= 12 && < 17 => 'Good afternoon',
    >= 17 && < 22 => 'Good evening',
    _ => 'Hello',
  };
  final trimmed = name?.trim();
  if (trimmed == null || trimmed.isEmpty) return prefix;
  return '$prefix, $trimmed';
}

class TodayHeader extends StatefulWidget {
  const TodayHeader({
    required this.short,
    this.name,
    this.fixedTime,
    this.zone,
    this.nextTitle,
    this.nextTime,
    super.key,
  });
  final bool short;
  final String? name, zone, nextTitle, nextTime;
  final DateTime? fixedTime;

  @override
  State<TodayHeader> createState() => _TodayHeaderState();
}

class _TodayHeaderState extends State<TodayHeader> {
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _readClock();
    _lifecycle = AppLifecycleListener(
      onResume: _refresh,
      onPause: () => _timer?.cancel(),
    );
  }

  @override
  void didUpdateWidget(TodayHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fixedTime != oldWidget.fixedTime) _readClock();
  }

  void _refresh() => setState(_readClock);

  void _readClock() {
    _timer?.cancel();
    _now = widget.fixedTime ?? DateTime.now();
    if (widget.fixedTime == null) {
      // Refresh greeting/date at the next hour boundary while mounted.
      final nextHour = DateTime(_now.year, _now.month, _now.day, _now.hour + 1);
      _timer = Timer(nextHour.difference(_now), _refresh);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const ink = HoneyPot.vanilla;
    const english = DefaultMaterialLocalizations();
    final weekday = english.formatFullDate(_now).split(',').first;
    final month = english.formatMonthYear(_now).split(' ').first;
    final date = '$weekday, ${_now.day} $month';
    final greeting = timeAwareGreeting(_now.hour, widget.name);
    return ColoredBox(
      color: HoneyPot.headerSurface(context),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          HoneyPot.gutter,
          widget.short ? 12 : 16,
          HoneyPot.gutter,
          widget.short ? 10 : 14,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  const Wordmark(),
                  WindUpMenu(
                    compact: true,
                    onHeader: true,
                    nextTitle: widget.nextTitle,
                    nextTime: widget.nextTime,
                  ),
                ],
              ),
            ),
            SizedBox(height: widget.short ? 8 : 12),
            Semantics(
              header: true,
              child: Text(
                greeting,
                style: HoneyPot.type(
                  26,
                  800,
                  color: ink,
                  height: 1.2,
                  spacing: -.5,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              date,
              style: HoneyPot.type(14, 550, color: ink.withValues(alpha: 0.90)),
            ),
          ],
        ),
      ),
    );
  }
}
