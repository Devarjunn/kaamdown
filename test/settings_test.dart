import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/kaamdown_app.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/settings/profile_page.dart';
import 'package:kaamdown/features/settings/settings_page.dart';
import 'package:kaamdown/features/tasks/personal_schedule.dart';
import 'package:kaamdown/features/tasks/task_filter.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kaamdown/reminders');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final saved = <String, String>{};
  setUp(() {
    saved.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final owner = call.arguments['owner'] as String;
      if (call.method == 'sync') {
        saved[owner] = call.arguments['data'] as String;
      }
      return saved[owner] ?? '{}';
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('night text, button labels and errors contrast with their surfaces', () {
    final scheme = HoneyPot.darkTheme.colorScheme;
    double contrast(Color lighter, Color darker) =>
        (lighter.computeLuminance() + .05) / (darker.computeLuminance() + .05);
    expect(
      contrast(scheme.onSurface, scheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(contrast(scheme.error, scheme.surface), greaterThanOrEqualTo(4.5));
    expect(contrast(HoneyPot.honey, HoneyPot.teal), greaterThanOrEqualTo(4.5));
  });

  Future<void> press(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Voice and privacy settings each have one home', (tester) async {
    final profile = DeviceProfile('qa')..ready = true;
    addTearDown(profile.dispose);
    await tester.pumpWidget(
      ProfileScope(
        profile: profile,
        onSignOut: () {},
        child: const KaamdownApp(
          home: SettingsPage(initialSection: SettingsSection.ai),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Voice & speech'), findsOneWidget);
    expect(find.text('AI & privacy'), findsOneWidget);
    expect(
      find.text('Allow Cloudflare fallback if Groq is busy'),
      findsOneWidget,
    );
    expect(profile.aiFallbackConsent, isFalse);
    await press(tester, 'Allow Cloudflare fallback if Groq is busy');
    expect(profile.aiFallbackConsent, isTrue);
    await press(tester, 'Allow Cloudflare fallback if Groq is busy');
    expect(profile.aiFallbackConsent, isFalse);
  });

  test(
    'new or unset preferences follow system theme and stay with owner',
    () async {
      saved['a'] = '{"language":"Tamil","reduced":true}';
      final a = DeviceProfile('a', email: 'a@example.invalid');
      await a.open();
      expect(a.themeMode, ThemeMode.system);
      expect(a.quietHoursEnabled, isFalse);
      a.updateTasks([]);
      a.change(() {
        a.followDevice = false;
        a.dark = true;
      });
      await a.sync();
      expect(saved['a'], isNot(contains('example.invalid')));
      await a.signOut();
      a.dispose();
      final b = DeviceProfile('b');
      await b.open();
      expect(b.themeMode, ThemeMode.system);
      b.dispose();
      final restored = DeviceProfile('a');
      await restored.open();
      expect(restored.themeMode, ThemeMode.dark);
      expect(restored.reduced, isTrue);
      expect(restored.language, 'Tamil');
      restored.updateTasks([]);
      restored.change(() => restored.dark = false);
      await restored.sync();
      restored.dispose();
      final lightOwner = DeviceProfile('a');
      await lightOwner.open();
      expect(lightOwner.themeMode, ThemeMode.light);
      lightOwner.dispose();
    },
  );

  testWidgets(
    'Profile keeps email read-only and delegates preferences and recovery',
    (tester) async {
      var resets = 0;
      var exits = 0;
      final profile = DeviceProfile(
        'a',
        email: 'a@example.invalid',
        name: 'Planner',
      )..ready = true;
      addTearDown(profile.dispose);
      await tester.pumpWidget(
        ProfileScope(
          profile: profile,
          onSignOut: () => exits++,
          onRecover: () => resets++,
          child: const KaamdownApp(home: ProfilePage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('a@example.invalid'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(Switch), findsNothing);
      // Redundant drawer removed; single clean Settings row & Reset password row.
      expect(find.byTooltip('Open profile menu'), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Reset password'), findsOneWidget);
      await press(tester, 'Reset password');
      await press(tester, 'Cancel');
      expect(resets, 0);
      await press(tester, 'Reset password');
      await press(tester, 'Sign out and continue');
      expect(resets, 1);
      expect(exits, 0);
    },
  );

  testWidgets(
    'Light, Dark and System theme selector updates in place at 200 percent',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);
      final device = tester.binding.platformDispatcher;
      device.platformBrightnessTestValue = Brightness.light;
      addTearDown(device.clearPlatformBrightnessTestValue);
      final profile = DeviceProfile('a')
        ..ready = true
        ..large = true
        ..reduced = true;
      profile.updateTasks([]);
      addTearDown(profile.dispose);
      await tester.pumpWidget(
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: const KaamdownApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();
      ColorScheme colors() =>
          Theme.of(tester.element(find.byType(SettingsPage))).colorScheme;
      expect(colors().surface, HoneyPot.vanilla);
      await press(tester, 'Appearance');
      await press(tester, 'Dark');
      expect(colors().surface, HoneyPot.night);
      expect(colors().onSurface, HoneyPot.vanilla);
      await press(tester, 'System');
      expect(colors().brightness, Brightness.light);
      device.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(colors().brightness, Brightness.dark);
      expect(
        find.textContaining('Following Android (dark mode)'),
        findsOneWidget,
      );
      await press(tester, 'Dark');
      expect(profile.themeMode, ThemeMode.dark);
      expect(jsonDecode(saved['a']!)['dark'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  group('V2-04 Profile', () {
    test('initials handle spaces, single names and non-Latin scripts', () {
      expect(profileInitials(null), isNull);
      expect(profileInitials('   '), isNull);
      expect(profileInitials('Demouser'), 'D');
      expect(profileInitials('Asha Kumari Nair'), 'AN');
      expect(profileInitials('राहुल शर्मा'), 'रश');
      expect(profileInitials('عائشة خان'), 'عخ');
    });

    testWidgets(
      'split card falls back from failed image, announces zero tiles and distinguishes reminder states',
      (tester) async {
        final profile =
            DeviceProfile('a', email: 'asha@example.invalid', name: 'Asha Nair')
              ..ready = true
              ..language = 'Hindi'
              ..enabled = true
              ..allowed = false
              ..start = 22 * 60
              ..end = 7 * 60;
        final schedule = PersonalSchedule()..replace([]);
        final opened = <TaskFilter>[];
        addTearDown(profile.dispose);
        addTearDown(schedule.dispose);

        await tester.pumpWidget(
          ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: PersonalScope(
              schedule: schedule,
              openTasks: () {},
              openFilter: (filter, _) => opened.add(filter),
              child: KaamdownApp(
                home: ProfilePage(
                  photo: MemoryImage(Uint8List.fromList([1, 2, 3])),
                  timeZone: 'IST',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Asha Nair'), findsOneWidget);
        expect(find.text('AN'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Profile avatar for Asha Nair, initials AN'),
          findsOneWidget,
        );
        expect(find.byTooltip('Open profile menu'), findsNothing);
        expect(find.byTooltip('Close profile'), findsOneWidget);
        expect(find.text('Hindi'), findsOneWidget);
        expect(find.text('IST'), findsOneWidget);
        expect(find.text('asha@example.invalid'), findsOneWidget);
        expect(find.text('Edit profile'), findsOneWidget);
        expect(
          find.bySemanticsLabel('0 Open. Open Open in Personal Tasks'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('0 Upcoming. Open Upcoming in Personal Tasks'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('0 Done. Open Done in Personal Tasks'),
          findsOneWidget,
        );
        expect(find.text('Reminders · Blocked by Android'), findsOneWidget);
        expect(
          find.text('Quiet hours · 10:00 PM – 7:00 AM (overnight)'),
          findsOneWidget,
        );

        await press(tester, 'Open');
        expect(opened, [TaskFilter.open]);

        profile.change(() => profile.enabled = false);
        await tester.pumpAndSettle();
        expect(find.text('Reminders · Off'), findsOneWidget);
        expect(find.textContaining('Quiet hours'), findsNothing);

        profile.change(() {
          profile.enabled = true;
          profile.allowed = true;
          profile.start = 13 * 60;
          profile.end = 14 * 60;
        });
        await tester.pumpAndSettle();
        expect(find.text('Reminders · On'), findsOneWidget);
        expect(find.text('Quiet hours · 1:00 PM – 2:00 PM'), findsOneWidget);

        // Quiet hours On/Off toggle remembers previous times when toggled back on.
        expect(profile.quietHoursEnabled, isTrue);
        profile.setQuietHoursEnabled(false);
        expect(profile.quietHoursEnabled, isFalse);
        expect(profile.start, profile.end);
        profile.setQuietHoursEnabled(true);
        expect(profile.quietHoursEnabled, isTrue);
        expect(profile.start, 13 * 60);
        expect(profile.end, 14 * 60);

        // Verify avatar provider preserves aspect ratio instead of stretching to 256x256.
        final img = boundedAvatarImage(Uint8List.fromList([1, 2, 3]));
        expect(img, isA<ResizeImage>());
        expect((img as ResizeImage).policy, ResizeImagePolicy.fit);
      },
    );

    testWidgets(
      'narrow 200 percent dark mode handles RTL names and long emails without overflow',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        final profile =
            DeviceProfile(
                'rtl',
                email: 'very.long.family.planner.address@example.invalid',
                name: 'عائشة خان',
              )
              ..ready = true
              ..large = true
              ..dark = true;
        final schedule = PersonalSchedule()..replace([]);
        addTearDown(profile.dispose);
        addTearDown(schedule.dispose);

        await tester.pumpWidget(
          ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: PersonalScope(
              schedule: schedule,
              openTasks: () {},
              child: const KaamdownApp(home: ProfilePage(timeZone: 'IST')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(find.text('عائشة خان')).textDirection,
          TextDirection.rtl,
        );
        expect(
          tester
              .widget<Text>(
                find.text('very.long.family.planner.address@example.invalid'),
              )
              .textDirection,
          TextDirection.ltr,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
