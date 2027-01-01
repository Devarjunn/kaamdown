import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Official four-color Google "G" logo mark rendered in pure vector paths.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({this.size = 20, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(size),
      painter: const _GoogleLogoPainter(),
    ),
  );
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  static const _blue = Color(0xFF4285F4);
  static const _red = Color(0xFFEA4335);
  static const _yellow = Color(0xFFFBBC05);
  static const _green = Color(0xFF34A853);

  static double _rad(double deg) => deg * math.pi / 180.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);
    final strokeW = w * 0.20;
    final radius = (w - strokeW) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    Paint arcPaint(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.butt
      ..isAntiAlias = true;

    // Red top-left arc
    canvas.drawArc(rect, _rad(215), _rad(100), false, arcPaint(_red));
    // Yellow left arc
    canvas.drawArc(rect, _rad(145), _rad(70), false, arcPaint(_yellow));
    // Green bottom arc
    canvas.drawArc(rect, _rad(45), _rad(100), false, arcPaint(_green));
    // Blue right-bottom arc
    canvas.drawArc(rect, _rad(-10), _rad(55), false, arcPaint(_blue));

    // Blue horizontal crossbar reaching to the right edge.
    final barH = strokeW * 0.96;
    final barRect = Rect.fromLTRB(
      center.dx - w * 0.02,
      center.dy - barH / 2,
      w * 0.985,
      center.dy + barH / 2,
    );
    canvas.drawRect(barRect, Paint()..color = _blue);
  }

  @override
  bool shouldRepaint(_GoogleLogoPainter oldDelegate) => false;
}
