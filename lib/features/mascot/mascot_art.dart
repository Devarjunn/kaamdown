import 'package:material_ui/material_ui.dart';

/// Exact palette, cached vector paths, and paints ported from ../svg/*.svg
/// (256x256 canonical coordinate space). Allocated once — zero churn in paint().
abstract final class MascotArt {
  static const ink = Color(0xFF15545B);
  static const gold = Color(0xFFF4B43A);
  static const shade = Color(0xFFC97D24);
  static const cream = Color(0xFFFFF7D6);
  static const coral = Color(0xFFDE6B4D);
  static const mint = Color(0xFF6EC5B8);
  static const glow = Color(0xFFFBE29D);

  // Tail (mascot_full.svg #tail)
  static final tail = Path()
    ..moveTo(158, 188)
    ..cubicTo(192, 192, 206, 178, 212, 162)
    ..cubicTo(216, 151, 226, 149, 229, 156);

  // Limbs in local joint space (mascot_full.svg #leg_left/#arm_left)
  static final legBody = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-11, -8, 22, 42),
        const Radius.circular(11),
      ),
    );
  static final legTip = Path()
    ..moveTo(-11, 19)
    ..lineTo(11, 19)
    ..lineTo(11, 23)
    ..arcToPoint(
      const Offset(-11, 23),
      radius: const Radius.circular(11),
      clockwise: true,
    )
    ..close();

  static final armBody = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-10, -6, 20, 44),
        const Radius.circular(10),
      ),
    );
  static final armTip = Path()
    ..moveTo(-10, 22)
    ..lineTo(10, 22)
    ..lineTo(10, 28)
    ..arcToPoint(
      const Offset(-10, 28),
      radius: const Radius.circular(10),
      clockwise: true,
    )
    ..close();

  // Torso & hip shades (mascot_full.svg #body)
  static final torsoBase = Path()
    ..moveTo(128, 130)
    ..cubicTo(156, 130, 172, 148, 172, 174)
    ..cubicTo(172, 196, 154, 206, 128, 206)
    ..cubicTo(102, 206, 84, 196, 84, 174)
    ..cubicTo(84, 148, 100, 130, 128, 130)
    ..close();
  static final hipLeft = Path()
    ..moveTo(85.4, 161.4)
    ..cubicTo(99, 170, 107, 185, 107.6, 202.2)
    ..cubicTo(93, 197, 84, 187, 84, 174)
    ..cubicTo(84, 169.5, 84.5, 165, 85.4, 161.4)
    ..close();
  static final hipRight = Path()
    ..moveTo(170.6, 161.4)
    ..cubicTo(157, 170, 149, 185, 148.4, 202.2)
    ..cubicTo(163, 197, 172, 187, 172, 174)
    ..cubicTo(172, 169.5, 171.5, 165, 170.6, 161.4)
    ..close();

  // Antenna stem (mascot_full.svg #antenna_stem)
  static final antennaStem = Path()
    ..moveTo(119, 58)
    ..quadraticBezierTo(124, 46, 125, 38)
    ..lineTo(131, 38)
    ..quadraticBezierTo(132, 46, 137, 58)
    ..close();

  // Head & face mask (mascot_full.svg #head_base/#face_mask)
  static final headBase = Path()
    ..moveTo(128, 56)
    ..cubicTo(166, 56, 184, 72, 184, 98)
    ..cubicTo(184, 124, 168, 136, 128, 136)
    ..cubicTo(88, 136, 72, 124, 72, 98)
    ..cubicTo(72, 72, 90, 56, 128, 56)
    ..close();
  static final faceMask = Path()
    ..moveTo(128, 75)
    ..cubicTo(140, 63, 165, 66, 168, 88)
    ..cubicTo(169, 95, 164, 99, 166, 105)
    ..cubicTo(170, 118, 156, 128, 128, 128)
    ..cubicTo(100, 128, 86, 118, 90, 105)
    ..cubicTo(92, 99, 87, 95, 88, 88)
    ..cubicTo(91, 66, 116, 63, 128, 75)
    ..close();

  // Collar & star (mascot_full.svg #collar/#star, plus #star_glow)
  static final collar = Path()
    ..moveTo(96, 135)
    ..quadraticBezierTo(128, 143, 160, 135)
    ..lineTo(157, 151)
    ..quadraticBezierTo(128, 158, 99, 151)
    ..close();
  static final star = Path()
    ..moveTo(128.0, 141.0)
    ..lineTo(131.06, 147.79)
    ..lineTo(138.46, 148.6)
    ..lineTo(132.95, 153.61)
    ..lineTo(134.47, 160.9)
    ..lineTo(128.0, 157.2)
    ..lineTo(121.53, 160.9)
    ..lineTo(123.05, 153.61)
    ..lineTo(117.54, 148.6)
    ..lineTo(124.94, 147.79)
    ..close();
  static final starGlow = Path()
    ..moveTo(128, 139)
    ..lineTo(131.8, 147.2)
    ..lineTo(140.8, 148.2)
    ..lineTo(134.1, 154.3)
    ..lineTo(135.9, 163.1)
    ..lineTo(128, 158.6)
    ..lineTo(120.1, 163.1)
    ..lineTo(121.9, 154.3)
    ..lineTo(115.2, 148.2)
    ..lineTo(124.2, 147.2)
    ..close();

  // Brows (mascot_brow_sprites.svg)
  static final browNormal = Path()
    ..moveTo(103, 80)
    ..quadraticBezierTo(109, 75, 115, 77)
    ..moveTo(153, 80)
    ..quadraticBezierTo(147, 75, 141, 77);
  static final browExcited = Path()
    ..moveTo(102, 78)
    ..quadraticBezierTo(109, 72, 116, 75)
    ..moveTo(154, 78)
    ..quadraticBezierTo(147, 72, 140, 75);
  static final browFocused = Path()
    ..moveTo(101, 81)
    ..lineTo(117, 84)
    ..moveTo(155, 81)
    ..lineTo(139, 84);

  // Eyes (mascot_eye_sprites.svg)
  static final eyesHappy = Path()
    ..moveTo(101, 97)
    ..quadraticBezierTo(110, 85, 119, 97)
    ..moveTo(137, 97)
    ..quadraticBezierTo(146, 85, 155, 97);
  static final eyesSleep = Path()
    ..moveTo(101, 97)
    ..quadraticBezierTo(110, 105, 119, 97)
    ..moveTo(137, 97)
    ..quadraticBezierTo(146, 105, 155, 97);

  // Mouths (mascot_mouth_sprites.svg)
  static final mouthCatSmile = Path()
    ..moveTo(117, 111)
    ..cubicTo(117, 119, 128, 119, 128, 112)
    ..cubicTo(128, 119, 139, 119, 139, 111);
  static final mouthOpenHappy = Path()
    ..moveTo(115, 110)
    ..quadraticBezierTo(128, 125, 141, 110)
    ..close();
  static final mouthThinkHmm = Path()
    ..moveTo(121, 114)
    ..quadraticBezierTo(128, 112, 135, 114);
  static final mouthSoftSmile = Path()
    ..moveTo(120, 112)
    ..quadraticBezierTo(128, 119, 136, 112);
  static final mouthWavy = Path()
    ..moveTo(118, 115)
    ..quadraticBezierTo(123, 110, 128, 115)
    ..quadraticBezierTo(133, 120, 138, 115);

  // Trip/startle sweat drop (mascot_scenario_prop_sprites.svg #prop_sweat_drop)
  static final propSweatDrop = Path()
    ..moveTo(78, 68)
    ..quadraticBezierTo(72, 77, 78, 81)
    ..quadraticBezierTo(84, 77, 78, 68)
    ..close();

  // Antenna FX & Scenario Props (mascot_antenna_fx_badge_sprites.svg & prop sprites)
  static final fxRingArcsL = Path()
    ..moveTo(105, 18)
    ..quadraticBezierTo(98, 27, 105, 36);
  static final fxRingArcsR = Path()
    ..moveTo(151, 18)
    ..quadraticBezierTo(158, 27, 151, 36);
  static final fxSparkleA = Path()
    ..moveTo(150, 10)
    ..lineTo(152, 16)
    ..lineTo(158, 18)
    ..lineTo(152, 20)
    ..lineTo(150, 26)
    ..lineTo(148, 20)
    ..lineTo(142, 18)
    ..lineTo(148, 16)
    ..close();
  static final fxSparkleB = Path()
    ..moveTo(102, 14)
    ..lineTo(103.5, 18.5)
    ..lineTo(108, 20)
    ..lineTo(103.5, 21.5)
    ..lineTo(102, 26)
    ..lineTo(100.5, 21.5)
    ..lineTo(96, 20)
    ..lineTo(100.5, 18.5)
    ..close();

  static final propWaveArc1 = Path()
    ..moveTo(206, 102)
    ..quadraticBezierTo(215, 110, 212, 121);
  static final propWaveArc2 = Path()
    ..moveTo(216, 96)
    ..quadraticBezierTo(227, 107, 223, 122);

  static final propSoundwaveL1 = Path()
    ..moveTo(32, 82)
    ..quadraticBezierTo(22, 98, 32, 114);
  static final propSoundwaveL2 = Path()
    ..moveTo(22, 72)
    ..quadraticBezierTo(10, 98, 22, 124);
  static final propSoundwaveR1 = Path()
    ..moveTo(224, 82)
    ..quadraticBezierTo(234, 98, 224, 114);
  static final propSoundwaveR2 = Path()
    ..moveTo(234, 72)
    ..quadraticBezierTo(246, 98, 234, 124);

  static final thoughtRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(200, 14, 44, 32),
    const Radius.circular(9),
  );

  static final confettiStarL = Path()
    ..moveTo(42, 40)
    ..lineTo(45, 47)
    ..lineTo(52, 50)
    ..lineTo(45, 53)
    ..lineTo(42, 60)
    ..lineTo(39, 53)
    ..lineTo(32, 50)
    ..lineTo(39, 47)
    ..close();
  static final confettiStarR = Path()
    ..moveTo(214, 36)
    ..lineTo(217, 43)
    ..lineTo(224, 46)
    ..lineTo(217, 49)
    ..lineTo(214, 56)
    ..lineTo(211, 49)
    ..lineTo(204, 46)
    ..lineTo(211, 43)
    ..close();

  static final sleepZ1 = Path()
    ..moveTo(186, 58)
    ..lineTo(198, 58)
    ..lineTo(186, 70)
    ..lineTo(198, 70);
  static final sleepZ2 = Path()
    ..moveTo(202, 38)
    ..lineTo(217, 38)
    ..lineTo(202, 53)
    ..lineTo(217, 53);
  static final sleepZ3 = Path()
    ..moveTo(218, 16)
    ..lineTo(236, 16)
    ..lineTo(218, 34)
    ..lineTo(236, 34);

  // Twin-bell alarm clock & ringing FX (mascot_alarm_ringing_sprites.svg)
  static final alarmBellL = Path()
    ..moveTo(191, 101)
    ..arcToPoint(
      const Offset(206, 90),
      radius: const Radius.circular(10),
      clockwise: true,
    )
    ..close();
  static final alarmBellR = Path()
    ..moveTo(218, 90)
    ..arcToPoint(
      const Offset(233, 101),
      radius: const Radius.circular(10),
      clockwise: true,
    )
    ..close();
  static final alarmHands = Path()
    ..moveTo(212, 115)
    ..lineTo(212, 106)
    ..moveTo(212, 115)
    ..lineTo(219, 117);
  static final alarmWaveL1 = Path()
    ..moveTo(32, 76)
    ..quadraticBezierTo(22, 94, 32, 112);
  static final alarmWaveL2 = Path()
    ..moveTo(22, 68)
    ..quadraticBezierTo(10, 94, 22, 120);
  static final alarmWaveR1 = Path()
    ..moveTo(235, 76)
    ..quadraticBezierTo(245, 94, 235, 112);
  static final alarmWaveR2 = Path()
    ..moveTo(244, 68)
    ..quadraticBezierTo(254, 94, 244, 120);
  static final alarmAntennaRays = Path()
    ..moveTo(108, 11)
    ..lineTo(113, 16)
    ..moveTo(148, 11)
    ..lineTo(143, 16)
    ..moveTo(106, 39)
    ..lineTo(112, 35)
    ..moveTo(150, 39)
    ..lineTo(144, 35);
  static final alarmShoutHighlight = Path()
    ..moveTo(122, 118)
    ..quadraticBezierTo(128, 114, 134, 118);

  // Scenario expressions & props (mascot_scenarios_sheet.svg & prop sprites)
  static final browConfused = Path()
    ..moveTo(101, 82)
    ..quadraticBezierTo(109, 80, 117, 83)
    ..moveTo(155, 75)
    ..quadraticBezierTo(147, 70, 139, 76);
  static final browWorried = Path()
    ..moveTo(101, 81)
    ..quadraticBezierTo(109, 77, 117, 74)
    ..moveTo(155, 81)
    ..quadraticBezierTo(147, 77, 139, 74);
  static final eyeWinkR = Path()
    ..moveTo(137, 97)
    ..quadraticBezierTo(146, 88, 155, 97);
  static final eyesX = Path()
    ..moveTo(103, 90)
    ..lineTo(117, 102)
    ..moveTo(117, 90)
    ..lineTo(103, 102)
    ..moveTo(139, 90)
    ..lineTo(153, 102)
    ..moveTo(153, 90)
    ..lineTo(139, 102);
  static final mouthFlat = Path()
    ..moveTo(120, 115)
    ..lineTo(136, 115);
  static final mouthFrown = Path()
    ..moveTo(118, 117)
    ..quadraticBezierTo(128, 110, 138, 117);
  static final antennaDroop = Path()
    ..moveTo(122, 57)
    ..quadraticBezierTo(132, 34, 150, 38);

  // s04_confused: prop_question_mark
  static final propQuestionMark = Path()
    ..moveTo(192, 26)
    ..cubicTo(192, 16, 210, 16, 210, 26)
    ..cubicTo(210, 33, 201, 35, 201, 42);

  // s07_calendar: prop_calendar
  static final propCalendarRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(0, 6, 52, 50),
    const Radius.circular(9),
  );
  static final propCalendarHeader = Path()
    ..moveTo(0, 15)
    ..cubicTo(0, 10, 4, 6, 9, 6)
    ..lineTo(43, 6)
    ..cubicTo(48, 6, 52, 10, 52, 15)
    ..lineTo(52, 22)
    ..lineTo(0, 22)
    ..close();
  static final propCalendarRings = Path()
    ..moveTo(15, 0)
    ..lineTo(15, 11)
    ..moveTo(37, 0)
    ..lineTo(37, 11);
  static final propCalendarCheck = Path()
    ..moveTo(15, 39)
    ..lineTo(23, 46)
    ..lineTo(38, 31);

  // s08_conflict: prop_conflict_tri
  static final propConflictTri = Path()
    ..moveTo(210, 18)
    ..lineTo(236, 62)
    ..lineTo(184, 62)
    ..close();

  // s12_reschedule: prop_reschedule_card
  static final propRescheduleRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(0, 8, 42, 36),
    const Radius.circular(8),
  );
  static final propRescheduleArrow = Path()
    ..moveTo(10, 26)
    ..cubicTo(12, 16, 26, 16, 30, 22);
  static final propRescheduleHead = Path()
    ..moveTo(24, 15)
    ..lineTo(32, 23)
    ..lineTo(22, 26);

  // s15_mic_muted: prop_mic_muted
  static final propMicBody = RRect.fromRectAndRadius(
    const Rect.fromLTWH(-6.5, -14, 13, 18),
    const Radius.circular(6.5),
  );
  static final propMicStand = Path()
    ..arcTo(const Rect.fromLTWH(-12, -14, 24, 24), 0, 3.141592653589793, true)
    ..moveTo(0, 10)
    ..lineTo(0, 15);

  // s16_offline: prop_offline_cloud
  static final propOfflineX = Path()
    ..moveTo(176, 26)
    ..lineTo(186, 36)
    ..moveTo(186, 26)
    ..lineTo(176, 36);
  static final propOfflineCloud = Path()
    ..moveTo(196, 54)
    ..cubicTo(192, 54, 189, 50, 190, 46)
    ..cubicTo(191, 42, 195, 40, 198, 41)
    ..cubicTo(200, 35, 209, 33, 214, 37)
    ..cubicTo(219, 37, 223, 41, 222, 46)
    ..cubicTo(226, 48, 225, 54, 220, 54)
    ..close();

  // Cached Paints (reused every frame)
  static final fillGold = Paint()..color = gold;
  static final fillShade = Paint()..color = shade;
  static final fillCream = Paint()..color = cream;
  static final fillCoral = Paint()..color = coral;
  static final fillMint = Paint()..color = mint;
  static final fillGlow = Paint()..color = glow;
  static final fillInk = Paint()..color = ink;

  static final strokeInk65 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 6.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk55 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk50 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5.0
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk45 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk40 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.0
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk35 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk30 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk75 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 7.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk60 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 6.0
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk25 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  static final strokeInk20 = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  static final tailOuter = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 15.0
    ..strokeCap = StrokeCap.round;
  static final tailInner = Paint()
    ..color = gold
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5.5
    ..strokeCap = StrokeCap.round;

  static final strokeMint45 = Paint()
    ..color = mint
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.5
    ..strokeCap = StrokeCap.round;
  static final strokeMint40 = Paint()
    ..color = mint
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.0
    ..strokeCap = StrokeCap.round;
  static final strokeCoral45 = Paint()
    ..color = coral
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.5
    ..strokeCap = StrokeCap.round;
  static final strokeCoral40 = Paint()
    ..color = coral
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.0
    ..strokeCap = StrokeCap.round;
}
