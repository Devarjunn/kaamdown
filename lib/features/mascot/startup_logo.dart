import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import 'mascot_art.dart';

/// Pure Flutter native animated startup logo ported faithfully from
/// `../svg/kaamdown_startup_logo.svg` (420x430 canonical viewBox).
///
/// Features:
/// - Exact wordmark ("Kaam" in #15545B + "down" in #DE6B4D) above the perch bar.
/// - Animated mint (#6EC5B8) progress bar sweeping inside the perch bar (x:66, y:128, w:288, h:12).
/// - Pendulum monkey hanging from tail hook (210, 134), rocking -7°..+7° on a ~2.2s ease-in-out loop.
/// - Subtle secondary lag/sway on dangling arms and antenna, plus pulsing/rotating dashed mint ring.
/// - Single tight RepaintBoundary, zero per-frame setState(), full reduced-motion & disposal safety.
class KaamdownStartupLogo extends StatefulWidget {
  const KaamdownStartupLogo({
    this.width = 252,
    this.progress,
    this.backgroundColor = const Color(0xFFFAF6EE),
    this.semanticLabel = 'Kaamdown loading',
    super.key,
  });

  final double width;

  /// Optional determinate progress (0.0..1.0). When null, runs a smooth looping sweep.
  final double? progress;
  final Color? backgroundColor;
  final String semanticLabel;

  /// Canonical aspect ratio of `kaamdown_startup_logo.svg` (420 / 430).
  static const double aspectRatio = 420.0 / 430.0;
  static const Color warmCream = Color(0xFFFAF6EE);

  @override
  State<KaamdownStartupLogo> createState() => _KaamdownStartupLogoState();
}

class _KaamdownStartupLogoState extends State<KaamdownStartupLogo>
    with TickerProviderStateMixin {
  // ~2.2s harmonic pendulum cycle (-7° to +7° with smooth ease-in-out ends).
  late final AnimationController _pendulum = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  // Separate smooth sweep & ring rotation timeline (1.8s cycle).
  late final AnimationController _loading = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  late final AppLifecycleListener _lifecycle;
  bool _appVisible = true;
  bool _tickerEnabled = true;
  bool _reducedMotion = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _onHidden,
      onPause: _onHidden,
      onResume: _onResumed,
    );
  }

  void _onHidden() {
    _appVisible = false;
    _syncTickers();
  }

  void _onResumed() {
    _appVisible = true;
    _syncTickers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncTickers();
  }

  @override
  void didUpdateWidget(KaamdownStartupLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTickers();
  }

  void _syncTickers() {
    if (!mounted) return;
    final shouldRun = _appVisible && _tickerEnabled && !_reducedMotion;
    if (shouldRun) {
      if (!_pendulum.isAnimating) _pendulum.repeat();
      if (!_loading.isAnimating) _loading.repeat();
    } else {
      if (_pendulum.isAnimating) {
        _pendulum
          ..stop()
          ..value = 0;
      }
      if (_loading.isAnimating) {
        _loading
          ..stop()
          ..value = 0;
      }
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _pendulum.dispose();
    _loading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.width / KaamdownStartupLogo.aspectRatio;
    final repaint = Listenable.merge([_pendulum, _loading]);

    final painter = _StartupLogoPainter(
      pendulum: _pendulum,
      loading: _loading,
      progress: widget.progress,
      reduced: _reducedMotion,
      repaint: repaint,
    );

    Widget content = SizedBox(
      width: widget.width,
      height: height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(widget.width, height),
          isComplex: true,
          willChange: !_reducedMotion,
          painter: painter,
        ),
      ),
    );

    if (widget.backgroundColor != null) {
      content = ColoredBox(color: widget.backgroundColor!, child: content);
    }

    return Semantics(
      image: true,
      label: widget.semanticLabel,
      child: ExcludeSemantics(child: content),
    );
  }
}

class _StartupLogoPainter extends CustomPainter {
  _StartupLogoPainter({
    required this.pendulum,
    required this.loading,
    required this.progress,
    required this.reduced,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Animation<double> pendulum;
  final Animation<double> loading;
  final double? progress;
  final bool reduced;

  // Canonical exact paths from `kaamdown_startup_logo.svg` (cached once).
  static final _perchRRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(66, 128, 288, 12),
    const Radius.circular(6),
  );
  static final _perchClip = Path()..addRRect(_perchRRect);

  static final _hangingTail = Path()
    ..moveTo(210, 198)
    ..cubicTo(210, 176, 198, 164, 206, 144)
    ..cubicTo(210, 132, 222, 126, 226, 135)
    ..cubicTo(229, 142, 220, 148, 214, 144);

  // Dashed mint ring around antenna orb (cx:128, cy:27, r:21, dash 9/7).
  static final _antennaRingDashed = _buildDashedCircle(
    const Offset(128, 27),
    21,
    dashLength: 9,
    gapLength: 7,
  );

  // Cached wordmark TextPainter matching exact font size 54, weight 900, spacing -1.5.
  static final _wordmark = TextPainter(
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    text: const TextSpan(
      style: TextStyle(
        fontFamily: 'Nunito Sans',
        fontSize: 54,
        fontWeight: FontWeight.w900,
        letterSpacing: -1.5,
        height: 1.0,
      ),
      children: [
        TextSpan(
          text: 'Kaam',
          style: TextStyle(color: MascotArt.ink),
        ),
        TextSpan(
          text: 'down',
          style: TextStyle(color: MascotArt.coral),
        ),
      ],
    ),
  )..layout();

  static final _mintFill = Paint()
    ..color = MascotArt.mint
    ..style = PaintingStyle.fill;
  static final _mintRing = Paint()
    ..color = MascotArt.mint
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..strokeCap = StrokeCap.round;
  static final _barOutline = Paint()
    ..color = MascotArt.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.5;

  static Path _buildDashedCircle(
    Offset center,
    double radius, {
    required double dashLength,
    required double gapLength,
  }) {
    final full = Path()
      ..addOval(Rect.fromCircle(center: center, radius: radius));
    final dashed = Path();
    for (final PathMetric metric in full.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final end = math.min(distance + dashLength, metric.length);
        dashed.addPath(metric.extractPath(distance, end), Offset.zero);
        distance += dashLength + gapLength;
      }
    }
    return dashed;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 420.0, size.height / 430.0);
    final ox = (size.width - 420.0 * scale) * 0.5;
    final oy = (size.height - 430.0 * scale) * 0.5;

    canvas.save();
    canvas.translate(ox, oy);
    canvas.scale(scale, scale);

    // 1. Wordmark ("Kaam" + "down") centered at x=210, baseline ~106.
    final textX = 210.0 - _wordmark.width * 0.5;
    final textY =
        106.0 -
        _wordmark.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    _wordmark.paint(canvas, Offset(textX, textY));

    // 2. Perch bar track + animated mint fill clipped cleanly inside rx=6 bar.
    canvas.drawRRect(_perchRRect, MascotArt.fillInk);
    canvas.save();
    canvas.clipPath(_perchClip);
    if (progress != null) {
      final w = (progress!.clamp(0.0, 1.0)) * 288.0;
      if (w > 0) {
        final fill = RRect.fromRectAndRadius(
          Rect.fromLTWH(66, 128, w, 12),
          const Radius.circular(6),
        );
        canvas.drawRRect(fill, _mintFill);
        canvas.drawRRect(fill, _barOutline);
      }
    } else if (reduced) {
      // Static SVG blueprint fill (w: 118).
      final fill = RRect.fromRectAndRadius(
        const Rect.fromLTWH(66, 128, 118, 12),
        const Radius.circular(6),
      );
      canvas.drawRRect(fill, _mintFill);
      canvas.drawRRect(fill, _barOutline);
    } else {
      // Smooth looping progress sweep left-to-right across the perch bar.
      final t = loading.value;
      final eased = Curves.easeInOutCubic.transform(t);
      const pillWidth = 118.0;
      final left = 66.0 - pillWidth + eased * (288.0 + pillWidth);
      final fill = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 128, pillWidth, 12),
        const Radius.circular(6),
      );
      canvas.drawRRect(fill, _mintFill);
      canvas.drawRRect(fill, _barOutline);
    }
    canvas.restore();
    // Subtle outer ink rim keeps perch corners crisp over moving fill.
    canvas.drawRRect(_perchRRect, MascotArt.strokeInk25);

    // 3. Hanging monkey pendulum pivoted strictly at tail hook (210, 134).
    final pPhase = reduced ? 0.0 : pendulum.value * math.pi * 2.0;
    final swingDeg = reduced ? 0.0 : -7.0 * math.sin(pPhase);
    // Secondary inertial lag for dangling arms and antenna.
    final armLagDeg = reduced ? 0.0 : 5.5 * math.sin(pPhase - 0.55);
    final antennaLagDeg = reduced ? 0.0 : 6.0 * math.sin(pPhase - 0.85);
    final ringAngle = reduced ? 0.0 : loading.value * math.pi * 2.0;
    final ringScale = reduced
        ? 1.0
        : 0.94 + 0.12 * (0.5 + 0.5 * math.sin(loading.value * math.pi * 2.0));

    canvas.save();
    canvas.translate(210, 134);
    canvas.rotate(swingDeg * math.pi / 180.0);
    canvas.translate(-210, -134);

    // Hanging tail hook
    canvas.drawPath(_hangingTail, MascotArt.tailOuter);
    canvas.drawPath(_hangingTail, MascotArt.tailInner);

    // Inverted monkey body: translate(210, 396) rotate(180) translate(-128, 0)
    canvas.save();
    canvas.translate(210, 396);
    canvas.rotate(math.pi);
    canvas.translate(-128, 0);

    // Legs (pivots 107,196 and 149,196)
    _drawLimb(canvas, 107, 196, 28, MascotArt.legBody, MascotArt.legTip);
    _drawLimb(canvas, 149, 196, -28, MascotArt.legBody, MascotArt.legTip);

    // Arms with gentle secondary lag sway (pivots 92,146 and 164,146)
    _drawLimb(
      canvas,
      92,
      146,
      132 + armLagDeg,
      MascotArt.armBody,
      MascotArt.armTip,
    );
    _drawLimb(
      canvas,
      164,
      146,
      -132 + armLagDeg,
      MascotArt.armBody,
      MascotArt.armTip,
    );

    // Torso & hip shades
    canvas.drawPath(MascotArt.torsoBase, MascotArt.fillGold);
    canvas.drawPath(MascotArt.torsoBase, MascotArt.strokeInk65);
    canvas.drawPath(MascotArt.hipLeft, MascotArt.fillShade);
    canvas.drawPath(MascotArt.hipLeft, MascotArt.strokeInk55);
    canvas.drawPath(MascotArt.hipRight, MascotArt.fillShade);
    canvas.drawPath(MascotArt.hipRight, MascotArt.strokeInk55);

    // Head group
    // Antenna with secondary sway + rotating/pulsing dashed mint ring
    _drawRotated(canvas, 128, 56, antennaLagDeg, () {
      canvas.save();
      canvas.translate(128, 27);
      canvas.rotate(ringAngle);
      canvas.scale(ringScale);
      canvas.translate(-128, -27);
      _mintRing.color = MascotArt.mint.withValues(
        alpha: reduced ? 1.0 : (0.72 + 0.28 * math.sin(ringAngle).abs()),
      );
      canvas.drawPath(_antennaRingDashed, _mintRing);
      canvas.restore();

      canvas.drawPath(MascotArt.antennaStem, MascotArt.fillGold);
      canvas.drawPath(MascotArt.antennaStem, MascotArt.strokeInk65);
      canvas.drawCircle(const Offset(128, 27), 11.5, MascotArt.fillCoral);
      canvas.drawCircle(const Offset(128, 27), 11.5, MascotArt.strokeInk65);
    });

    // Round ears
    canvas.drawCircle(const Offset(62, 98), 23, MascotArt.fillGold);
    canvas.drawCircle(const Offset(62, 98), 23, MascotArt.strokeInk65);
    canvas.drawCircle(const Offset(64, 98), 11.5, MascotArt.fillCream);
    canvas.drawCircle(const Offset(64, 98), 11.5, MascotArt.strokeInk55);
    canvas.drawCircle(const Offset(194, 98), 23, MascotArt.fillGold);
    canvas.drawCircle(const Offset(194, 98), 23, MascotArt.strokeInk65);
    canvas.drawCircle(const Offset(192, 98), 11.5, MascotArt.fillCream);
    canvas.drawCircle(const Offset(192, 98), 11.5, MascotArt.strokeInk55);

    // Head base & cream face mask
    canvas.drawPath(MascotArt.headBase, MascotArt.fillGold);
    canvas.drawPath(MascotArt.headBase, MascotArt.strokeInk65);
    canvas.drawPath(MascotArt.faceMask, MascotArt.fillCream);
    canvas.drawPath(MascotArt.faceMask, MascotArt.strokeInk55);

    // Face features (excited brows, happy eyes, cat smile)
    canvas.drawPath(MascotArt.browExcited, MascotArt.strokeInk45);
    canvas.drawPath(MascotArt.eyesHappy, MascotArt.strokeInk55);
    canvas.drawPath(MascotArt.mouthCatSmile, MascotArt.strokeInk45);

    // Collar & glowing star badge
    canvas.drawPath(MascotArt.collar, MascotArt.fillInk);
    canvas.drawPath(MascotArt.collar, MascotArt.strokeInk40);
    canvas.drawPath(MascotArt.starGlow, MascotArt.fillGlow);
    canvas.drawPath(MascotArt.starGlow, MascotArt.strokeInk35);

    canvas.restore(); // end inverted monkey body
    canvas.restore(); // end pendulum transform
    canvas.restore(); // end canonical scale
  }

  void _drawRotated(
    Canvas canvas,
    double px,
    double py,
    double degrees,
    VoidCallback draw,
  ) {
    canvas.save();
    canvas.translate(px, py);
    canvas.rotate(degrees * math.pi / 180.0);
    canvas.translate(-px, -py);
    draw();
    canvas.restore();
  }

  void _drawLimb(
    Canvas canvas,
    double px,
    double py,
    double degrees,
    Path body,
    Path tip,
  ) {
    canvas.save();
    canvas.translate(px, py);
    canvas.rotate(degrees * math.pi / 180.0);
    canvas.drawPath(body, MascotArt.fillGold);
    canvas.drawPath(body, MascotArt.strokeInk65);
    canvas.drawPath(tip, MascotArt.fillCoral);
    canvas.drawPath(tip, MascotArt.strokeInk65);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StartupLogoPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.reduced != reduced;
}
