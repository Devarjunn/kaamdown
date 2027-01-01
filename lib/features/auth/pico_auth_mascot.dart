import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../mascot/mascot_art.dart';

/// High-level auth mood fed to Pico (NO password characters ever!).
enum PicoAuthMood {
  wavingHi,
  idle,
  lookingAtInput,
  coveringEyes,
  peekingPassword,
  loading,
  error,
  success,
  excited,
}

/// Short playful poke reactions when tapping Pico.
enum PicoPokeReaction {
  blink,
  wave,
  jump,
  surprise,
  antennaWobble,
  playfulSmile,
}

/// Expressive, tail-free hero Pico mascot for Kaamdown's auth screens.
/// - Welcome mode (`perchedOnArch: false`): full friendly waving hero on open canvas.
/// - Peek mode (`perchedOnArch: true`): rests both paws playfully over the curved arch edge.
/// - Strict privacy rule: NEVER receives or inspects password characters — only focus & visibility booleans.
/// - High-FPS: all static Paint objects cached, eye-tracking driven solely by ValueListenable (zero rebuilds while typing).
class PicoAuthMascot extends StatefulWidget {
  const PicoAuthMascot({
    required this.mood,
    required this.inputLookRatio,
    this.perchedOnArch = true,
    this.size = 156,
    this.reducedMotion = false,
    this.paused = false,
    this.onPoke,
    super.key,
  });

  final PicoAuthMood mood;
  final ValueListenable<double> inputLookRatio; // -1.0 (left) .. +1.0 (right)
  final bool perchedOnArch;
  final double size;
  final bool reducedMotion;
  final bool paused;
  final ValueChanged<PicoPokeReaction>? onPoke;

  @override
  State<PicoAuthMascot> createState() => _PicoAuthMascotState();
}

class _PicoAuthMascotState extends State<PicoAuthMascot>
    with TickerProviderStateMixin {
  late final AnimationController _ambientAnim;
  late final AnimationController _actionAnim;
  late final AnimationController _blinkAnim;
  Timer? _blinkTimer;
  Timer? _pokeTimer;
  PicoPokeReaction? _pokeReaction;
  int _pokeSeed = 0;

  bool get _shouldBreathe =>
      !widget.reducedMotion &&
      !widget.paused &&
      (widget.mood == PicoAuthMood.wavingHi ||
          widget.mood == PicoAuthMood.idle ||
          widget.mood == PicoAuthMood.lookingAtInput ||
          widget.mood == PicoAuthMood.loading);

  @override
  void initState() {
    super.initState();
    _ambientAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _actionAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    _blinkAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _syncAmbient();
    _scheduleBlink();
  }

  @override
  void didUpdateWidget(PicoAuthMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reducedMotion != oldWidget.reducedMotion ||
        widget.paused != oldWidget.paused ||
        widget.mood != oldWidget.mood) {
      _syncAmbient();
      if (widget.reducedMotion || widget.paused) {
        _blinkTimer?.cancel();
        _blinkAnim.value = 0;
      } else if (_blinkTimer == null || !_blinkTimer!.isActive) {
        _scheduleBlink();
      }
      if (!widget.reducedMotion &&
          !widget.paused &&
          widget.mood != oldWidget.mood &&
          (widget.mood == PicoAuthMood.success ||
              widget.mood == PicoAuthMood.excited ||
              widget.mood == PicoAuthMood.wavingHi)) {
        unawaited(_actionAnim.forward(from: 0));
      }
    }
  }

  void _syncAmbient() {
    if (_shouldBreathe) {
      if (!_ambientAnim.isAnimating) {
        unawaited(_ambientAnim.repeat(reverse: true));
      }
    } else {
      _ambientAnim.stop();
      _ambientAnim.value = 0.5;
    }
  }

  void _scheduleBlink() {
    _blinkTimer?.cancel();
    if (widget.reducedMotion || widget.paused) return;
    _blinkTimer = Timer(const Duration(milliseconds: 3600), () {
      if (!mounted || widget.reducedMotion || widget.paused) return;
      if (widget.mood == PicoAuthMood.wavingHi ||
          widget.mood == PicoAuthMood.idle ||
          widget.mood == PicoAuthMood.lookingAtInput) {
        _blinkAnim.forward(from: 0).then((_) {
          if (mounted) _blinkAnim.reverse();
        });
      }
      _scheduleBlink();
    });
  }

  void _handlePoke() {
    if (_pokeReaction != null) return;
    const reactions = PicoPokeReaction.values;
    final reaction = reactions[_pokeSeed % reactions.length];
    _pokeSeed++;
    setState(() => _pokeReaction = reaction);
    if (!widget.reducedMotion) {
      unawaited(HapticFeedback.selectionClick());
      unawaited(_actionAnim.forward(from: 0));
    }
    widget.onPoke?.call(reaction);
    _pokeTimer?.cancel();
    _pokeTimer = Timer(
      Duration(milliseconds: widget.reducedMotion ? 160 : 650),
      () {
        if (mounted) setState(() => _pokeReaction = null);
      },
    );
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _pokeTimer?.cancel();
    _ambientAnim.dispose();
    _actionAnim.dispose();
    _blinkAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Play with Pico',
    child: GestureDetector(
      key: const ValueKey('pico_mascot_target'),
      behavior: HitTestBehavior.opaque,
      onTap: _handlePoke,
      child: SizedBox(
        width: widget.size,
        height: widget.size * (widget.perchedOnArch ? 0.88 : 1.0),
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _HeroPicoPainter(
              ambient: _ambientAnim,
              action: _actionAnim,
              blink: _blinkAnim,
              inputLookRatio: widget.inputLookRatio,
              mood: widget.mood,
              pokeReaction: _pokeReaction,
              perchedOnArch: widget.perchedOnArch,
              reducedMotion: widget.reducedMotion,
            ),
          ),
        ),
      ),
    ),
  );
}

class _HeroPicoPainter extends CustomPainter {
  _HeroPicoPainter({
    required this.ambient,
    required this.action,
    required this.blink,
    required this.inputLookRatio,
    required this.mood,
    required this.pokeReaction,
    required this.perchedOnArch,
    required this.reducedMotion,
  }) : super(
         repaint: Listenable.merge([ambient, action, blink, inputLookRatio]),
       );

  final Animation<double> ambient;
  final Animation<double> action;
  final Animation<double> blink;
  final ValueListenable<double> inputLookRatio;
  final PicoAuthMood mood;
  final PicoPokeReaction? pokeReaction;
  final bool perchedOnArch;
  final bool reducedMotion;

  // Cached static paints to eliminate per-frame allocations on mobile GPUs.
  static final _gold = Paint()..color = MascotArt.gold;
  static final _coral = Paint()..color = MascotArt.coral;
  static final _mint = Paint()..color = MascotArt.mint;
  static final _cream = Paint()..color = MascotArt.cream;
  static final _ink = Paint()..color = MascotArt.ink;
  static final _glow = Paint()..color = MascotArt.glow;
  static final _shade = Paint()..color = MascotArt.shade;
  static final _cheek = Paint()
    ..color = MascotArt.coral.withValues(alpha: 0.42);
  static Paint _stroke(double w, {StrokeCap cap = StrokeCap.butt}) => Paint()
    ..color = MascotArt.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = cap;
  static final _stroke75 = _stroke(7.5);
  static final _stroke70 = _stroke(7.0);
  static final _stroke65 = _stroke(6.5);
  static final _stroke60 = _stroke(6.0);
  static final _stroke40 = _stroke(4.0);
  static final _stroke32 = _stroke(3.2);
  static final _stroke55Round = _stroke(5.5, cap: StrokeCap.round);
  static final _stroke48Round = _stroke(4.8, cap: StrokeCap.round);
  static final _stroke45Round = _stroke(4.5, cap: StrokeCap.round);
  static final _stroke40Round = _stroke(4.0, cap: StrokeCap.round);
  static final _sparkleWhite = Paint()
    ..color = Colors.white.withValues(alpha: 0.90);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 256.0;
    final amb = ambient.value; // 0..1 smooth oscillation
    final act = action.value;
    final bVal = blink.value;

    final breatheY = reducedMotion ? 0.0 : (amb - 0.5) * 6.0;
    final jumpY =
        !reducedMotion &&
            (pokeReaction == PicoPokeReaction.jump ||
                mood == PicoAuthMood.success ||
                mood == PicoAuthMood.excited)
        ? -math.sin(act * math.pi) * 18.0
        : 0.0;
    final headTilt = switch (mood) {
      PicoAuthMood.error => -0.09,
      PicoAuthMood.coveringEyes => 0.05,
      PicoAuthMood.peekingPassword => -0.05,
      PicoAuthMood.wavingHi => reducedMotion ? -0.03 : (amb - 0.5) * 0.06,
      _ => 0.0,
    };
    final antennaSwing = reducedMotion
        ? 0.0
        : (mood == PicoAuthMood.loading ||
              pokeReaction == PicoPokeReaction.antennaWobble)
        ? math.sin(amb * math.pi * 2) * 0.18
        : (amb - 0.5) * 0.07;

    final waving =
        mood == PicoAuthMood.wavingHi ||
        mood == PicoAuthMood.success ||
        mood == PicoAuthMood.excited ||
        pokeReaction == PicoPokeReaction.wave;
    final coverEyes =
        mood == PicoAuthMood.coveringEyes ||
        mood == PicoAuthMood.peekingPassword;
    final showSparkles =
        mood == PicoAuthMood.wavingHi ||
        mood == PicoAuthMood.success ||
        mood == PicoAuthMood.excited ||
        mood == PicoAuthMood.loading;

    canvas.save();
    canvas.scale(s, s);
    canvas.translate(0, (perchedOnArch ? 22 : 12) + breatheY + jumpY);

    // Subtle sparkle accents around hero Pico (keeps Peek/Latch charm).
    if (showSparkles) {
      final twinkle = reducedMotion
          ? 1.0
          : 0.72 + 0.28 * math.sin(amb * math.pi * 2);
      canvas.save();
      canvas.translate(22, 62);
      canvas.scale(twinkle);
      canvas.drawPath(MascotArt.fxSparkleA, _glow);
      canvas.restore();

      canvas.save();
      canvas.translate(206, 48);
      canvas.scale(0.85 * twinkle);
      canvas.drawPath(
        MascotArt.fxSparkleB,
        mood == PicoAuthMood.loading ? _mint : _sparkleWhite,
      );
      canvas.restore();
    }

    // Gentle body tilt around center.
    canvas.translate(128, 128);
    canvas.rotate(headTilt);
    canvas.translate(-128, -128);

    // Torso (and feet when not perched behind the arch).
    if (!perchedOnArch) {
      canvas.save();
      canvas.translate(106, 198);
      canvas.drawPath(MascotArt.legBody, _gold);
      canvas.drawPath(MascotArt.legTip, _cream);
      canvas.drawPath(MascotArt.legBody, _stroke65);
      canvas.restore();

      canvas.save();
      canvas.translate(150, 198);
      canvas.drawPath(MascotArt.legBody, _gold);
      canvas.drawPath(MascotArt.legTip, _cream);
      canvas.drawPath(MascotArt.legBody, _stroke65);
      canvas.restore();
    }

    canvas.drawPath(MascotArt.torsoBase, _gold);
    canvas.drawPath(MascotArt.hipLeft, _shade);
    canvas.drawPath(MascotArt.hipRight, _shade);
    canvas.drawPath(MascotArt.torsoBase, _stroke75);
    canvas.drawPath(MascotArt.collar, _ink);
    canvas.drawPath(MascotArt.collar, _stroke40);
    canvas.drawPath(
      mood == PicoAuthMood.success || mood == PicoAuthMood.excited
          ? MascotArt.starGlow
          : MascotArt.star,
      _glow,
    );

    // Antenna with wobble & mint glow during loading.
    canvas.save();
    canvas.translate(128, 56);
    canvas.rotate(antennaSwing);
    canvas.translate(-128, -56);
    canvas.drawPath(MascotArt.antennaStem, _gold);
    canvas.drawPath(MascotArt.antennaStem, _stroke70);
    final orbPaint = mood == PicoAuthMood.loading ? _mint : _coral;
    canvas.drawCircle(const Offset(128, 26), 12.5, orbPaint);
    canvas.drawCircle(const Offset(128, 26), 12.5, _stroke70);
    if (mood == PicoAuthMood.loading) {
      canvas.drawPath(MascotArt.fxRingArcsL, _stroke40Round);
      canvas.drawPath(MascotArt.fxRingArcsR, _stroke40Round);
    }
    canvas.restore();

    // Round ears.
    canvas.drawCircle(const Offset(60, 98), 24, _gold);
    canvas.drawCircle(const Offset(60, 98), 24, _stroke75);
    canvas.drawCircle(const Offset(62, 98), 11.5, _cream);
    canvas.drawCircle(const Offset(62, 98), 11.5, _stroke60);
    canvas.drawCircle(const Offset(196, 98), 24, _gold);
    canvas.drawCircle(const Offset(196, 98), 24, _stroke75);
    canvas.drawCircle(const Offset(194, 98), 11.5, _cream);
    canvas.drawCircle(const Offset(194, 98), 11.5, _stroke60);

    // Head & cream face mask.
    canvas.drawPath(MascotArt.headBase, _gold);
    canvas.drawPath(MascotArt.headBase, _stroke75);
    canvas.drawPath(MascotArt.faceMask, _cream);
    canvas.drawPath(MascotArt.faceMask, _stroke60);

    // Soft rosy cheeks.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(92, 114), width: 16, height: 9),
      _cheek,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(164, 114), width: 16, height: 9),
      _cheek,
    );

    // Brows.
    final brow = switch (mood) {
      PicoAuthMood.success || PicoAuthMood.excited => MascotArt.browExcited,
      PicoAuthMood.loading => MascotArt.browFocused,
      _ =>
        pokeReaction == PicoPokeReaction.surprise
            ? MascotArt.browExcited
            : MascotArt.browNormal,
    };
    canvas.drawPath(brow, _stroke45Round);

    // Eyes: big curious eyes tracking the focused input caret OR happy arcs OR blink.
    final lookX = mood == PicoAuthMood.lookingAtInput
        ? inputLookRatio.value.clamp(-1.0, 1.0) * 6.5
        : 0.0;
    final lookY = mood == PicoAuthMood.lookingAtInput ? 4.5 : 0.0;
    final closedEyes = (bVal > 0.6) || pokeReaction == PicoPokeReaction.blink;

    if (mood == PicoAuthMood.success ||
        mood == PicoAuthMood.excited ||
        pokeReaction == PicoPokeReaction.playfulSmile) {
      canvas.drawPath(MascotArt.eyesHappy, _stroke55Round);
    } else if (closedEyes) {
      canvas.drawPath(MascotArt.eyesSleep, _stroke55Round);
    } else {
      final eyeH = pokeReaction == PicoPokeReaction.surprise ? 32.0 : 28.0;
      final eyeW = 19.5;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(109 + lookX, 95 + lookY),
          width: eyeW,
          height: eyeH,
        ),
        _ink,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(147 + lookX, 95 + lookY),
          width: eyeW,
          height: eyeH,
        ),
        _ink,
      );
      // Friendly specular catchlights for big expressive "Peek" eyes.
      canvas.drawCircle(Offset(105 + lookX, 88 + lookY), 4.2, _sparkleWhite);
      canvas.drawCircle(Offset(143 + lookX, 88 + lookY), 4.2, _sparkleWhite);
    }

    // Mouth.
    final mouth = switch (mood) {
      PicoAuthMood.success || PicoAuthMood.excited => MascotArt.mouthOpenHappy,
      PicoAuthMood.error => MascotArt.mouthWavy,
      PicoAuthMood.loading => MascotArt.mouthThinkHmm,
      PicoAuthMood.coveringEyes => MascotArt.mouthSoftSmile,
      _ =>
        pokeReaction == PicoPokeReaction.surprise
            ? MascotArt.mouthThinkHmm
            : MascotArt.mouthCatSmile,
    };
    if (mood == PicoAuthMood.success || mood == PicoAuthMood.excited) {
      canvas.drawPath(mouth, _coral);
    }
    canvas.drawPath(mouth, _stroke48Round);

    if (mood == PicoAuthMood.error) {
      canvas.drawPath(MascotArt.propSweatDrop, _mint);
      canvas.drawPath(MascotArt.propSweatDrop, _stroke32);
    }

    // Arms / Paws!
    // Left arm
    canvas.save();
    if (coverEyes) {
      canvas.translate(88, 118);
      canvas.rotate(-2.42); // covers left eye squarely
    } else if (mood == PicoAuthMood.success || mood == PicoAuthMood.excited) {
      canvas.translate(82, 140);
      canvas.rotate(2.25);
    } else if (perchedOnArch) {
      // Cute resting paw gripping the curved arch edge!
      canvas.translate(84, 152);
      canvas.rotate(0.55);
    } else {
      canvas.translate(80, 148);
      canvas.rotate(0.42);
    }
    canvas.drawPath(MascotArt.armBody, _gold);
    canvas.drawPath(MascotArt.armTip, _cream);
    canvas.drawPath(MascotArt.armBody, _stroke65);
    canvas.restore();

    // Right arm
    canvas.save();
    if (mood == PicoAuthMood.peekingPassword) {
      // Lowers cleanly so Pico peeks mischievously through his fingers!
      canvas.translate(170, 134);
      canvas.rotate(2.05);
    } else if (mood == PicoAuthMood.coveringEyes) {
      canvas.translate(168, 118);
      canvas.rotate(2.42); // covers right eye squarely
    } else if (waving) {
      final waveSwing = reducedMotion
          ? 0.0
          : math.sin(amb * math.pi * 4) * 0.22;
      canvas.translate(184, 140);
      canvas.rotate(-1.92 + waveSwing);
    } else if (perchedOnArch) {
      canvas.translate(172, 152);
      canvas.rotate(-0.55);
    } else {
      canvas.translate(176, 148);
      canvas.rotate(-0.42);
    }
    canvas.drawPath(MascotArt.armBody, _gold);
    canvas.drawPath(MascotArt.armTip, _cream);
    canvas.drawPath(MascotArt.armBody, _stroke65);
    canvas.restore();

    // Friendly wave arcs clearly outside the right ear.
    if (waving && !coverEyes) {
      canvas.save();
      canvas.translate(22, -6);
      canvas.drawPath(MascotArt.propWaveArc1, _stroke40Round);
      canvas.drawPath(MascotArt.propWaveArc2, _stroke40Round);
      canvas.restore();
    }

    // Perched "Peek" paws drawn foreground-resting right along the arch curve!
    if (perchedOnArch && !coverEyes && !waving) {
      for (final cx in const [82.0, 174.0]) {
        final paw = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, 186), width: 34, height: 24),
          const Radius.circular(12),
        );
        canvas.drawRRect(paw, _gold);
        canvas.drawRRect(paw, _stroke60);
        // Tiny toe lines
        canvas.drawLine(Offset(cx - 6, 186), Offset(cx - 6, 195), _stroke32);
        canvas.drawLine(Offset(cx + 6, 186), Offset(cx + 6, 195), _stroke32);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeroPicoPainter oldDelegate) =>
      oldDelegate.mood != mood ||
      oldDelegate.pokeReaction != pokeReaction ||
      oldDelegate.perchedOnArch != perchedOnArch ||
      oldDelegate.reducedMotion != reducedMotion;
}
