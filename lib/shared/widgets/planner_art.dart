import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../features/mascot/mascot_art.dart';

/// Decorative Lucide glyphs. The surrounding control supplies the spoken name.
class PlannerIcon extends StatelessWidget {
  const PlannerIcon(this.name, {this.size = 18, this.color, super.key});
  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icons/$name.png',
    width: size,
    height: size,
    color:
        color ??
        DefaultTextStyle.of(context).style.color ??
        HoneyPot.ink(context),
    excludeFromSemantics: true,
  );
}

/// Renders the exact Kaamdown mascot head logo from ../svg/mascot_mini.svg.
class Sparrow extends StatelessWidget {
  const Sparrow({this.size = 40, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: const _MascotMiniPainter(),
    ),
  );
}

class _MascotMiniPainter extends CustomPainter {
  const _MascotMiniPainter();

  static final _eyeLeft = Rect.fromCenter(
    center: const Offset(110, 95),
    width: 18,
    height: 26,
  );
  static final _eyeRight = Rect.fromCenter(
    center: const Offset(146, 95),
    width: 18,
    height: 26,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final fit = math.min(size.width, size.height) / 256.0;
    canvas.save();
    canvas.translate(
      (size.width - 256.0 * fit) * 0.5,
      (size.height - 256.0 * fit) * 0.5,
    );
    canvas.scale(fit, fit);
    // Exact mascot_mini.svg transform: translate(128, 151) scale(1.25) translate(-128, -94)
    canvas.translate(128, 151);
    canvas.scale(1.25, 1.25);
    canvas.translate(-128, -94);

    // Antenna
    canvas.drawPath(MascotArt.antennaStem, MascotArt.fillGold);
    canvas.drawPath(MascotArt.antennaStem, MascotArt.strokeInk75);
    canvas.drawCircle(const Offset(128, 27), 12, MascotArt.fillCoral);
    canvas.drawCircle(const Offset(128, 27), 12, MascotArt.strokeInk75);

    // Ears
    canvas.drawCircle(const Offset(62, 98), 23, MascotArt.fillGold);
    canvas.drawCircle(const Offset(62, 98), 23, MascotArt.strokeInk75);
    canvas.drawCircle(const Offset(64, 98), 11, MascotArt.fillCream);
    canvas.drawCircle(const Offset(64, 98), 11, MascotArt.strokeInk60);

    canvas.drawCircle(const Offset(194, 98), 23, MascotArt.fillGold);
    canvas.drawCircle(const Offset(194, 98), 23, MascotArt.strokeInk75);
    canvas.drawCircle(const Offset(192, 98), 11, MascotArt.fillCream);
    canvas.drawCircle(const Offset(192, 98), 11, MascotArt.strokeInk60);

    // Head & cream face mask
    canvas.drawPath(MascotArt.headBase, MascotArt.fillGold);
    canvas.drawPath(MascotArt.headBase, MascotArt.strokeInk75);
    canvas.drawPath(MascotArt.faceMask, MascotArt.fillCream);
    canvas.drawPath(MascotArt.faceMask, MascotArt.strokeInk60);

    // Eyes & cat smile
    canvas.drawOval(_eyeLeft, MascotArt.fillInk);
    canvas.drawOval(_eyeRight, MascotArt.fillInk);
    canvas.drawPath(MascotArt.mouthCatSmile, MascotArt.strokeInk50);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MascotMiniPainter oldDelegate) => false;
}

class Wordmark extends StatelessWidget {
  const Wordmark({this.color, super.key});

  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    'Kaamdown',
    style: HoneyPot.type(
      18,
      850,
      color: color ?? HoneyPot.vanilla,
      spacing: -.36,
    ),
  );
}
