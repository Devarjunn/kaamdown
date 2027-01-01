// Strict civil calendar math, clock/daypart helpers, quiet hours, and collision detection.
// Pure Dart — never relies on DateTime.parse overflow coercion.

import 'router_models.dart';

class CivilDate implements Comparable<CivilDate> {
  const CivilDate(this.year, this.month, this.day);
  final int year;
  final int month;
  final int day;

  static CivilDate? parseStrict(String iso) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(iso.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final dt = DateTime.utc(y, mo, d);
    if (dt.year != y || dt.month != mo || dt.day != d) return null;
    return CivilDate(y, mo, d);
  }

  DateTime get _utc => DateTime.utc(year, month, day);

  /// ISO weekday: 1 = Monday .. 7 = Sunday.
  int get weekday => _utc.weekday;

  CivilDate addDays(int delta) {
    final dt = DateTime.utc(year, month, day + delta);
    return CivilDate(dt.year, dt.month, dt.day);
  }

  int daysUntil(CivilDate other) => other._utc.difference(_utc).inDays;

  String toIso() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  int compareTo(CivilDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) =>
      other is CivilDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

int? parseClockMinutes(String? hhmm) {
  if (hhmm == null) return null;
  final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(hhmm.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return h * 60 + min;
}

String formatMinutes(int minutes) {
  final wrapped = ((minutes % 1440) + 1440) % 1440;
  final h = wrapped ~/ 60;
  final m = wrapped % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

bool isInQuietHours(int minute, RouterQuietHours q) {
  final s = parseClockMinutes(q.start);
  final e = parseClockMinutes(q.end);
  if (s == null || e == null || s == e) return false;
  return s < e ? (minute >= s && minute < e) : (minute >= s || minute < e);
}

/// Elapsed minute difference `(bDay, bMin) - (aDay, aMin)` using civil day math.
int elapsedMinutesBetween(CivilDate aDay, int aMin, CivilDate bDay, int bMin) =>
    aDay.daysUntil(bDay) * 1440 + (bMin - aMin);

class DaypartSpec {
  const DaypartSpec({
    required this.name,
    required this.startMin,
    required this.endMin,
    required this.suggestions,
    this.bindsToday = false,
  });

  final String name;
  final int startMin;
  final int endMin;
  final List<int> suggestions;
  final bool bindsToday;
}

const daypartSpecs = <String, DaypartSpec>{
  'morning': DaypartSpec(
    name: 'morning',
    startMin: 5 * 60,
    endMin: 12 * 60,
    suggestions: [7 * 60, 8 * 60, 9 * 60],
  ),
  'afternoon': DaypartSpec(
    name: 'afternoon',
    startMin: 12 * 60,
    endMin: 17 * 60,
    suggestions: [13 * 60, 14 * 60 + 30, 16 * 60],
  ),
  'evening': DaypartSpec(
    name: 'evening',
    startMin: 17 * 60,
    endMin: 20 * 60,
    suggestions: [17 * 60, 18 * 60, 19 * 60],
  ),
  'night': DaypartSpec(
    name: 'night',
    startMin: 20 * 60,
    endMin: 24 * 60,
    suggestions: [20 * 60, 21 * 60, 22 * 60],
  ),
  'tonight': DaypartSpec(
    name: 'tonight',
    startMin: 20 * 60,
    endMin: 24 * 60,
    suggestions: [20 * 60, 21 * 60, 22 * 60],
    bindsToday: true,
  ),
  'after_lunch': DaypartSpec(
    name: 'after_lunch',
    startMin: 13 * 60,
    endMin: 16 * 60,
    suggestions: [13 * 60 + 30, 14 * 60, 15 * 60],
  ),
  'eod': DaypartSpec(
    name: 'eod',
    startMin: 17 * 60,
    endMin: 21 * 60,
    suggestions: [17 * 60, 18 * 60, 20 * 60],
  ),
  'before_midnight': DaypartSpec(
    name: 'before_midnight',
    startMin: 20 * 60,
    endMin: 24 * 60,
    suggestions: [21 * 60, 22 * 60, 23 * 60 + 30],
  ),
};

class CollisionResult {
  const CollisionResult({this.exactIds = const [], this.nearbyIds = const []});
  final List<String> exactIds;
  final List<String> nearbyIds;
}

/// Checks open, dated, timed personal rows for exact-minute matches and nearby starts (<= 30m).
CollisionResult findCollisions({
  required CivilDate targetDay,
  required int targetMin,
  required List<RouterTask> tasks,
  String? excludeTaskId,
  int nearbyGapMinutes = 30,
}) {
  final exact = <String>[];
  final nearby = <String>[];
  for (final t in tasks) {
    if (t.done || t.id == excludeTaskId) continue;
    final td = t.day == null ? null : CivilDate.parseStrict(t.day!);
    final tm = parseClockMinutes(t.time);
    if (td == null || tm == null) continue;
    final gap = elapsedMinutesBetween(td, tm, targetDay, targetMin).abs();
    if (gap == 0) {
      exact.add(t.id);
    } else if (gap <= nearbyGapMinutes) {
      nearby.add(t.id);
    }
  }
  return CollisionResult(exactIds: exact, nearbyIds: nearby);
}

List<RouterSuggestion> buildDaypartSuggestions({
  required DaypartSpec spec,
  required CivilDate targetDay,
  required CivilDate today,
  required int nowMin,
}) {
  final out = <RouterSuggestion>[];
  final isToday = targetDay == today;
  for (final m in spec.suggestions) {
    if (!isToday || m > nowMin) {
      out.add(RouterSuggestion(day: targetDay.toIso(), time: formatMinutes(m)));
    }
  }
  if (out.isEmpty && isToday && nowMin < spec.endMin) {
    final nextQuarter = ((nowMin ~/ 15) + 1) * 15;
    if (nextQuarter < spec.endMin) {
      out.add(
        RouterSuggestion(
          day: targetDay.toIso(),
          time: formatMinutes(nextQuarter),
        ),
      );
    }
  }
  return out;
}

/// Returns next strictly future occurrences of a 1..12 ambiguous clock in chronological order.
List<RouterSuggestion> buildAmbiguousClockSuggestions({
  required int hour12,
  required int minute,
  required CivilDate today,
  required int nowMin,
  CivilDate? fixedDay,
}) {
  final hAm = hour12 == 12 ? 0 : hour12;
  final hPm = hour12 == 12 ? 12 : hour12 + 12;
  final mAm = hAm * 60 + minute;
  final mPm = hPm * 60 + minute;

  if (fixedDay != null) {
    final out = <RouterSuggestion>[];
    if (fixedDay.compareTo(today) > 0 || mAm > nowMin) {
      out.add(
        RouterSuggestion(day: fixedDay.toIso(), time: formatMinutes(mAm)),
      );
    }
    if (fixedDay.compareTo(today) > 0 || mPm > nowMin) {
      out.add(
        RouterSuggestion(day: fixedDay.toIso(), time: formatMinutes(mPm)),
      );
    }
    return out;
  }

  final cAmDay = mAm > nowMin ? today : today.addDays(1);
  final cPmDay = mPm > nowMin ? today : today.addDays(1);
  final pair = [(cAmDay, mAm), (cPmDay, mPm)]
    ..sort((a, b) {
      final dc = a.$1.compareTo(b.$1);
      return dc != 0 ? dc : a.$2.compareTo(b.$2);
    });
  return [
    for (final item in pair)
      RouterSuggestion(day: item.$1.toIso(), time: formatMinutes(item.$2)),
  ];
}

/// Resolves `next <weekday>` to the first strictly future occurrence and +7 days.
List<String> nextWeekdayPair(CivilDate today, int targetIsoWeekday) {
  var diff = targetIsoWeekday - today.weekday;
  if (diff <= 0) diff += 7;
  final first = today.addDays(diff);
  final second = first.addDays(7);
  return [first.toIso(), second.toIso()];
}

/// Resolves `this <weekday>` / bare `<weekday>` to first occurrence on or after today.
CivilDate thisWeekday(CivilDate today, int targetIsoWeekday) {
  var diff = targetIsoWeekday - today.weekday;
  if (diff < 0) diff += 7;
  return today.addDays(diff);
}

String prettyDayLabel(String iso, CivilDate today) {
  final d = CivilDate.parseStrict(iso);
  if (d == null) return iso;
  final diff = today.daysUntil(d);
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  const months = [
    '',
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${months[d.month]}';
}

String prettyClockLabel(String hhmm) {
  final m = parseClockMinutes(hhmm);
  if (m == null) return hhmm;
  final h = m ~/ 60;
  final min = m % 60;
  final period = h >= 12 ? 'PM' : 'AM';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${min.toString().padLeft(2, '0')} $period';
}
