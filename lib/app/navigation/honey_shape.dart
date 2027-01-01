import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Each rim runs left to right. Every three points after the first describe
/// two control handles and the end of one cubic Bézier curve.
class HoneyShape {
  const HoneyShape(this.top, this.bottom);

  final List<Offset> top;
  final List<Offset> bottom;

  static HoneyShape atRest(double center) => _rest._place(center, 1, 1);

  double get center => (top.first.dx + top.last.dx) / 2;

  HoneyShape _place(double x, double direction, double stretch) {
    List<Offset> move(List<Offset> rim) {
      // Reversing the handles after a mirror keeps matching points aligned.
      final points = direction < 0 ? rim.reversed : rim;
      return [
        for (final point in points)
          Offset(x + point.dx * direction * stretch, point.dy),
      ];
    }

    return HoneyShape(move(top), move(bottom));
  }

  HoneyShape _mix(HoneyShape target, double t) {
    List<Offset> mix(List<Offset> a, List<Offset> b) => [
      for (var i = 0; i < a.length; i++) Offset.lerp(a[i], b[i], t)!,
    ];
    return HoneyShape(mix(top, target.top), mix(bottom, target.bottom));
  }

  Path path(double y) {
    final outline = Path()..moveTo(top.first.dx, top.first.dy + y);
    void curve(Offset a, Offset b, Offset end) {
      outline.cubicTo(a.dx, a.dy + y, b.dx, b.dy + y, end.dx, end.dy + y);
    }

    for (var i = 1; i < top.length; i += 3) {
      curve(top[i], top[i + 1], top[i + 2]);
    }
    for (var i = bottom.length - 2; i >= 2; i -= 3) {
      curve(bottom[i], bottom[i - 1], bottom[i - 2]);
    }
    return outline..close();
  }
}

/// Port of navigation/honey.ts. Build the five poses once per tab change.
class HoneyJourney {
  HoneyJourney._(this._poses);
  final List<HoneyShape> _poses;
  static const _stops = [0.0, .22, .50, .78, 1.0];

  factory HoneyJourney(HoneyShape start, double destination) {
    final distance = destination - start.center;
    final direction = distance < 0 ? -1.0 : 1.0;
    // A reversal close to the destination needs less stretch.
    final strength = math.min(1.0, distance.abs() / 104);
    final length = 1.0 + math.min(.48, distance.abs() / 500);
    final pullCenter = start.center + direction * (29 * length - 28);
    final travelCenter = start.center + distance * .6;
    final end = HoneyShape.atRest(destination);
    return HoneyJourney._([
      start,
      start._mix(_pull._place(pullCenter, direction, length), strength),
      HoneyShape.atRest(travelCenter)
          ._mix(_travel._place(travelCenter, direction, length), strength),
      end._mix(
        _gather._place(destination + direction * 2.5, direction, 1),
        strength,
      ),
      end,
    ]);
  }

  HoneyShape at(double time) {
    if (time <= 0) return _poses.first;
    if (time >= 1) return _poses.last;
    final i = _stops.indexWhere((stop) => stop > time) - 1;
    var t = (time - _stops[i]) / (_stops[i + 1] - _stops[i]);
    if (i == 0) t = math.pow(t, 1.6).toDouble();
    if (i == 3) t = 1 - (1 - t) * (1 - t);
    return _poses[i]._mix(_poses[i + 1], t);
  }
}

// Original control points relative to the icon centre in the recovered export.
const _rest = HoneyShape(
  [
    Offset(-28, 1),
    Offset(-28, -9),
    Offset(-20, -15),
    Offset(-12, -16),
    Offset(-7, -17),
    Offset(-3, -17),
    Offset(1, -17),
    Offset(7, -17),
    Offset(11, -16),
    Offset(15, -15),
    Offset(23, -13),
    Offset(28, -8),
    Offset(28, 1),
  ],
  [
    Offset(-28, 1),
    Offset(-28, 9),
    Offset(-23, 14),
    Offset(-15, 16),
    Offset(-10, 17),
    Offset(-5, 17),
    Offset(0, 16.5),
    Offset(6, 16),
    Offset(10, 16),
    Offset(15, 15),
    Offset(24, 14),
    Offset(28, 9),
    Offset(28, 1),
  ],
);

const _pull = HoneyShape(
  [
    Offset(-29, 1),
    Offset(-29, -8),
    Offset(-23, -14),
    Offset(-13, -15),
    Offset(-7, -16),
    Offset(-2, -14),
    Offset(5, -13),
    Offset(12, -12),
    Offset(17, -14),
    Offset(23, -14),
    Offset(32, -14),
    Offset(39, -9),
    Offset(39, 0),
  ],
  [
    Offset(-29, 1),
    Offset(-29, 10),
    Offset(-23, 14),
    Offset(-14, 15),
    Offset(-8, 16),
    Offset(-2, 15),
    Offset(5, 13),
    Offset(11, 11),
    Offset(17, 14),
    Offset(23, 14),
    Offset(32, 14),
    Offset(39, 8),
    Offset(39, 0),
  ],
);

const _travel = HoneyShape(
  [
    Offset(-44, 0),
    Offset(-44, -7),
    Offset(-39, -10),
    Offset(-32, -10),
    Offset(-25, -10),
    Offset(-22, -4),
    Offset(-14, -4),
    Offset(-5, -4),
    Offset(0, -17),
    Offset(15, -17),
    Offset(29, -17),
    Offset(39, -11),
    Offset(39, 0),
  ],
  [
    Offset(-44, 0),
    Offset(-44, 7),
    Offset(-39, 10),
    Offset(-32, 10),
    Offset(-24, 10),
    Offset(-22, 4),
    Offset(-14, 4),
    Offset(-3, 4),
    Offset(1, 16),
    Offset(15, 16),
    Offset(29, 16),
    Offset(39, 10),
    Offset(39, 0),
  ],
);

const _gather = HoneyShape(
  [
    Offset(-41, 1),
    Offset(-41, -5),
    Offset(-35, -8),
    Offset(-28, -9),
    Offset(-18, -10),
    Offset(-13, -14),
    Offset(-6, -16),
    Offset(1, -18),
    Offset(10, -18),
    Offset(16, -16),
    Offset(24, -14),
    Offset(28, -9),
    Offset(28, 0),
  ],
  [
    Offset(-41, 1),
    Offset(-41, 6),
    Offset(-35, 8),
    Offset(-28, 8),
    Offset(-18, 8),
    Offset(-13, 13),
    Offset(-6, 15),
    Offset(1, 17),
    Offset(10, 17),
    Offset(16, 15),
    Offset(24, 13),
    Offset(28, 9),
    Offset(28, 0),
  ],
);
