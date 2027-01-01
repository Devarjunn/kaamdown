import 'package:material_ui/material_ui.dart';

import '../theme/honey_pot.dart';

/// The recovered winder face, drawn in its original 28 × 28 coordinate space.
class Knob extends StatelessWidget {
  const Knob({super.key});
  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size.square(28), painter: _KnobPainter());
}

class _KnobPainter extends CustomPainter {
  const _KnobPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const centre = Offset(14, 14);
    final rim = Paint()
      ..color = HoneyPot.teal
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75;
    canvas.drawCircle(centre, 12, Paint()..color = HoneyPot.honey);
    canvas.drawCircle(centre, 12, rim);
    rim
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(14, 3), const Offset(14, 10.5), rim);
    canvas.drawLine(const Offset(14, 17.5), const Offset(14, 25), rim);
    canvas.drawCircle(centre, 2.3, Paint()..color = HoneyPot.vanilla);
  }

  @override
  bool shouldRepaint(_KnobPainter oldDelegate) => false;
}
