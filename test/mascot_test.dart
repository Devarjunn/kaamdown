import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/navigation/menu_sheet.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/mascot/mascot_boot_screen.dart';
import 'package:kaamdown/features/mascot/mascot_widget.dart';
import 'package:kaamdown/features/mascot/startup_logo.dart';
import 'package:kaamdown/features/tasks/task_feedback.dart';
import 'package:kaamdown/features/today/models/today_task.dart';
import 'package:kaamdown/features/today/widgets/task_cards.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<Uint8List> captureBytes(WidgetTester tester, Key key) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    image!.dispose();
    return data!.buffer.asUint8List();
  }

  testWidgets('all mascot states render and animate (not frozen)', (
    tester,
  ) async {
    for (final state in MascotState.values) {
      final key = ValueKey('cap-${state.name}');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: MascotWidget(state: state, size: 120),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final before = await captureBytes(tester, key);
      await tester.pump(const Duration(milliseconds: 900));
      final after = await captureBytes(tester, key);
      expect(
        after,
        isNot(equals(before)),
        reason: '${state.name} mascot must advance animation frames',
      );
    }
  });

  testWidgets('tap triggers spring hop reaction and disposes cleanly', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MascotWidget(
              state: MascotState.idle,
              size: 96,
              onTap: () => tapped++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(MascotWidget));
    expect(tapped, 1);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 700));
    // Unmount with active controllers — must throw no assertions.
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('listening mascot reacts to live level changes', (tester) async {
    final level = ValueNotifier<double>(0.0);
    addTearDown(level.dispose);
    const key = ValueKey('mic-cap');
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: MascotWidget(
                  state: MascotState.listening,
                  size: 120,
                  level: level,
                  interactive: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // With reduced motion enabled, frames stay completely still.
    final stillA = await captureBytes(tester, key);
    await tester.pump(const Duration(milliseconds: 800));
    final stillB = await captureBytes(tester, key);
    expect(stillB, equals(stillA));

    // Now with normal motion, changing level redraws soundwaves/rings.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: MascotWidget(
                state: MascotState.listening,
                size: 120,
                level: level,
                interactive: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final quiet = await captureBytes(tester, key);
    level.value = 1.0;
    await tester.pump();
    final loud = await captureBytes(tester, key);
    expect(loud, isNot(equals(quiet)));
  });

  testWidgets('MascotBootScreen renders boot mascot, retry, and sign-out', (
    tester,
  ) async {
    var retried = false;
    var signedOut = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: HoneyPot.darkTheme,
        home: MascotBootScreen(
          title: 'Kaamdown',
          subtitle: 'Private · Only you',
          onRetry: () => retried = true,
          onSignOut: () => signedOut = true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Waking up Kaamdown…'), findsOneWidget);
    expect(find.byType(KaamdownStartupLogo), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.tap(find.text('Sign out'));
    expect(retried, isTrue);
    expect(signedOut, isTrue);
  });

  testWidgets('TaskTicket, EmptyDay, and TaskFeedback wire mascot states', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HoneyPot.theme,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const SizedBox(height: 44),
                const TaskTicket(task: TodayTask('Buy milk'), short: false),
                const SizedBox(height: 48),
                const EmptyDay(finished: true),
                const SizedBox(height: 48),
                const EmptyDay(finished: false),
                const SizedBox(height: 16),
                TaskFeedback(
                  message: 'Task done',
                  celebrate: true,
                  onDismiss: () {},
                ),
                TaskFeedback(
                  message: 'Save failed',
                  failed: true,
                  celebrate: true,
                  onDismiss: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final mascots = tester
        .widgetList<MascotWidget>(find.byType(MascotWidget))
        .toList();
    // 1 idle on TaskTicket + 2 sleeping on EmptyDays + 1 celebrating on success feedback (not failed).
    expect(mascots.length, 4);
    expect(mascots.where((m) => m.state == MascotState.idle).length, 1);
    expect(mascots.where((m) => m.state == MascotState.sleeping).length, 2);
    expect(mascots.where((m) => m.state == MascotState.celebrating).length, 1);
  });

  testWidgets(
    'tripSignal triggers trip-and-fall animation and settles cleanly',
    (tester) async {
      final trip = ValueNotifier<int>(0);
      addTearDown(trip.dispose);
      const key = ValueKey('trip-cap');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: MascotWidget(
                  state: MascotState.idle,
                  size: 120,
                  tripSignal: trip,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final upright = await captureBytes(tester, key);
      trip.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 520));
      final fallen = await captureBytes(tester, key);
      expect(fallen, isNot(equals(upright)));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MenuSheet perches idle mascot with 4 destinations and no overflow at 360px 200%',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 760),
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: const MenuSheet(
              nextTitle: 'Walk dog',
              nextTime: '6:00 PM',
              animation: AlwaysStoppedAnimation(1.0),
              turnEnd: 0.35,
              still: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(MascotWidget), findsOneWidget);
      for (final label in ['Search', 'Insights', 'Profile', 'Settings']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );
}
