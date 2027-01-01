import 'test_channels.dart';
import 'test_settle.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/kaamdown_app.dart';
import 'package:kaamdown/app/navigation/planner_shell.dart';
import 'package:kaamdown/app/navigation/planner_tabs.dart';
import 'package:kaamdown/app/navigation/wind_up_menu.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/today/models/today_task.dart';
import 'package:material_ui/material_ui.dart';

// The export's fixed diary belongs only in tests.
const sample = [
  TodayTask('Collect printouts', time: TimeOfDay(hour: 17, minute: 30)),
  TodayTask('Review lecture notes', time: TimeOfDay(hour: 19, minute: 0)),
  TodayTask('Return library books', done: true),
];

const scripts = [
  TodayTask('কাল সাতটায় মাকে ফোন করতে হবে। ফেরার পথে বই নিতে হবে।'),
  TodayTask('कल सुबह पुस्तकालय की किताबें वापस करनी हैं'),
  TodayTask('அம்மாவை அழைக்கவும்'),
  TodayTask('امی کو فون کرنا ہے', done: true),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadTestFonts();
  });
  setUp(installOptionalChannelMocks);
  tearDown(clearOptionalChannelMocks);

  testWidgets(
    'production starts with an empty day and honest capture actions',
    (tester) async {
      await tester.pumpWidget(const KaamdownApp());
      await settleFrames(tester);
      expect(find.text('Nothing planned today'), findsOneWidget);
      expect(find.text('Enjoy the free time.'), findsOneWidget);
      expect(find.text('0 of 0 done'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('Local ·'), findsNothing);
      expect(find.text(sample.first.title), findsNothing);
      for (final label in ['Type instead', 'Tap to talk']) {
        final target = label == 'Tap to talk'
            ? find.bySemanticsLabel('Tap to talk')
            : find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await settleFrames(tester);
        expect(find.textContaining('is not available'), findsOneWidget);
        await tester.tap(find.text('Back'));
        await settleFrames(tester);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('UI-02 tabs', () {
    testWidgets(
      'honey reverses from the visible outline and labels stay fixed',
      (tester) async {
        await preview(tester, sample);
        final tabs = PlannerTab.visibleTabs;
        final labels = [
          for (final tab in tabs) tester.getCenter(tabLabel(tab)),
        ];
        final rest = honeyBounds(tester);
        final count = tabs.length;
        expect(rest.center.dx, closeTo(390 / (count * 2), .01));
        final lastTab = tabs.last;
        await tester.tap(tabLabel(lastTab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 235));
        final travelling = honeyBounds(tester);
        await capture(tester, 'flutter-honey-midpoint');
        expect(travelling.width, greaterThan(rest.width));
        expect(
          travelling.center.dx,
          inExclusiveRange(390 / (count * 2), 390 * (count * 2 - 1) / (count * 2)),
        );
        for (final tab in tabs) {
          expect(tester.getCenter(tabLabel(tab)), labels[tab.index]);
        }
        await tester.tap(tabLabel(PlannerTab.today));
        await tester.pump();
        expect(honeyBounds(tester), travelling);
        await tester.pump(const Duration(milliseconds: 470));
        expect(honeyBounds(tester), rest);
        await tester.tap(tabLabel(PlannerTab.tasks));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(honeyBounds(tester).width, greaterThan(rest.width));
        await tester.pump(const Duration(milliseconds: 240));
        expect(
          honeyBounds(tester).center.dx,
          closeTo(390 * (tabs.indexOf(PlannerTab.tasks) + .5) / count, .01),
        );
        expectSelected(tester, PlannerTab.tasks);
        await capture(tester, 'flutter-tasks');
      },
    );

    testWidgets('View all, Menu, tab history and scroll survive navigation', (
      tester,
    ) async {
      final tasks = List.generate(
        18,
        (i) => TodayTask('Task $i', time: TimeOfDay(hour: i, minute: 0)),
      );
      await preview(tester, tasks, size: const Size(360, 760));
      await tester.scrollUntilVisible(
        find.text('View all'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await settleFrames(tester);
      final y = tester.getTopLeft(find.text('View all')).dy;
      await tester.tap(find.text('View all'));
      await settleFrames(tester);
      expectSelected(tester, PlannerTab.tasks);
      expect(find.text('Task 0'), findsOneWidget);
      await tester.tap(find.text('Menu'));
      await settleFrames(tester);
      expect(
        find.textContaining(RegExp('Up next · Personal: .*Task 0')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      expectSelected(tester, PlannerTab.tasks);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await settleFrames(tester);
      final rowY = tester.getTopLeft(find.text('Task 6')).dy;
      await tester.tap(tabLabel(PlannerTab.ask));
      await settleFrames(tester);
      expect(find.text('What can I help you with?'), findsOneWidget);
      await tester.tap(find.text('Menu'));
      await settleFrames(tester);
      await tester.tap(find.text('Close'));
      await settleFrames(tester);
      expectSelected(tester, PlannerTab.ask);
      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      expectSelected(tester, PlannerTab.tasks);
      expect(tester.getTopLeft(find.text('Task 6')).dy, rowY);
      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      expectTodaySelected(tester);
      expect(tester.getTopLeft(find.text('View all')).dy, y);
    });

    testWidgets(
      'compact previews settle instantly with reduced motion and on resize',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await preview(tester, const [], size: const Size(360, 760), scale: 2);
        final tabs = PlannerTab.visibleTabs;
        final count = tabs.length;
        for (final tab in [PlannerTab.ask, PlannerTab.tasks]) {
          await tester.tap(tabLabel(tab));
          await tester.pump();
          expectSelected(tester, tab);
          expect(
            honeyBounds(tester).center.dx,
            closeTo(360 * (tabs.indexOf(tab) + .5) / count, .01),
          );
          if (tab == PlannerTab.ask) {
            expect(find.text('What can I help you with?'), findsOneWidget);
          } else {
            expect(find.text('Preview'), findsOneWidget);
          }
          await capture(tester, 'flutter-compact-${tab.name}');
          await tester.tap(find.text('Menu'));
          await settleFrames(tester);
          await tester.binding.handlePopRoute();
          await settleFrames(tester);
          expectSelected(tester, tab);
        }
        tester.view.physicalSize = const Size(430, 932);
        await settleFrames(tester);
        expect(
          honeyBounds(tester).center.dx,
          closeTo(430 * (tabs.indexOf(PlannerTab.tasks) + .5) / count, .01),
        );
        await tester.tap(tabLabel(PlannerTab.today));
        await settleFrames(tester);
        expectTodaySelected(tester);
      },
    );
  });

  testWidgets(
    'populated ticket, completed row and menu match the reference data',
    (tester) async {
      await preview(tester, sample);
      expect(find.text('Monday, 21 December'), findsOneWidget);
      expect(find.textContaining('Good afternoon'), findsOneWidget);
      expect(find.textContaining('Kolkata'), findsNothing);
      expect(find.text('1 of 3'), findsOneWidget);
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.text(sample[0].title), findsOneWidget);
      expect(find.text(sample[1].title), findsOneWidget);
      // Completed row is collapsed until tapped.
      expect(find.text(sample.last.title), findsNothing);
      await capture(tester, 'flutter-today');
      await tester.tap(find.text('Completed'));
      await settleFrames(tester);
      expect(find.text(sample.last.title), findsOneWidget);
      expect(
        tester.widget<Text>(find.text(sample.last.title)).style!.decoration,
        TextDecoration.lineThrough,
      );
      await tester.tap(find.text('Menu'));
      await settleFrames(tester);
      expect(
        find.textContaining(
          RegExp('Up next · Personal: .*Collect printouts.*5:30 PM'),
        ),
        findsOneWidget,
      );
      await capture(tester, 'flutter-menu');
      expect(find.text('Search'), findsOneWidget);
      expect(find.text('Insights'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      await tester.tap(find.text('Search'));
      await settleFrames(tester);
      expect(find.textContaining('not available'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      await tester.tap(find.text('Close'));
      await settleFrames(tester);
      expect(find.text('Profile'), findsNothing);
      expect(find.text('1 of 3'), findsOneWidget);
    },
  );

  testWidgets(
    'Today and Menu controls meet Android target and label guidelines',
    (tester) async {
      await preview(tester, sample);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.text('Menu'));
      await settleFrames(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    },
  );

  testWidgets('compact empty day at 200% allows adding and closing Menu', (
    tester,
  ) async {
    await preview(tester, const [], size: const Size(360, 760), scale: 2);
    await tester.scrollUntilVisible(
      find.text('Type instead'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await settleFrames(tester);
    await tester.tap(find.text('Type instead'));
    await settleFrames(tester);
    expect(find.textContaining('not available'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleFrames(tester);
    await tester.scrollUntilVisible(
      find.text('Menu'),
      -160,
      scrollable: find.byType(Scrollable).first,
    );
    await settleFrames(tester);
    await capture(tester, 'flutter-compact');
    await tester.tap(find.text('Menu'));
    await settleFrames(tester);
    await capture(tester, 'flutter-compact-menu');
    await tester.tap(find.text('Close'));
    await settleFrames(tester);
    expectTodaySelected(tester);
  });

  testWidgets('earliest open task wins without changing the input list', (
    tester,
  ) async {
    final original = sample.reversed.toList();
    await preview(tester, original);
    expect(
      tester.getTopLeft(find.text(sample.first.title)).dy,
      lessThan(tester.getTopLeft(find.text(sample[1].title)).dy),
    );
    expect(original.first, sample.last);
    await preview(tester, [sample.last]);
    expect(find.text('All done for today'), findsOneWidget);
    expect(find.text('1 of 1'), findsOneWidget);
  });

  testWidgets(
    'knob turns first, paper unfolds and system Back restores Today',
    (tester) async {
      await preview(tester, const []);
      await capture(tester, 'flutter-empty');
      await tester.tap(find.text('Menu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      expect(turns(tester), closeTo(.125, .01));
      expect(find.text('Search'), findsNothing);
      await tester.pump(const Duration(milliseconds: 80));
      expect(turns(tester), .25);
      final start = tester.getTopLeft(find.text('Search')).dx;
      await settleFrames(tester);
      expect(tester.getTopLeft(find.text('Search')).dx, lessThan(start));
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Your day at a glance'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleFrames(tester);
      expect(find.text('Close'), findsNothing);
      expect(turns(tester), 0);
      expectTodaySelected(tester);
    },
  );

  testWidgets('Menu hinge edges and single Close dismissal', (tester) async {
    await preview(tester, const []);
    await tester.tap(find.text('Menu'));
    await settleFrames(tester);

    final hinge = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).color == HoneyPot.ochre,
    );
    final decoration =
        tester.widget<Container>(hinge).decoration! as BoxDecoration;
    expect(tester.getSize(hinge).width, 12);
    expect(
      decoration.border,
      const Border.symmetric(horizontal: HoneyPot.edge),
    );
    // Single visible dismissal mechanism (Close rail) — no duplicate Back button.
    expect(find.text('Close'), findsOneWidget);
    expect(find.text('Back'), findsNothing);
    await tester.tap(find.text('Close'));
    await settleFrames(tester);
    expectTodaySelected(tester);
  });

  testWidgets('Back can cancel both phases and the winder works again', (
    tester,
  ) async {
    await preview(tester, sample);
    for (final delay in [45, 160, 350]) {
      await tester.tap(find.text('Menu'));
      await tester.pump();
      await tester.pump(Duration(milliseconds: delay));
      if (delay < 310) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.text('Close'));
      }
      await settleFrames(tester);
      expect(find.text('Profile'), findsNothing);
      expectTodaySelected(tester);
    }
  });

  testWidgets('reduced motion opens and closes immediately without a turn', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await preview(tester, const []);
    await tester.tap(find.text('Menu'));
    await tester.pump();
    expect(find.text('Profile').hitTestable(), findsOneWidget);
    expect(turns(tester), 0);
    await tester.tap(find.text('Close'));
    await tester.pump();
    expect(find.text('Profile'), findsNothing);
  });

  for (final size in const [Size(360, 760), Size(390, 844), Size(430, 932)]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('scrollable scripts and menu at $size, text $scale', (
        tester,
      ) async {
        await preview(tester, scripts, size: size, scale: scale);
        for (final task in scripts.take(3)) {
          await tester.scrollUntilVisible(
            find.text(task.title),
            200,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.scrollUntilVisible(
          find.text('Completed'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Completed'));
        await settleFrames(tester);
        await tester.tap(find.text('Completed'));
        await settleFrames(tester);
        await tester.scrollUntilVisible(
          find.text(scripts.last.title),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          tester.widget<Text>(find.text(scripts.last.title)).textDirection,
          TextDirection.rtl,
        );
        await tester.scrollUntilVisible(
          find.text('Menu'),
          -180,
          scrollable: find.byType(Scrollable).first,
        );
        await settleFrames(tester);
        final y = tester.getTopLeft(find.text('Menu')).dy;
        await tester.tap(find.text('Menu'));
        await settleFrames(tester);
        await tester.ensureVisible(find.text('Profile'));
        await settleFrames(tester);
        expect(find.text('Profile').hitTestable(), findsOneWidget);
        await tester.binding.handlePopRoute();
        await settleFrames(tester);
        expect(tester.getTopLeft(find.text('Menu')).dy, y);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

double turns(WidgetTester tester) => tester
    .widget<RotationTransition>(
      find.descendant(
        of: find.byType(WindUpMenu),
        matching: find.byType(RotationTransition),
      ),
    )
    .turns
    .value;

Finder tabLabel(PlannerTab tab) => find.descendant(
  of: find.byType(PlannerTabs),
  matching: find.text(tab.label),
);

Rect honeyBounds(WidgetTester tester) {
  final clip = find.descendant(
    of: find.byType(PlannerTabs),
    matching: find.byType(ClipPath),
  );
  return tester
      .widget<ClipPath>(clip)
      .clipper!
      .getClip(tester.getSize(clip))
      .getBounds();
}

void expectTodaySelected(WidgetTester tester) =>
    expectSelected(tester, PlannerTab.today);

void expectSelected(WidgetTester tester, PlannerTab selected) {
  expect(
    tester.getSemantics(tabLabel(selected)).flagsCollection.isSelected,
    ui.Tristate.isTrue,
  );
}

Future<void> preview(
  WidgetTester tester,
  List<TodayTask> tasks, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // PNG decoding runs on the engine, outside the test's simulated clock.
  if (const String.fromEnvironment('PREVIEW_DIR').isNotEmpty) {
    await tester.pumpWidget(const SizedBox.shrink());
    final context = tester.element(find.byType(SizedBox).first);
    await tester.runAsync(() async {
      final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
      await Future.wait([
        for (final path in assets.listAssets().where((p) => p.endsWith('.png')))
          precacheImage(AssetImage(path), context),
      ]);
    });
  }
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('phone'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: HoneyPot.theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: PlannerShell(
          tasks: tasks,
          name: 'Demouser',
          zone: 'Kolkata',
          fixedTime: DateTime(2026, 12, 21, 16),
        ),
      ),
    ),
  );
  await settleFrames(tester);
}

// Opt-in snapshots for comparing a local reference. Normal tests write nothing.
Future<void> capture(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('PREVIEW_DIR');
  if (directory.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('phone')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$directory/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });
}
