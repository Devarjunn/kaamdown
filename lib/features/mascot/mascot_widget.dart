import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:material_ui/material_ui.dart';

import 'mascot_art.dart';

enum MascotState {
  boot,
  idle,
  handover,
  listening,
  summarizing,
  celebrating,
  sleeping,
  supportive,
  alarmRinging,
  offline,
  conflict,
  micMuted,
  confused,
  reschedule,
  upcomingEmpty,
}

/// Pure Flutter native mascot rig using cached paths/paints, hierarchical joint
/// pivots, SpringSimulation hops, RepaintBoundary, TickerMode, AppLifecycleListener,
/// and MediaQuery.disableAnimationsOf reduced-motion support.
class MascotWidget extends StatefulWidget {
  const MascotWidget({
    required this.state,
    this.size = 72,
    this.level,
    this.handover,
    this.tripSignal,
    this.onTap,
    this.interactive,
    this.semanticLabel,
    super.key,
  });

  final MascotState state;
  final double size;
  final ValueListenable<double>? level;

  /// Negative values anticipate/compress (-1..0); positive values extend
  /// the right arm forward to present or hand over the microphone (0..1).
  final ValueListenable<double>? handover;

  /// Incrementing this counter triggers a playful trip-and-fall recovery.
  final ValueListenable<int>? tripSignal;
  final VoidCallback? onTap;
  final bool? interactive;
  final String? semanticLabel;

  @override
  State<MascotWidget> createState() => _MascotWidgetState();
}

class _MascotWidgetState extends State<MascotWidget>
    with TickerProviderStateMixin {
  // Primary ambient loop (3.6 s cycle aligns nicely with a natural 3–4 s blink).
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  // Spring-driven one-shot bounce used for tap hops and celebration jumps.
  late final AnimationController _spring = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  // Normalized 0..1 happy-expression decay triggered on tap.
  late final AnimationController _tapMood = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 780),
  );

  // Normalized 0..1 trip-and-fall recovery triggered on device shake.
  late final AnimationController _trip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1550),
  );

  int _lastTrip = 0;
  late final AppLifecycleListener _lifecycle;
  bool _appVisible = true;
  bool _tickerEnabled = true;
  bool _reducedMotion = false;

  static const _hopSpring = SpringDescription(
    mass: 1.0,
    stiffness: 260.0,
    damping: 14.0,
  );

  @override
  void initState() {
    super.initState();
    _lastTrip = widget.tripSignal?.value ?? 0;
    widget.tripSignal?.addListener(_onTripSignal);
    _lifecycle = AppLifecycleListener(
      onHide: _onHidden,
      onPause: _onHidden,
      onResume: _onResumed,
    );
  }

  void _onTripSignal() {
    final next = widget.tripSignal?.value ?? 0;
    if (next == _lastTrip) return;
    _lastTrip = next;
    if (_reducedMotion || !_appVisible || !_tickerEnabled) return;
    _tapMood
      ..stop()
      ..value = 0;
    _spring
      ..stop()
      ..value = 0;
    _trip.forward(from: 0);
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
  void didUpdateWidget(MascotWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripSignal != widget.tripSignal) {
      oldWidget.tripSignal?.removeListener(_onTripSignal);
      _lastTrip = widget.tripSignal?.value ?? 0;
      widget.tripSignal?.addListener(_onTripSignal);
    }
    if (widget.state != oldWidget.state &&
        (widget.state == MascotState.celebrating ||
            widget.state == MascotState.reschedule) &&
        !_reducedMotion &&
        _appVisible &&
        _tickerEnabled) {
      _kickSpring(
        velocity: widget.state == MascotState.celebrating ? 6.5 : 4.2,
      );
    }
    _syncTickers();
  }

  void _syncTickers() {
    if (!mounted) return;
    final shouldRun = _appVisible && _tickerEnabled && !_reducedMotion;
    if (shouldRun) {
      if (!_ambient.isAnimating) {
        _ambient.repeat();
      }
      if ((widget.state == MascotState.celebrating ||
              widget.state == MascotState.reschedule) &&
          !_spring.isAnimating &&
          _spring.value == 0) {
        _kickSpring(
          velocity: widget.state == MascotState.celebrating ? 5.5 : 3.8,
        );
      }
    } else {
      if (_ambient.isAnimating) _ambient.stop();
      if (_spring.isAnimating) {
        _spring
          ..stop()
          ..value = 0;
      }
      if (_tapMood.isAnimating) {
        _tapMood
          ..stop()
          ..value = 0;
      }
      if (_trip.isAnimating) {
        _trip
          ..stop()
          ..value = 0;
      }
    }
  }

  void _kickSpring({double velocity = 7.0}) {
    final sim = SpringSimulation(_hopSpring, 0.0, 0.0, velocity);
    _spring.animateWith(sim);
  }

  void _handleTap() {
    widget.onTap?.call();
    if (_reducedMotion || !_appVisible || !_tickerEnabled) return;
    _kickSpring(velocity: 7.2);
    _tapMood.forward(from: 0);
  }

  @override
  void dispose() {
    widget.tripSignal?.removeListener(_onTripSignal);
    _lifecycle.dispose();
    _ambient.dispose();
    _spring.dispose();
    _tapMood.dispose();
    _trip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canTap =
        widget.interactive ??
        (widget.onTap != null || widget.state == MascotState.idle);
    final listenables = <Listenable>[
      _ambient,
      _spring,
      _tapMood,
      _trip,
      if (widget.level != null) widget.level!,
      if (widget.handover != null) widget.handover!,
    ];
    final repaint = Listenable.merge(listenables);

    final painter = _MascotPainter(
      state: widget.state,
      ambient: _ambient,
      spring: _spring,
      tapMood: _tapMood,
      trip: _trip,
      level: widget.level,
      handover: widget.handover,
      reduced: _reducedMotion,
      repaint: repaint,
    );

    final art = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        isComplex: true,
        willChange: !_reducedMotion,
        painter: painter,
      ),
    );

    if (!canTap) {
      return ExcludeSemantics(
        child: SizedBox.square(dimension: widget.size, child: art),
      );
    }

    return Semantics(
      button: true,
      label: widget.semanticLabel ?? 'Play with Pico mascot',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: SizedBox.square(dimension: widget.size, child: art),
          ),
        ),
      ),
    );
  }
}

class _MascotPainter extends CustomPainter {
  _MascotPainter({
    required this.state,
    required this.ambient,
    required this.spring,
    required this.tapMood,
    required this.trip,
    required this.level,
    required this.handover,
    required this.reduced,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final MascotState state;
  final Animation<double> ambient;
  final Animation<double> spring;
  final Animation<double> tapMood;
  final Animation<double> trip;
  final ValueListenable<double>? level;
  final ValueListenable<double>? handover;
  final bool reduced;

  // Dynamic paints reused across frames (no per-frame Paint allocation).
  final _dynamicFill = Paint()..style = PaintingStyle.fill;
  final _dynamicStroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final t = reduced ? 0.0 : ambient.value; // 0..1 loop (3.6 s)
    final phase = t * math.pi * 2.0;
    final mic = reduced ? 0.0 : (level?.value ?? 0.0).clamp(0.0, 1.0);
    final hand = (handover?.value ?? 0.0).clamp(-1.0, 1.0);
    final hop = reduced ? 0.0 : spring.value; // signed spring displacement
    final tapT = reduced ? 0.0 : tapMood.value;
    final tapActive = !reduced && tapT > 0.0 && tapT < 1.0;
    final tripT = reduced ? 0.0 : trip.value;
    final tripActive = !reduced && tripT > 0.0 && tripT < 1.0;
    final mood = tapActive ? MascotState.celebrating : state;

    // Frame-level kinematics (256x256 canonical rig coordinates).
    double bodyY = 0;
    double bodyRotDeg = 0;
    double scaleX = 1;
    double scaleY = 1;
    double headTilt = 0;
    double earWiggle = 0;
    double tailDeg = 0;
    double antennaDeg = 0;
    double armLDeg = 24;
    double armRDeg = -24;
    double legLDeg = 14;
    double legRDeg = -14;
    Color orbColor = MascotArt.coral;
    double starGlowAlpha = 0;
    bool blink = false;
    bool shockedFace = false;
    bool dizzyFace = false;
    double sweatAlpha = 0;
    double clockY = 0;
    double clockRot = 0;
    double bellRattle = 0;
    double alarmWaveAlpha = 0;
    bool alarmFlash = false;

    if (tapActive) {
      final pulse = math.sin(tapT * math.pi);
      earWiggle = math.sin(tapT * math.pi * 4.0) * 14.0 * (1.0 - tapT);
      armLDeg = 24 + pulse * 108;
      armRDeg = -24 - pulse * 108;
      tailDeg = math.sin(tapT * math.pi * 6.0) * 16.0;
      orbColor = Color.lerp(MascotArt.coral, MascotArt.mint, pulse)!;
      starGlowAlpha = pulse;
    }

    switch (state) {
      case MascotState.boot:
        final pulse = reduced ? 0.6 : (0.5 + 0.5 * math.sin(phase * 2.0));
        bodyY = reduced ? 0 : -math.sin(phase * 2.0).abs() * 8.0;
        final stretch = reduced ? 0 : math.sin(phase * 2.0) * 0.04;
        scaleX = 1.0 - stretch * 0.6;
        scaleY = 1.0 + stretch;
        tailDeg = reduced ? 6 : math.sin(phase * 3.0) * 12.0;
        antennaDeg = reduced ? 0 : math.sin(phase * 2.0) * 8.0;
        armRDeg = reduced ? -118 : -112 + math.sin(phase * 4.0) * 24.0;
        armLDeg = reduced ? 24 : 24 + math.sin(phase * 2.0) * 8.0;
        orbColor = Color.lerp(
          MascotArt.coral,
          Color.lerp(MascotArt.mint, MascotArt.gold, pulse)!,
          pulse,
        )!;
        starGlowAlpha = pulse * 0.65;
        blink = !reduced && t > 0.78 && t < 0.84;

      case MascotState.idle:
        final breathe = reduced ? 0 : math.sin(phase);
        bodyY = breathe * 2.2;
        scaleX = 1.0 + breathe * 0.015;
        scaleY = 1.0 - breathe * 0.015;
        if (!tapActive) {
          tailDeg = reduced ? 0 : math.sin(phase * 2.0) * 11.0;
          antennaDeg = reduced ? 0 : math.sin(phase + 0.4) * 6.0;
          headTilt = reduced ? 0 : math.sin(phase) * 2.2;
          earWiggle = reduced ? 0 : math.sin(phase * 2.0 + 0.5) * 3.0;
          blink = !reduced && t > 0.88 && t < 0.94;
        }

      case MascotState.handover:
        final breathe = reduced ? 0 : math.sin(phase);
        final compress = hand < 0 ? (-hand) : 0.0;
        final reach = hand > 0 ? hand : 0.0;
        bodyY = breathe * 1.8 + compress * 4.5 - reach * 3.5;
        scaleX = 1.0 + breathe * 0.012 + compress * 0.04 - reach * 0.02;
        scaleY = 1.0 - breathe * 0.012 - compress * 0.04 + reach * 0.02;
        headTilt = 4.5 + reach * 4.0 + (reduced ? 0 : math.sin(phase) * 1.6);
        tailDeg = reduced ? 6 : math.sin(phase * 2.0) * 10.0 + reach * 8.0;
        antennaDeg = reduced ? 0 : math.sin(phase + 0.5) * 5.0;
        // Right arm sweeps seamlessly from comfortable grip (-68 deg) to extended handover (-98 deg).
        armRDeg = -68.0 + compress * 18.0 - reach * 28.0;
        armLDeg = 22.0 + reach * 12.0;
        blink = !reduced && t > 0.86 && t < 0.92;
        orbColor = Color.lerp(MascotArt.coral, MascotArt.mint, reach * 0.85)!;
        starGlowAlpha = reach * 0.5;

      case MascotState.supportive:
        final breathe = reduced ? 0 : math.sin(phase);
        bodyY = breathe * 1.6;
        headTilt = -5.5;
        tailDeg = reduced ? -4 : math.sin(phase) * 5.0;
        antennaDeg = 10.0;
        armLDeg = 46.0;
        armRDeg = -26.0;
        orbColor = MascotArt.shade;
        blink = !reduced && t > 0.88 && t < 0.93;

      case MascotState.listening:
        final lean = reduced ? 0.5 : (0.5 + 0.5 * math.sin(phase * 2.0));
        bodyY = -2.0 - mic * 6.0;
        headTilt = 5.0 + lean * 3.0 + mic * 3.0;
        tailDeg = reduced ? 8 : math.sin(phase * 3.0) * (10.0 + mic * 14.0);
        antennaDeg = reduced ? 0 : math.sin(phase * 4.0) * (4.0 + mic * 10.0);
        armLDeg = 16 + mic * 14;
        armRDeg = -16 - mic * 14;
        orbColor = Color.lerp(
          MascotArt.coral,
          MascotArt.mint,
          reduced ? 0.35 : (0.25 + mic * 0.75),
        )!;

      case MascotState.summarizing:
        final hover = reduced ? 0 : math.sin(phase * 2.0);
        bodyY = -8.0 + hover * 9.0;
        headTilt = reduced ? -3 : math.sin(phase) * 4.0;
        tailDeg = reduced ? 4 : math.sin(phase * 2.0) * 10.0;
        antennaDeg = reduced ? 0 : math.sin(phase * 3.0) * 9.0;
        legLDeg = reduced ? 8 : 6 + math.sin(phase * 2.0 + 0.4) * 12.0;
        legRDeg = reduced ? -8 : -6 + math.sin(phase * 2.0 + 1.2) * 12.0;
        armLDeg = 34 + hover * 6;
        armRDeg = -34 - hover * 6;
        orbColor = MascotArt.mint;

      case MascotState.celebrating:
        final jump = reduced ? 0 : math.sin(phase * 2.0).abs();
        bodyY = -4.0 - jump * 14.0;
        scaleX = 1.0 - (jump - 0.4) * 0.06;
        scaleY = 1.0 + (jump - 0.4) * 0.08;
        armLDeg = 132 + (reduced ? 0 : math.sin(phase * 4.0) * 14.0);
        armRDeg = -132 - (reduced ? 0 : math.sin(phase * 4.0) * 14.0);
        legLDeg = 22 + (reduced ? 0 : math.sin(phase * 4.0) * 10.0);
        legRDeg = -22 - (reduced ? 0 : math.sin(phase * 4.0) * 10.0);
        tailDeg = reduced ? 10 : math.sin(phase * 4.0) * 18.0;
        orbColor = Color.lerp(
          MascotArt.gold,
          MascotArt.mint,
          reduced ? 0.5 : (0.5 + 0.5 * math.sin(phase * 3.0)),
        )!;
        starGlowAlpha = reduced ? 0.9 : (0.55 + 0.45 * math.sin(phase * 4.0));

      case MascotState.sleeping:
        final breath = reduced ? 0 : math.sin(phase);
        bodyY = 5.0 + breath * 2.4;
        scaleX = 1.0 + breath * 0.025;
        scaleY = 0.97 - breath * 0.025;
        headTilt = 7.0 + breath * 1.5;
        // Lazy occasional tail twitch once per cycle.
        tailDeg = (!reduced && t > 0.62 && t < 0.78)
            ? math.sin((t - 0.62) / 0.16 * math.pi * 2.0) * 9.0
            : -4.0;
        antennaDeg = 18.0;
        armLDeg = 14;
        armRDeg = -14;
        legLDeg = 26;
        legRDeg = -26;
        orbColor = MascotArt.shade;

      case MascotState.alarmRinging:
        if (reduced) {
          bodyY = -2;
          headTilt = -4;
          tailDeg = -14;
          armLDeg = 122;
          armRDeg = -124;
          clockRot = -6;
          alarmWaveAlpha = 0.85;
          alarmFlash = true;
          orbColor = MascotArt.glow;
        } else {
          final cycle = (t * 2.5) % 1.0;
          if (cycle < 0.72) {
            final b = cycle / 0.72;
            final swing = math.sin(b * math.pi * 4.0);
            final hop = math.sin(b * math.pi * 2.0).abs();
            bodyY = -2.0 - hop * 5.0;
            bodyRotDeg = swing * 4.0;
            headTilt = swing * 7.5;
            antennaDeg = swing * 13.0;
            tailDeg = -14.0 + swing * 6.0;
            armLDeg = 122.0 + hop * 18.0;
            armRDeg = -124.0 - hop * 14.0;
            legLDeg = 14.0 + swing * 6.0 + hop * 6.0;
            legRDeg = -14.0 + swing * 6.0 - hop * 6.0;
            clockY = -hop * 7.0;
            clockRot = swing * 15.0;
            bellRattle = math.sin(b * math.pi * 10.0) * 7.0;
            alarmFlash = hop > 0.65;
            orbColor = alarmFlash ? MascotArt.glow : MascotArt.coral;
            alarmWaveAlpha = 0.45 + 0.55 * hop;
          } else {
            final c = (cycle - 0.72) / 0.28;
            final coil = math.sin(c * math.pi);
            bodyY = 4.0 * coil;
            scaleX = 1.0 + 0.04 * coil;
            scaleY = 1.0 - 0.06 * coil;
            armLDeg = 122.0 - 48.0 * coil;
            armRDeg = -124.0 + 16.0 * coil;
            tailDeg = -6.0 + 12.0 * coil;
            clockY = 6.0 * coil;
            clockRot = -4.0 * coil;
            alarmWaveAlpha = 0.15 * (1.0 - coil);
          }
        }
        starGlowAlpha = 0.85;

      case MascotState.offline:
        final sigh = reduced ? 0.0 : math.sin(phase);
        bodyY = 2.0 + sigh * 1.8;
        headTilt = -6.0 + sigh * 1.2;
        tailDeg = 14.0 + (reduced ? 0.0 : sigh * 2.0);
        armLDeg = 16.0;
        armRDeg = -16.0;
        orbColor = MascotArt.shade;

      case MascotState.conflict:
        final jitter = reduced ? 0.0 : math.sin(phase * 4.0);
        bodyY = reduced ? 0.0 : -jitter.abs() * 3.0;
        headTilt = jitter * 2.5;
        tailDeg = 12.0 + jitter * 5.0;
        antennaDeg = -8.0 + jitter * 6.0;
        armLDeg = 126.0 + jitter * 6.0;
        armRDeg = -126.0 - jitter * 6.0;
        legLDeg = 20.0;
        legRDeg = -20.0;
        orbColor = MascotArt.coral;
        sweatAlpha = reduced ? 1.0 : (0.75 + 0.25 * math.sin(phase * 2.0));

      case MascotState.micMuted:
        final breathe = reduced ? 0.0 : math.sin(phase);
        bodyY = breathe * 1.4;
        headTilt = -2.0 + breathe * 1.2;
        tailDeg = 10.0;
        armLDeg = -42.0;
        armRDeg = 42.0;
        orbColor = MascotArt.coral;
        blink = !reduced && t > 0.88 && t < 0.93;

      case MascotState.confused:
        final tilt = reduced ? 0.0 : math.sin(phase);
        bodyY = tilt * 1.5;
        headTilt = 8.0 + tilt * 2.5;
        tailDeg = 8.0 + tilt * 4.0;
        antennaDeg = -12.0 + tilt * 5.0;
        armLDeg = 24.0;
        armRDeg = -148.0 + tilt * 5.0;
        orbColor = MascotArt.coral;

      case MascotState.reschedule:
        final nudge = reduced ? 0.0 : math.sin(phase * 2.0);
        bodyY = reduced ? 0.0 : -nudge.abs() * 2.6;
        headTilt = 2.0 + nudge * 1.8;
        tailDeg = -6.0 + nudge * 6.0;
        armLDeg = 28.0;
        armRDeg = -88.0 + nudge * 6.0;
        orbColor = MascotArt.mint;

      case MascotState.upcomingEmpty:
        final breathe = reduced ? 0.0 : math.sin(phase);
        bodyY = breathe * 1.8;
        headTilt = -2.0 + breathe * 1.5;
        tailDeg = reduced ? 0.0 : math.sin(phase * 2.0) * 7.0;
        armLDeg = 78.0 + breathe * 3.0;
        armRDeg = -28.0;
        orbColor = MascotArt.mint;
        blink = !reduced && t > 0.88 && t < 0.94;
    }

    // Apply hilarious trip-and-fall & recovery choreography when shaken.
    if (tripActive) {
      if (tripT < 0.20) {
        // Startled hop & wobble before losing balance.
        final p = tripT / 0.20;
        bodyY = -math.sin(p * math.pi) * 20.0;
        bodyRotDeg = math.sin(p * math.pi * 2.5) * 16.0;
        armLDeg = 115 + p * 25;
        armRDeg = -115 - p * 25;
        legLDeg = 36;
        legRDeg = -36;
        antennaDeg = -18 * p;
        shockedFace = true;
        sweatAlpha = p;
      } else if (tripT < 0.42) {
        // Tumble sideways onto the perch edge!
        final p = (tripT - 0.20) / 0.22;
        final ease = Curves.easeInCubic.transform(p);
        bodyRotDeg = ease * 84.0;
        bodyY = ease * 18.0;
        armLDeg = 135 - ease * 30;
        armRDeg = -135 + ease * 80;
        legLDeg = 42 - ease * 15;
        legRDeg = -42 + ease * 20;
        tailDeg = math.sin(p * math.pi * 4) * 22.0;
        antennaDeg = -18 + ease * 32;
        shockedFace = true;
        sweatAlpha = 1.0;
      } else if (tripT < 0.65) {
        // Impact bounce & brief sheepish dizzy pause.
        final p = (tripT - 0.42) / 0.23;
        final bounce = math.sin(p * math.pi * 2) * (1.0 - p) * 10.0;
        bodyRotDeg = 84.0 - bounce * 0.9;
        bodyY = 18.0 - bounce.abs() * 0.6;
        armLDeg = 95;
        armRDeg = -55;
        legLDeg = 28;
        legRDeg = -18;
        tailDeg = math.sin(p * math.pi * 3) * 12.0;
        antennaDeg = 20;
        dizzyFace = true;
        sweatAlpha = 1.0 - p * 0.2;
      } else if (tripT < 0.88) {
        // Pushes itself back upright.
        final p = (tripT - 0.65) / 0.23;
        final ease = Curves.easeOutBack.transform(p);
        bodyRotDeg = 84.0 * (1.0 - ease);
        bodyY = 18.0 * (1.0 - ease);
        armLDeg = 95 * (1.0 - ease) + 24 * ease;
        armRDeg = -55 * (1.0 - ease) - 24 * ease;
        legLDeg = 14 + (1.0 - ease) * 14;
        legRDeg = -14 - (1.0 - ease) * 14;
        antennaDeg = 20 * (1.0 - ease);
        dizzyFace = p < 0.5;
        sweatAlpha = (1.0 - p) * 0.8;
      } else {
        // Relieved ear wiggle & happy grin.
        final p = (tripT - 0.88) / 0.12;
        earWiggle = math.sin(p * math.pi * 3) * 12.0 * (1.0 - p);
        starGlowAlpha = math.sin(p * math.pi) * 0.65;
      }
      orbColor = shockedFace ? MascotArt.coral : MascotArt.shade;
    }

    // Apply spring physics hop offset + squash/stretch on tap/celebration.
    final springOffset = -hop * 14.0;
    if (hop.abs() > 0.01) {
      final sq = (hop * 0.08).clamp(-0.08, 0.10);
      scaleX -= sq * 0.5;
      scaleY += sq;
    }

    final sx = size.width / 256.0;
    final sy = size.height / 256.0;
    final fit = math.min(sx, sy);
    final ox = (size.width - 256.0 * fit) * 0.5;
    final oy = (size.height - 256.0 * fit) * 0.5;

    canvas.save();
    canvas.translate(ox, oy);
    canvas.scale(fit, fit);

    // Subtle ground contact shadow for hovering/jumping depth.
    if (state == MascotState.celebrating ||
        state == MascotState.summarizing ||
        hop > 0.05 ||
        tripActive) {
      final lift = (-bodyY - springOffset).clamp(0.0, 40.0);
      final w = (tripActive && bodyRotDeg > 40 ? 96.0 : 68.0) - lift * 0.65;
      _dynamicFill.color = MascotArt.ink.withValues(
        alpha: (0.18 - lift * 0.0025).clamp(0.05, 0.18),
      );
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(128, 232), width: w, height: 10),
        _dynamicFill,
      );
    }

    // Apply global body bounce & trip tumble around foot center (128, 206).
    canvas.save();
    canvas.translate(128, 206 + bodyY + springOffset);
    canvas.rotate(bodyRotDeg * math.pi / 180.0);
    canvas.scale(scaleX, scaleY);
    canvas.translate(-128, -206);

    // 1. Tail (pivot 158, 188)
    _drawRotated(canvas, 158, 188, tailDeg, () {
      canvas.drawPath(MascotArt.tail, MascotArt.tailOuter);
      canvas.drawPath(MascotArt.tail, MascotArt.tailInner);
    });

    // 2. Legs (pivots 107,196 and 149,196)
    _drawLimb(canvas, 107, 196, legLDeg, MascotArt.legBody, MascotArt.legTip);
    _drawLimb(canvas, 149, 196, legRDeg, MascotArt.legBody, MascotArt.legTip);

    // 3. Arms (pivots 94,148 and 162,148)
    _drawLimb(canvas, 94, 148, armLDeg, MascotArt.armBody, MascotArt.armTip);
    _drawLimb(canvas, 162, 148, armRDeg, MascotArt.armBody, MascotArt.armTip);

    // 4. Torso & hip shades
    canvas.drawPath(MascotArt.torsoBase, MascotArt.fillGold);
    canvas.drawPath(MascotArt.torsoBase, MascotArt.strokeInk65);
    canvas.drawPath(MascotArt.hipLeft, MascotArt.fillShade);
    canvas.drawPath(MascotArt.hipLeft, MascotArt.strokeInk55);
    canvas.drawPath(MascotArt.hipRight, MascotArt.fillShade);
    canvas.drawPath(MascotArt.hipRight, MascotArt.strokeInk55);

    // 5. Head group (pivot 128, 132)
    _drawRotated(canvas, 128, 132, headTilt, () {
      // Antenna (pivot 128, 56)
      if (state == MascotState.offline) {
        _dynamicStroke
          ..strokeWidth = 11.0
          ..color = MascotArt.ink;
        canvas.drawPath(MascotArt.antennaDroop, _dynamicStroke);
        _dynamicStroke
          ..strokeWidth = 4.0
          ..color = MascotArt.gold;
        canvas.drawPath(MascotArt.antennaDroop, _dynamicStroke);
        _dynamicFill.color = orbColor;
        canvas.drawCircle(const Offset(156, 41), 10.5, _dynamicFill);
        canvas.drawCircle(const Offset(156, 41), 10.5, MascotArt.strokeInk60);
      } else {
        _drawRotated(canvas, 128, 56, antennaDeg, () {
          canvas.drawPath(MascotArt.antennaStem, MascotArt.fillGold);
          canvas.drawPath(MascotArt.antennaStem, MascotArt.strokeInk65);
          _dynamicFill.color = orbColor;
          canvas.drawCircle(const Offset(128, 27), 11.5, _dynamicFill);
          canvas.drawCircle(const Offset(128, 27), 11.5, MascotArt.strokeInk65);

          // Specular highlight on orb.
          _dynamicFill.color = MascotArt.cream.withValues(alpha: 0.7);
          canvas.drawCircle(const Offset(124, 23), 3.2, _dynamicFill);

          // Antenna FX rings & sparkles.
          if (state == MascotState.boot) {
            final alpha = reduced
                ? 0.8
                : (0.35 + 0.65 * math.sin(phase * 2).abs());
            _drawBootRings(canvas, alpha, t);
          } else if (state == MascotState.listening) {
            _drawListeningRings(canvas, phase, mic);
          } else if (state == MascotState.summarizing) {
            _drawSparkles(canvas, phase);
          } else if (state == MascotState.alarmRinging && alarmFlash) {
            _dynamicStroke
              ..strokeWidth = 3.5
              ..color = MascotArt.coral;
            canvas.drawCircle(const Offset(128, 27), 20, _dynamicStroke);
            _dynamicStroke
              ..strokeWidth = 4.0
              ..color = MascotArt.gold;
            canvas.drawPath(MascotArt.alarmAntennaRays, _dynamicStroke);
          }
        });
      }

      // Ears (pivots 80,98 and 176,98)
      _drawEar(canvas, 80, 98, -earWiggle, 62, 64);
      _drawEar(canvas, 176, 98, earWiggle, 194, 192);

      // Head shell & face mask
      canvas.drawPath(MascotArt.headBase, MascotArt.fillGold);
      canvas.drawPath(MascotArt.headBase, MascotArt.strokeInk65);
      canvas.drawPath(MascotArt.faceMask, MascotArt.fillCream);
      canvas.drawPath(MascotArt.faceMask, MascotArt.strokeInk55);

      // Face features (brows, eyes, mouth)
      if (shockedFace) {
        canvas.drawPath(MascotArt.browExcited, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(110, 96), 10.5, MascotArt.fillCream);
        canvas.drawCircle(const Offset(110, 96), 10.5, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(110, 96), 4.5, MascotArt.fillInk);
        canvas.drawCircle(const Offset(146, 96), 10.5, MascotArt.fillCream);
        canvas.drawCircle(const Offset(146, 96), 10.5, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(146, 96), 4.5, MascotArt.fillInk);
        canvas.drawPath(MascotArt.mouthWavy, MascotArt.strokeInk45);
      } else if (dizzyFace) {
        canvas.drawPath(MascotArt.eyesSleep, MascotArt.strokeInk50);
        canvas.drawPath(MascotArt.mouthWavy, MascotArt.strokeInk45);
      } else {
        _drawFace(canvas, mood, blink);
      }
      if (sweatAlpha > 0.04) {
        canvas.save();
        canvas.translate(0, (1.0 - sweatAlpha) * -6.0);
        _dynamicFill.color = MascotArt.mint.withValues(
          alpha: sweatAlpha.clamp(0.0, 1.0),
        );
        canvas.drawPath(MascotArt.propSweatDrop, _dynamicFill);
        _dynamicStroke
          ..strokeWidth = 3.0
          ..color = MascotArt.ink.withValues(alpha: sweatAlpha.clamp(0.0, 1.0));
        canvas.drawPath(MascotArt.propSweatDrop, _dynamicStroke);
        canvas.restore();
      }
    });

    // 6. Collar & star badge (subtle cream outer rim keeps collar crisp on teal/dark).
    _dynamicStroke
      ..strokeWidth = 7.5
      ..color = MascotArt.cream.withValues(alpha: 0.72);
    canvas.drawPath(MascotArt.collar, _dynamicStroke);
    canvas.drawPath(MascotArt.collar, MascotArt.fillInk);
    canvas.drawPath(MascotArt.collar, MascotArt.strokeInk40);
    if (starGlowAlpha > 0.02) {
      _dynamicFill.color = MascotArt.glow.withValues(
        alpha: starGlowAlpha.clamp(0.0, 1.0),
      );
      canvas.drawCircle(const Offset(128, 151), 15, _dynamicFill);
      canvas.drawPath(MascotArt.starGlow, MascotArt.fillGlow);
      canvas.drawPath(MascotArt.starGlow, MascotArt.strokeInk35);
    } else {
      canvas.drawPath(MascotArt.star, MascotArt.fillCream);
      canvas.drawPath(MascotArt.star, MascotArt.strokeInk35);
    }

    if (state == MascotState.alarmRinging) {
      canvas.save();
      canvas.translate(212, 115 + clockY);
      canvas.rotate(clockRot * math.pi / 180.0);
      canvas.translate(-212, -115);
      canvas.drawLine(
        const Offset(199, 131),
        const Offset(194, 139),
        MascotArt.strokeInk50,
      );
      canvas.drawLine(
        const Offset(225, 131),
        const Offset(230, 139),
        MascotArt.strokeInk50,
      );
      _drawRotated(canvas, 199, 96, bellRattle, () {
        canvas.drawPath(MascotArt.alarmBellL, MascotArt.fillGold);
        canvas.drawPath(MascotArt.alarmBellL, MascotArt.strokeInk45);
      });
      _drawRotated(canvas, 225, 96, -bellRattle, () {
        canvas.drawPath(MascotArt.alarmBellR, MascotArt.fillGold);
        canvas.drawPath(MascotArt.alarmBellR, MascotArt.strokeInk45);
      });
      canvas.drawLine(
        const Offset(212, 88),
        const Offset(212, 96),
        MascotArt.strokeInk45,
      );
      canvas.drawCircle(const Offset(212, 86), 3, MascotArt.fillCoral);
      canvas.drawCircle(const Offset(212, 86), 3, MascotArt.strokeInk25);
      canvas.drawCircle(const Offset(212, 115), 19, MascotArt.fillCoral);
      canvas.drawCircle(const Offset(212, 115), 19, MascotArt.strokeInk50);
      canvas.drawCircle(const Offset(212, 115), 13, MascotArt.fillCream);
      canvas.drawCircle(const Offset(212, 115), 13, MascotArt.strokeInk30);
      canvas.drawPath(MascotArt.alarmHands, MascotArt.strokeInk30);
      canvas.drawCircle(const Offset(212, 115), 2.2, MascotArt.fillCoral);
      canvas.restore();
    }

    canvas.restore(); // end body transform

    // 7. Scenario props (drawn in canonical 256x256 space outside body scale)
    if (state == MascotState.alarmRinging && alarmWaveAlpha > 0.05) {
      _dynamicStroke
        ..strokeWidth = 4.5
        ..color = MascotArt.gold.withValues(
          alpha: alarmWaveAlpha.clamp(0.0, 1.0),
        );
      canvas.drawPath(MascotArt.alarmWaveL1, _dynamicStroke);
      canvas.drawPath(MascotArt.alarmWaveR1, _dynamicStroke);
      _dynamicStroke.color = MascotArt.coral.withValues(
        alpha: alarmWaveAlpha.clamp(0.0, 1.0),
      );
      canvas.drawPath(MascotArt.alarmWaveL2, _dynamicStroke);
      canvas.drawPath(MascotArt.alarmWaveR2, _dynamicStroke);
    } else if (state == MascotState.boot) {
      _drawWaveArcs(canvas, phase);
    } else if (state == MascotState.listening) {
      _drawSoundwaves(canvas, mic, phase);
    } else if (state == MascotState.summarizing) {
      _drawThoughtBubble(canvas, phase);
    } else if (mood == MascotState.celebrating) {
      _drawConfetti(canvas, tapActive ? tapT : t);
    } else if (state == MascotState.sleeping) {
      _drawSleepZzz(canvas, t);
    } else if (state == MascotState.offline) {
      _drawOfflineCloud(canvas, phase);
    } else if (state == MascotState.conflict) {
      _drawConflictTri(canvas, phase);
    } else if (state == MascotState.micMuted) {
      _drawMicMutedBadge(canvas, phase);
    } else if (state == MascotState.confused) {
      _drawQuestionMark(canvas, phase);
    } else if (state == MascotState.reschedule) {
      _drawRescheduleCard(canvas, phase);
    } else if (state == MascotState.upcomingEmpty) {
      _drawCalendarCard(canvas, phase);
    }

    canvas.restore();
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

  void _drawEar(
    Canvas canvas,
    double px,
    double py,
    double degrees,
    double outerX,
    double innerX,
  ) {
    _drawRotated(canvas, px, py, degrees, () {
      canvas.drawCircle(Offset(outerX, 98), 23, MascotArt.fillGold);
      canvas.drawCircle(Offset(outerX, 98), 23, MascotArt.strokeInk65);
      canvas.drawCircle(Offset(innerX, 98), 11.5, MascotArt.fillCream);
      canvas.drawCircle(Offset(innerX, 98), 11.5, MascotArt.strokeInk55);
    });
  }

  void _drawFace(Canvas canvas, MascotState mood, bool blink) {
    switch (mood) {
      case MascotState.celebrating:
        canvas.drawPath(MascotArt.browExcited, MascotArt.strokeInk45);
        canvas.drawPath(MascotArt.eyesHappy, MascotArt.strokeInk55);
        canvas.drawPath(MascotArt.mouthOpenHappy, MascotArt.fillCoral);
        canvas.drawPath(MascotArt.mouthOpenHappy, MascotArt.strokeInk40);

      case MascotState.sleeping:
        canvas.drawPath(MascotArt.eyesSleep, MascotArt.strokeInk50);
        canvas.drawPath(MascotArt.mouthSoftSmile, MascotArt.strokeInk45);

      case MascotState.listening:
        canvas.drawPath(MascotArt.browFocused, MascotArt.strokeInk45);
        if (blink) {
          canvas.drawPath(MascotArt.eyesSleep, MascotArt.strokeInk50);
        } else {
          _drawOpenEyes(canvas, 0, 0);
        }
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(128, 114),
            width: 11,
            height: 13,
          ),
          MascotArt.fillCoral,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(128, 114),
            width: 11,
            height: 13,
          ),
          MascotArt.strokeInk40,
        );

      case MascotState.summarizing:
        canvas.drawPath(MascotArt.browNormal, MascotArt.strokeInk45);
        _drawOpenEyes(canvas, 3, -4);
        canvas.drawPath(MascotArt.mouthThinkHmm, MascotArt.strokeInk45);

      case MascotState.supportive:
        canvas.drawPath(MascotArt.browNormal, MascotArt.strokeInk45);
        if (blink) {
          canvas.drawPath(MascotArt.eyesSleep, MascotArt.strokeInk50);
        } else {
          _drawOpenEyes(canvas, -1, 1);
        }
        canvas.drawPath(MascotArt.mouthSoftSmile, MascotArt.strokeInk45);

      case MascotState.alarmRinging:
        canvas.drawPath(MascotArt.browExcited, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(110, 95), 10.5, MascotArt.fillCream);
        canvas.drawCircle(const Offset(110, 95), 10.5, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(110, 95), 6.0, MascotArt.fillInk);
        canvas.drawCircle(const Offset(112.5, 92), 2.4, MascotArt.fillCream);
        canvas.drawCircle(const Offset(146, 95), 10.5, MascotArt.fillCream);
        canvas.drawCircle(const Offset(146, 95), 10.5, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(146, 95), 6.0, MascotArt.fillInk);
        canvas.drawCircle(const Offset(148.5, 92), 2.4, MascotArt.fillCream);
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(128, 115),
            width: 17,
            height: 15,
          ),
          MascotArt.fillCoral,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(128, 115),
            width: 17,
            height: 15,
          ),
          MascotArt.strokeInk40,
        );
        _dynamicStroke
          ..strokeWidth = 2.8
          ..color = MascotArt.glow;
        canvas.drawPath(MascotArt.alarmShoutHighlight, _dynamicStroke);

      case MascotState.offline:
        canvas.drawPath(MascotArt.browWorried, MascotArt.strokeInk45);
        canvas.drawPath(MascotArt.eyesX, MascotArt.strokeInk50);
        canvas.drawPath(MascotArt.mouthFrown, MascotArt.strokeInk45);

      case MascotState.conflict:
        canvas.drawPath(MascotArt.browWorried, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(110, 96), 10.5, MascotArt.fillCream);
        canvas.drawCircle(const Offset(110, 96), 10.5, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(110, 96), 4.5, MascotArt.fillInk);
        canvas.drawCircle(const Offset(146, 96), 10.5, MascotArt.fillCream);
        canvas.drawCircle(const Offset(146, 96), 10.5, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(146, 96), 4.5, MascotArt.fillInk);
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(128, 114),
            width: 11,
            height: 13,
          ),
          MascotArt.fillCoral,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(128, 114),
            width: 11,
            height: 13,
          ),
          MascotArt.strokeInk40,
        );

      case MascotState.micMuted:
        canvas.drawPath(MascotArt.browWorried, MascotArt.strokeInk45);
        if (blink) {
          canvas.drawPath(MascotArt.eyesSleep, MascotArt.strokeInk50);
        } else {
          _drawOpenEyes(canvas, 0, 0);
        }
        canvas.drawPath(MascotArt.mouthFlat, MascotArt.strokeInk45);

      case MascotState.confused:
        canvas.drawPath(MascotArt.browConfused, MascotArt.strokeInk45);
        canvas.drawCircle(const Offset(110, 97), 8.5, MascotArt.fillInk);
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(146, 95), width: 17, height: 26),
          MascotArt.fillInk,
        );
        canvas.drawCircle(const Offset(148.5, 90), 2.8, MascotArt.fillCream);
        canvas.drawPath(MascotArt.mouthWavy, MascotArt.strokeInk45);

      case MascotState.reschedule:
        canvas.drawPath(MascotArt.browNormal, MascotArt.strokeInk45);
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(110, 96), width: 17, height: 24),
          MascotArt.fillInk,
        );
        canvas.drawCircle(const Offset(112.5, 91), 2.8, MascotArt.fillCream);
        canvas.drawPath(MascotArt.eyeWinkR, MascotArt.strokeInk55);
        canvas.drawPath(MascotArt.mouthCatSmile, MascotArt.strokeInk45);

      case MascotState.boot:
      case MascotState.idle:
      case MascotState.handover:
      case MascotState.upcomingEmpty:
        canvas.drawPath(MascotArt.browNormal, MascotArt.strokeInk45);
        if (blink) {
          canvas.drawPath(MascotArt.eyesSleep, MascotArt.strokeInk50);
        } else {
          _drawOpenEyes(canvas, state == MascotState.handover ? 2.0 : 0.0, 0.0);
        }
        canvas.drawPath(MascotArt.mouthCatSmile, MascotArt.strokeInk45);
    }
  }

  void _drawOpenEyes(Canvas canvas, double dx, double dy) {
    final lr = Rect.fromCenter(
      center: Offset(110 + dx, 96 + dy),
      width: 17,
      height: 25,
    );
    final rr = Rect.fromCenter(
      center: Offset(146 + dx, 96 + dy),
      width: 17,
      height: 25,
    );
    canvas.drawOval(lr, MascotArt.fillInk);
    canvas.drawOval(rr, MascotArt.fillInk);
    canvas.drawCircle(Offset(112.5 + dx, 91 + dy), 2.8, MascotArt.fillCream);
    canvas.drawCircle(Offset(148.5 + dx, 91 + dy), 2.8, MascotArt.fillCream);
  }

  void _drawBootRings(Canvas canvas, double alpha, double t) {
    _dynamicStroke
      ..strokeWidth = 4.0
      ..color = MascotArt.coral.withValues(alpha: alpha);
    canvas.drawPath(MascotArt.fxRingArcsL, _dynamicStroke);
    canvas.drawPath(MascotArt.fxRingArcsR, _dynamicStroke);
    final expand = reduced ? 0.4 : (t * 2.0) % 1.0;
    _dynamicStroke
      ..strokeWidth = 3.0
      ..color = MascotArt.mint.withValues(alpha: (1.0 - expand) * 0.85);
    canvas.drawCircle(
      const Offset(128, 27),
      15.0 + expand * 16.0,
      _dynamicStroke,
    );
  }

  void _drawListeningRings(Canvas canvas, double phase, double mic) {
    final pulse = reduced ? 0.4 : (0.5 + 0.5 * math.sin(phase * 3.0));
    _dynamicStroke
      ..strokeWidth = 3.5
      ..color = MascotArt.coral.withValues(alpha: 0.45 + mic * 0.55);
    canvas.drawCircle(
      const Offset(128, 27),
      18.0 + pulse * 3.0 + mic * 6.0,
      _dynamicStroke,
    );
    _dynamicStroke
      ..strokeWidth = 3.0
      ..color = MascotArt.mint.withValues(alpha: 0.35 + mic * 0.65);
    canvas.drawCircle(
      const Offset(128, 27),
      25.0 + pulse * 4.0 + mic * 10.0,
      _dynamicStroke,
    );
  }

  void _drawSparkles(Canvas canvas, double phase) {
    final a = reduced ? 1.0 : (0.4 + 0.6 * math.sin(phase * 3.0).abs());
    final b = reduced ? 0.85 : (0.4 + 0.6 * math.cos(phase * 3.0).abs());
    canvas.save();
    canvas.translate(150, 18);
    canvas.scale(0.65 + a * 0.45);
    canvas.translate(-150, -18);
    _dynamicFill.color = MascotArt.cream.withValues(alpha: a);
    canvas.drawPath(MascotArt.fxSparkleA, _dynamicFill);
    canvas.drawPath(MascotArt.fxSparkleA, MascotArt.strokeInk20);
    canvas.restore();

    canvas.save();
    canvas.translate(102, 20);
    canvas.scale(0.65 + b * 0.45);
    canvas.translate(-102, -20);
    _dynamicFill.color = MascotArt.mint.withValues(alpha: b);
    canvas.drawPath(MascotArt.fxSparkleB, _dynamicFill);
    canvas.drawPath(MascotArt.fxSparkleB, MascotArt.strokeInk20);
    canvas.restore();
  }

  void _drawWaveArcs(Canvas canvas, double phase) {
    final a = reduced ? 0.9 : (0.45 + 0.55 * math.sin(phase * 4.0).abs());
    _dynamicStroke
      ..strokeWidth = 4.0
      ..color = MascotArt.ink.withValues(alpha: a);
    canvas.drawPath(MascotArt.propWaveArc1, _dynamicStroke);
    _dynamicStroke.color = MascotArt.coral.withValues(alpha: a);
    canvas.drawPath(MascotArt.propWaveArc2, _dynamicStroke);
  }

  void _drawSoundwaves(Canvas canvas, double mic, double phase) {
    final amp = reduced ? 0.6 : (0.35 + mic * 0.65);
    final outerAlpha = reduced ? 0.5 : (0.2 + mic * 0.8);
    final sway = reduced ? 0.0 : math.sin(phase * 6.0) * (1.5 + mic * 3.0);

    canvas.save();
    canvas.translate(-sway, 0);
    _dynamicStroke
      ..strokeWidth = 4.5
      ..color = MascotArt.mint.withValues(alpha: amp);
    canvas.drawPath(MascotArt.propSoundwaveL1, _dynamicStroke);
    _dynamicStroke.color = MascotArt.coral.withValues(alpha: outerAlpha);
    canvas.drawPath(MascotArt.propSoundwaveL2, _dynamicStroke);
    canvas.restore();

    canvas.save();
    canvas.translate(sway, 0);
    _dynamicStroke
      ..strokeWidth = 4.5
      ..color = MascotArt.mint.withValues(alpha: amp);
    canvas.drawPath(MascotArt.propSoundwaveR1, _dynamicStroke);
    _dynamicStroke.color = MascotArt.coral.withValues(alpha: outerAlpha);
    canvas.drawPath(MascotArt.propSoundwaveR2, _dynamicStroke);
    canvas.restore();
  }

  void _drawThoughtBubble(Canvas canvas, double phase) {
    final bob = reduced ? 0.0 : math.sin(phase * 2.0 + 0.8) * 5.0;
    canvas.save();
    canvas.translate(0, bob);
    canvas.drawCircle(const Offset(184, 54), 5, MascotArt.fillCream);
    canvas.drawCircle(const Offset(184, 54), 5, MascotArt.strokeInk35);
    canvas.drawCircle(const Offset(196, 42), 7, MascotArt.fillCream);
    canvas.drawCircle(const Offset(196, 42), 7, MascotArt.strokeInk35);
    canvas.drawRRect(MascotArt.thoughtRect, MascotArt.fillCream);
    canvas.drawRRect(MascotArt.thoughtRect, MascotArt.strokeInk45);
    canvas.drawLine(
      const Offset(209, 24),
      const Offset(235, 24),
      MascotArt.strokeMint40,
    );
    canvas.drawLine(
      const Offset(209, 34),
      const Offset(229, 34),
      MascotArt.strokeCoral40,
    );
    canvas.restore();
  }

  void _drawConfetti(Canvas canvas, double t) {
    final p = reduced ? 0.35 : t;
    final rise = math.sin(p * math.pi) * 18.0;
    final alpha = reduced ? 1.0 : (1.0 - (p - 0.7).clamp(0.0, 0.3) / 0.3);

    canvas.save();
    canvas.translate(-p * 8.0, -rise);
    _dynamicFill.color = MascotArt.gold.withValues(alpha: alpha);
    canvas.drawPath(MascotArt.confettiStarL, _dynamicFill);
    _dynamicStroke
      ..strokeWidth = 2.5
      ..color = MascotArt.ink.withValues(alpha: alpha);
    canvas.drawPath(MascotArt.confettiStarL, _dynamicStroke);
    _dynamicFill.color = MascotArt.mint.withValues(alpha: alpha);
    canvas.drawCircle(const Offset(72, 28), 5, _dynamicFill);
    canvas.drawCircle(const Offset(72, 28), 5, _dynamicStroke);
    canvas.restore();

    canvas.save();
    canvas.translate(p * 8.0, -rise);
    _dynamicFill.color = MascotArt.coral.withValues(alpha: alpha);
    canvas.drawPath(MascotArt.confettiStarR, _dynamicFill);
    _dynamicStroke
      ..strokeWidth = 2.5
      ..color = MascotArt.ink.withValues(alpha: alpha);
    canvas.drawPath(MascotArt.confettiStarR, _dynamicStroke);
    _dynamicFill.color = MascotArt.gold.withValues(alpha: alpha);
    canvas.drawCircle(const Offset(184, 26), 5, _dynamicFill);
    canvas.drawCircle(const Offset(184, 26), 5, _dynamicStroke);
    canvas.restore();
  }

  void _drawSleepZzz(Canvas canvas, double t) {
    void drawZ(Path z, double width, Color base, double offset) {
      final p = reduced ? 0.4 : (t + offset) % 1.0;
      final fade = reduced ? 0.85 : math.sin(p * math.pi);
      canvas.save();
      canvas.translate(p * 6.0, -p * 18.0);
      _dynamicStroke
        ..strokeWidth = width
        ..color = base.withValues(alpha: fade.clamp(0.0, 1.0));
      canvas.drawPath(z, _dynamicStroke);
      canvas.restore();
    }

    drawZ(MascotArt.sleepZ1, 4.0, MascotArt.ink, 0.0);
    drawZ(MascotArt.sleepZ2, 4.5, MascotArt.ink, 0.33);
    drawZ(MascotArt.sleepZ3, 5.0, MascotArt.mint, 0.66);
  }

  void _drawOfflineCloud(Canvas canvas, double phase) {
    final bob = reduced ? 0.0 : math.sin(phase) * 3.0;
    canvas.save();
    canvas.translate(0, bob);
    canvas.drawPath(MascotArt.propOfflineX, MascotArt.strokeCoral45);
    canvas.drawPath(MascotArt.propOfflineCloud, MascotArt.fillCream);
    canvas.drawPath(MascotArt.propOfflineCloud, MascotArt.strokeInk40);
    _dynamicStroke
      ..strokeWidth = 4.5
      ..color = MascotArt.coral;
    canvas.drawLine(
      const Offset(194, 58),
      const Offset(220, 32),
      _dynamicStroke,
    );
    canvas.restore();
  }

  void _drawConflictTri(Canvas canvas, double phase) {
    final pulse = reduced ? 1.0 : (0.94 + 0.08 * math.sin(phase * 3.0).abs());
    canvas.save();
    canvas.translate(210, 44);
    canvas.scale(pulse);
    canvas.translate(-210, -44);
    canvas.drawPath(MascotArt.propConflictTri, MascotArt.fillCoral);
    canvas.drawPath(MascotArt.propConflictTri, MascotArt.strokeInk55);
    _dynamicStroke
      ..strokeWidth = 5.0
      ..color = MascotArt.cream;
    canvas.drawLine(
      const Offset(210, 32),
      const Offset(210, 46),
      _dynamicStroke,
    );
    canvas.drawCircle(const Offset(210, 54), 2.8, MascotArt.fillCream);
    canvas.restore();
  }

  void _drawMicMutedBadge(Canvas canvas, double phase) {
    final bob = reduced ? 0.0 : math.sin(phase * 2.0) * 2.5;
    canvas.save();
    canvas.translate(212, 50 + bob);
    canvas.drawCircle(Offset.zero, 24, MascotArt.fillCream);
    canvas.drawCircle(Offset.zero, 24, MascotArt.strokeInk45);
    canvas.drawRRect(MascotArt.propMicBody, MascotArt.fillInk);
    canvas.drawPath(MascotArt.propMicStand, MascotArt.strokeInk35);
    _dynamicStroke
      ..strokeWidth = 5.0
      ..color = MascotArt.coral;
    canvas.drawLine(
      const Offset(-16, -16),
      const Offset(16, 16),
      _dynamicStroke,
    );
    canvas.restore();
  }

  void _drawQuestionMark(Canvas canvas, double phase) {
    final bob = reduced ? 0.0 : math.sin(phase * 2.0) * 4.0;
    canvas.save();
    canvas.translate(0, bob);
    _dynamicStroke
      ..strokeWidth = 6.0
      ..color = MascotArt.coral;
    canvas.drawPath(MascotArt.propQuestionMark, _dynamicStroke);
    canvas.drawCircle(const Offset(201, 52), 3.5, MascotArt.fillCoral);
    canvas.restore();
  }

  void _drawRescheduleCard(Canvas canvas, double phase) {
    final bob = reduced ? 0.0 : math.sin(phase * 2.0) * 3.0;
    canvas.save();
    canvas.translate(194, 126 + bob);
    canvas.drawRRect(MascotArt.propRescheduleRect, MascotArt.fillCream);
    canvas.drawRRect(MascotArt.propRescheduleRect, MascotArt.strokeInk45);
    canvas.drawPath(MascotArt.propRescheduleArrow, MascotArt.strokeMint45);
    canvas.drawPath(MascotArt.propRescheduleHead, MascotArt.strokeMint45);
    canvas.restore();
  }

  void _drawCalendarCard(Canvas canvas, double phase) {
    final bob = reduced ? 0.0 : math.sin(phase) * 3.0;
    canvas.save();
    canvas.translate(20, 128 + bob);
    canvas.rotate(-8.0 * math.pi / 180.0);
    canvas.drawRRect(MascotArt.propCalendarRect, MascotArt.fillCream);
    canvas.drawRRect(MascotArt.propCalendarRect, MascotArt.strokeInk50);
    canvas.drawPath(MascotArt.propCalendarHeader, MascotArt.fillCoral);
    canvas.drawPath(MascotArt.propCalendarHeader, MascotArt.strokeInk50);
    canvas.drawPath(MascotArt.propCalendarRings, MascotArt.strokeInk50);
    _dynamicStroke
      ..strokeWidth = 5.5
      ..color = MascotArt.mint;
    canvas.drawPath(MascotArt.propCalendarCheck, _dynamicStroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MascotPainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.reduced != reduced ||
      oldDelegate.level != level ||
      oldDelegate.handover != handover ||
      oldDelegate.trip != trip;
}
