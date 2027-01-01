import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/mascot/mascot_boot_screen.dart';
import 'package:kaamdown/features/mascot/startup_logo.dart';
import 'package:material_ui/material_ui.dart';

import 'test_channels.dart';
import 'test_settle.dart';

const _previewDir = String.fromEnvironment('PREVIEW_DIR');

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  if (_previewDir.isEmpty) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = boundary.toImageSync(pixelRatio: 2);
  final bytes = await tester.runAsync(() async {
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  img.dispose();
  if (bytes != null) {
    final dir = Directory(_previewDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('$_previewDir/$name.png').writeAsBytesSync(bytes);
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadTestFonts();
  });

  testWidgets(
    'KaamdownStartupLogo animates smoothly, disposes cleanly, and renders on mobile sizes',
    (tester) async {
      final key = GlobalKey();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: HoneyPot.theme,
            home: const MascotBootScreen(
              title: 'Kaamdown',
              subtitle: 'Private · Only you',
              message: 'Checking sign-in…',
            ),
          ),
        ),
      );
      await settleFrames(tester, total: const Duration(milliseconds: 520));
      expect(find.byType(KaamdownStartupLogo), findsOneWidget);
      expect(find.text('Checking sign-in…'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capturePng(tester, key, 'startup_logo_swing');

      // Compact 360x760 mobile screen at 200% text scaling -> zero overflow.
      tester.view.physicalSize = const Size(360, 760);
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 760),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MascotBootScreen(
              title: 'Kaamdown',
              subtitle: 'Private · Only you',
              message: 'Could not restore sign-in. Check your connection.',
              showProgress: false,
              onRetry: () {},
              onSignOut: () {},
            ),
          ),
        ),
      );
      await settleFrames(tester);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Dispose cleanly when navigating away from startup screen.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'KaamdownStartupLogo respects reduced motion with static centered pose',
    (tester) async {
      final key = GlobalKey();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: HoneyPot.theme,
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: MascotBootScreen(
                title: 'Kaamdown',
                subtitle: 'Private · Only you',
                message: 'Waking up Kaamdown…',
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await _capturePng(tester, key, 'startup_logo_reduced');

      // Verify clean unmount under reduced motion too.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
}
