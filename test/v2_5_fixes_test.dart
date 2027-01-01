import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/ask/ask_page.dart';
import 'package:kaamdown/features/settings/alarm_ringing_view.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/settings/reminder_control.dart';
import 'package:kaamdown/features/settings/settings_page.dart';
import 'package:kaamdown/features/workspaces/workspace_errors.dart';
import 'package:kaamdown/features/workspaces/workspace_models.dart';
import 'package:kaamdown/features/workspaces/workspace_repository.dart';
import 'package:kaamdown/features/workspaces/workspaces_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import 'test_channels.dart';
import 'test_settle.dart';

const _previewDir = String.fromEnvironment('PREVIEW_DIR');

class _FakeSchemaRepo implements WorkspaceRepository, WorkspaceSchemaAware {
  _FakeSchemaRepo({
    this.workspaces = const [],
    this.throwOnList,
    this.schemaUpdateNeeded = false,
  });

  @override
  final String ownerId = 'user-1';
  @override
  bool schemaUpdateNeeded;
  List<Workspace> workspaces;
  Object? throwOnList;

  @override
  Future<List<Workspace>> listWorkspaces() async {
    if (throwOnList != null) throw throwOnList!;
    return [...workspaces];
  }

  @override
  Future<List<OwnershipTransfer>> listIncomingTransfers() async => const [];
  @override
  Future<List<SharedTask>> listTasks(String workspaceId) async => const [];
  @override
  Future<Uint8List?> downloadLogo(String workspaceId, String path) async =>
      throw const StorageException('Bucket not found', statusCode: '404');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
    installOptionalChannelMocks();
    await loadTestFonts();
  });

  tearDownAll(clearOptionalChannelMocks);

  group('FIX-01 · Ask snackbar auto-dismiss and lifecycle', () {
    testWidgets(
      'auto-dismisses after 3s even with SnackBarAction and resets highlight',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: HoneyPot.theme,
            home: Scaffold(body: AskPage(onAddTask: () {})),
          ),
        );
        await settleFrames(tester);

        await tester.tap(find.text('Plan my day'));
        await settleFrames(tester);
        expect(
          find.text('AI service is not connected yet. Use Add task instead.'),
          findsOneWidget,
        );
        expect(find.text('Add task'), findsOneWidget);

        // Wait past 3s duration + exit animation.
        await tester.pump(const Duration(seconds: 3));
        await settleFrames(tester);
        expect(
          find.text('AI service is not connected yet. Use Add task instead.'),
          findsNothing,
        );
      },
    );

    testWidgets('repeated taps replace notice cleanly and Add task works', (
      tester,
    ) async {
      var addCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: Scaffold(body: AskPage(onAddTask: () => addCalls++)),
        ),
      );
      await settleFrames(tester);

      await tester.tap(find.text('Plan my day'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Summarise today'));
      await settleFrames(tester);

      expect(
        find.text('AI service is not connected yet. Use Add task instead.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Add task'));
      await settleFrames(tester);
      expect(addCalls, 1);
      expect(
        find.text('AI service is not connected yet. Use Add task instead.'),
        findsNothing,
      );
    });

    testWidgets(
      'leaving Ask closes only Ask snackbar and preserves Undo snackbar',
      (tester) async {
        final active = ValueNotifier<bool>(true);
        final messengerKey = GlobalKey<ScaffoldMessengerState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: HoneyPot.theme,
            scaffoldMessengerKey: messengerKey,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: active,
                builder: (_, isActive, _) =>
                    AskPage(isActive: isActive, onAddTask: () {}),
              ),
            ),
          ),
        );
        await settleFrames(tester);

        // Trigger Ask snackbar, then deactivate Ask -> must close.
        await tester.tap(find.text('Plan my day'));
        await settleFrames(tester);
        expect(
          find.text('AI service is not connected yet. Use Add task instead.'),
          findsOneWidget,
        );
        active.value = false;
        await settleFrames(tester);
        expect(
          find.text('AI service is not connected yet. Use Add task instead.'),
          findsNothing,
        );

        // Show an unrelated Task Undo snackbar, activate & deactivate Ask -> Undo stays.
        messengerKey.currentState!.showSnackBar(
          const SnackBar(content: Text('Task marked done · Undo')),
        );
        await tester.pump();
        active.value = true;
        await tester.pump();
        active.value = false;
        await tester.pump();
        expect(find.text('Task marked done · Undo'), findsOneWidget);
        active.dispose();
      },
    );
  });

  group('FIX-02 · Shared workspace error classification and fallback', () {
    test('classifies database, auth, permission, storage, network and parse errors', () {
      expect(
        classifyWorkspaceError(
          const PostgrestException(
            message: 'column logo_path does not exist',
            code: '42703',
          ),
          fallback: 'fallback',
        ).kind,
        WorkspaceErrorKind.missingMigration,
      );
      expect(
        classifyWorkspaceError(
          const PostgrestException(
            message: 'relation missing',
            code: 'PGRST205',
          ),
          fallback: 'fallback',
        ).kind,
        WorkspaceErrorKind.missingMigration,
      );
      expect(
        classifyWorkspaceError(
          const AuthException('JWT expired', statusCode: '401'),
          fallback: 'fallback',
        ).kind,
        WorkspaceErrorKind.authRequired,
      );
      expect(
        classifyWorkspaceError(
          const PostgrestException(message: 'permission denied', code: '42501'),
          fallback: 'fallback',
        ).kind,
        WorkspaceErrorKind.permissionDenied,
      );
      expect(
        classifyWorkspaceError(
          const StorageException('Bucket not found', statusCode: '404'),
          fallback: 'fallback',
        ).kind,
        WorkspaceErrorKind.storageUnavailable,
      );
      expect(
        classifyWorkspaceError(
          const SocketException('No route to host'),
          fallback: 'fallback',
        ).kind,
        WorkspaceErrorKind.network,
      );
      expect(
        classifyWorkspaceError(
          const FormatException('Bad JSON'),
          fallback: 'fallback',
        ).kind,
        WorkspaceErrorKind.invalidResponse,
      );
    });

    testWidgets(
      'degraded V2.5 schema keeps valid groups visible with clear notice and initials fallback',
      (tester) async {
        final key = GlobalKey();
        final repo = _FakeSchemaRepo(
          schemaUpdateNeeded: true,
          workspaces: [
            Workspace(
              id: 'ws-1',
              name: 'Nandy Family',
              kind: WorkspaceKind.family,
              ownerId: 'user-1',
              createdAt: DateTime.utc(2026, 12, 24),
              logoPath: 'ws-1/missing.webp',
            ),
          ],
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: HoneyPot.theme,
              home: WorkspacesPage(repository: repo),
            ),
          ),
        );
        await settleFrames(tester);

        expect(find.text('Nandy Family'), findsOneWidget);
        expect(find.text('NF'), findsOneWidget);
        expect(
          find.textContaining('pending V2.5 database update'),
          findsOneWidget,
        );
        expect(find.text('No shared groups yet'), findsNothing);
        await _capturePng(tester, key, 'fix_shared_schema_notice');
      },
    );

    testWidgets(
      'load failure shows accurate message without fake empty state',
      (tester) async {
        final repo = _FakeSchemaRepo(
          throwOnList: const PostgrestException(
            message: 'column workspaces.logo_path does not exist',
            code: '42703',
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: HoneyPot.theme,
            home: WorkspacesPage(repository: repo),
          ),
        );
        await settleFrames(tester);

        expect(find.textContaining('pending database update'), findsOneWidget);
        expect(find.text('No shared groups yet'), findsNothing);
        expect(find.textContaining('Check your connection'), findsNothing);
      },
    );

    testWidgets('empty account with no error shows honest empty state', (
      tester,
    ) async {
      final repo = _FakeSchemaRepo(workspaces: const []);
      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: WorkspacesPage(repository: repo),
        ),
      );
      await settleFrames(tester);

      expect(find.text('No shared groups yet'), findsOneWidget);
    });
  });

  group('FIX-04 · Alarm permissions UI in Settings and ReminderControl', () {
    testWidgets(
      'Settings shows Alarm permissions statuses and invokes settings channels',
      (tester) async {
        final calls = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          const MethodChannel('kaamdown/reminders'),
          (call) async {
            calls.add(call.method);
            if (call.method == 'open' || call.method == 'sync') {
              return jsonEncode({
                'enabled': true,
                'allowed': true,
                'exactAllowed': false,
                'fullScreenAllowed': false,
                'alarmChannelAllowed': true,
              });
            }
            return null;
          },
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            const MethodChannel('kaamdown/reminders'),
            null,
          ),
        );

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final profile = DeviceProfile('user-1');
        await profile.open();
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: HoneyPot.theme,
              home: ProfileScope(
                profile: profile,
                onSignOut: () {},
                child: const SettingsPage(
                  initialSection: SettingsSection.notifications,
                ),
              ),
            ),
          ),
        );
        await settleFrames(tester);

        expect(find.text('Alarm permissions'), findsOneWidget);
        expect(find.text('Exact alarms'), findsOneWidget);
        expect(find.text('Full-screen alarm access'), findsOneWidget);
        await _capturePng(tester, key, 'fix_settings_alarm_perms');

        await tester.ensureVisible(find.text('Exact alarm settings'));
        await settleFrames(tester);
        await tester.tap(find.text('Exact alarm settings'));
        await tester.ensureVisible(find.text('Full-screen alarm settings'));
        await settleFrames(tester);
        await tester.tap(find.text('Full-screen alarm settings'));
        await settleFrames(tester);
        expect(calls, containsAll(['exactSettings', 'fullScreenSettings']));
        profile.dispose();
      },
    );

    testWidgets(
      'ReminderControl warns honestly when full-screen alarm access is off',
      (tester) async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          const MethodChannel('kaamdown/reminders'),
          (call) async => jsonEncode({
            'enabled': true,
            'allowed': true,
            'exactAllowed': true,
            'fullScreenAllowed': false,
            'alarmChannelAllowed': true,
          }),
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            const MethodChannel('kaamdown/reminders'),
            null,
          ),
        );

        final profile = DeviceProfile('user-1');
        await profile.open();
        final at = DateTime.now().add(const Duration(hours: 1));
        final config = ReminderConfig(at: at, mode: ReminderAlertType.alarm);
        await tester.pumpWidget(
          MaterialApp(
            theme: HoneyPot.theme,
            home: ProfileScope(
              profile: profile,
              onSignOut: () {},
              child: Scaffold(
                body: SingleChildScrollView(
                  child: ReminderControl(
                    day: '2026-12-28',
                    time: const TimeOfDay(hour: 18, minute: 30),
                    selected: const TimeOfDay(hour: 18, minute: 30),
                    config: config,
                    onChange: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await settleFrames(tester);

        expect(find.text('Allow full-screen alarms'), findsOneWidget);
        profile.dispose();
      },
    );
  });

  group(
    'FEATURE-01 · AlarmRingingView with mascot_alarm_ringing_sprites artwork',
    () {
      testWidgets(
        'renders Stitch Variant 1 layout, handles Snooze/Dismiss, and fits 360dp @ 200% text',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          var snoozed = 0;
          var dismissed = 0;
          final key = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: MaterialApp(
                theme: HoneyPot.theme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(390, 844),
                    disableAnimations: true,
                  ),
                  child: AlarmRingingView(
                    timeLabel: '6:30 PM',
                    taskTitle: 'Collect printouts',
                    snoozeMinutes: 5,
                    onSnooze: () => snoozed++,
                    onDismiss: () => dismissed++,
                  ),
                ),
              ),
            ),
          );
          await settleFrames(tester);

          expect(find.text('6:30 PM'), findsOneWidget);
          expect(find.text('Collect printouts'), findsOneWidget);
          expect(find.text('Snooze 5 minutes'), findsOneWidget);
          expect(find.text('Dismiss'), findsOneWidget);
          await _capturePng(tester, key, 'fix_alarm_ringing');

          await tester.tap(find.text('Snooze 5 minutes'));
          await tester.tap(find.text('Dismiss'));
          expect(snoozed, 1);
          expect(dismissed, 1);

          // Compact 360x760 at 200% text + discreet mode.
          tester.view.physicalSize = const Size(360, 760);
          await tester.pumpWidget(
            MaterialApp(
              theme: HoneyPot.theme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 760),
                  textScaler: TextScaler.linear(2.0),
                  disableAnimations: true,
                ),
                child: const AlarmRingingView(
                  timeLabel: '6:30 PM',
                  taskTitle: 'Private family call',
                  discreet: true,
                  snoozeMinutes: 10,
                ),
              ),
            ),
          );
          await settleFrames(tester);
          expect(find.text('Alarm reminder from Kaamdown'), findsOneWidget);
          expect(find.text('Private family call'), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  test('DeviceProfile defaults discreet=false and migrates old v3.3.1 default once', () async {
    final saved = <String, dynamic>{};
    var openPayload = '{}';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('kaamdown/reminders'),
      (call) async {
        if (call.method == 'open') return openPayload;
        if (call.method == 'sync') {
          final args = call.arguments as Map;
          saved
            ..clear()
            ..addAll(
              jsonDecode(args['data'] as String) as Map<String, dynamic>,
            );
          return jsonEncode({
            'allowed': true,
            'exactAllowed': true,
            'fullScreenAllowed': true,
            'alarmChannelAllowed': true,
          });
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('kaamdown/reminders'),
        null,
      ),
    );

    // 1. Fresh profile defaults to discreet=false (alarm shows task subject!).
    final fresh = DeviceProfile('fresh-owner');
    addTearDown(fresh.dispose);
    await fresh.open();
    expect(fresh.discreet, isFalse);

    // 2. Old v3.3.1 saved JSON with discreet=true (no migration marker) resets once.
    openPayload = jsonEncode({
      'discreet': true,
      'entries': <String, dynamic>{},
    });
    final upgraded = DeviceProfile('old-owner');
    addTearDown(upgraded.dispose);
    await upgraded.open();
    expect(upgraded.discreet, isFalse);
    upgraded.updateTasks(const []);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(saved['discreet'], isFalse);
    expect(saved['discreetDefaultV332'], isTrue);

    // 3. Explicit user toggle saved AFTER v3.3.2 is preserved forever.
    openPayload = jsonEncode({
      'discreet': true,
      'discreetDefaultV332': true,
      'entries': <String, dynamic>{},
    });
    final explicit = DeviceProfile('privacy-owner');
    addTearDown(explicit.dispose);
    await explicit.open();
    expect(explicit.discreet, isTrue);
  });
}
