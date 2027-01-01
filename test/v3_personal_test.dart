import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/app/feature_flags.dart';
import 'package:kaamdown/app/navigation/planner_tabs.dart';
import 'package:kaamdown/features/ask/ask_client.dart';
import 'package:kaamdown/features/ask/ask_page.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/speech/spoken_languages.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:material_ui/material_ui.dart';

import 'test_settle.dart';

class _FakeTasks implements PersonalTasks {
  final added = <PersonalTask>[];

  @override
  Future<List<PersonalTask>> load() async => List.of(added);

  @override
  Future<PersonalTask> add(TaskDraft draft) async {
    final task = PersonalTask(
      'p-${added.length + 1}',
      '1',
      draft,
      createdAt: DateTime.utc(2026, 12, 29),
      done: false,
    );
    added.add(task);
    return task;
  }

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource source,
  ) async {
    final out = <PersonalTask>[];
    for (final d in drafts) {
      out.add(await add(d));
    }
    return out;
  }

  @override
  Future<void> delete(PersonalTask task) async {
    added.removeWhere((t) => t.id == task.id);
  }

  @override
  Future<Set<String>> undoReviewed(List<PersonalTask> saved) async {
    final ids = {for (final t in saved) t.id};
    added.removeWhere((t) => ids.contains(t.id));
    return ids;
  }

  @override
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft) =>
      throw UnimplementedError();

  @override
  Future<PersonalTask> setDone(
    PersonalTask task,
    bool done, {
    DateTime? completedAt,
  }) async {
    final idx = added.indexWhere((t) => t.id == task.id);
    final updated = PersonalTask(
      task.id,
      task.updatedAt,
      task.draft,
      createdAt: task.createdAt,
      done: done,
      completedAt: done ? (completedAt ?? DateTime.now().toUtc()) : null,
    );
    if (idx >= 0) {
      added[idx] = updated;
    } else {
      added.add(updated);
    }
    return updated;
  }
}

void main() {
  test('V3 personal navigation disables Shared and uses Today|Ask|Tasks', () {
    expect(enableShared, isFalse);
    expect(PlannerTab.visibleTabs, const [
      PlannerTab.today,
      PlannerTab.ask,
      PlannerTab.tasks,
    ]);
  });

  test(
    'DeviceProfile V3 defaults keep TTS, context, summaries & check-in off',
    () {
      final profile = DeviceProfile('test-owner');
      addTearDown(profile.dispose);
      expect(profile.spokenLocale, 'en-IN');
      expect(profile.speakReplies, isFalse);
      expect(profile.aiContextConsent, isFalse);
      expect(profile.aiSummaryConsent, isFalse);
      expect(profile.aiFallbackConsent, isFalse);
      expect(profile.eveningCheckIn, isFalse);
    },
  );

  test(
    'SpeechPackController parses Android 13/14 statuses & real progress',
    () async {
      const channel = MethodChannel('kaamdown/device_speech_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'checkSupport') {
              return <String, dynamic>{
                'supported': true,
                'onDeviceAvailable': true,
                'apiLevel': 34,
                'installed': ['en-IN', 'hi-IN'],
                'available': ['bn-IN', 'ta-IN'],
                'pending': ['ur-IN'],
                'onlineOnly': ['pa-IN'],
              };
            }
            if (call.method == 'downloadModel') {
              return <String, dynamic>{
                'status': 'scheduled',
                'locale': 'bn-IN',
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final controller = SpeechPackController(channel: channel);
      addTearDown(controller.dispose);
      await controller.refresh(locale: 'en-IN');

      expect(controller.entryFor('en-IN').status, LanguagePackStatus.installed);
      expect(controller.entryFor('hi-IN').status, LanguagePackStatus.installed);
      expect(controller.entryFor('bn-IN').status, LanguagePackStatus.available);
      expect(controller.entryFor('ur-IN').status, LanguagePackStatus.scheduled);
      expect(
        controller.entryFor('pa-IN').status,
        LanguagePackStatus.onlineOnly,
      );

      controller.handleEvent(
        const MethodCall('downloadProgress', {
          'locale': 'bn-IN',
          'percent': 42,
        }),
      );
      expect(
        controller.entryFor('bn-IN').status,
        LanguagePackStatus.downloading,
      );
      expect(controller.entryFor('bn-IN').progress, 42);

      controller.handleEvent(
        const MethodCall('downloadSuccess', {'locale': 'bn-IN'}),
      );
      expect(controller.entryFor('bn-IN').status, LanguagePackStatus.installed);
      expect(controller.entryFor('bn-IN').progress, isNull);
    },
  );

  testWidgets(
    'AskPage runs mocked Groq extraction, clarification & confirms batch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fakeTasks = _FakeTasks();
      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/v1/availability') ||
            req.url.path.endsWith('/v1/usage')) {
          return http.Response(
            jsonEncode({
              'available': true,
              'time_zone': 'Asia/Kolkata',
              'groq_ready': true,
              'cloudflare_fallback_ready': false,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'reply': {
              'message': 'Found 2 drafts. Which 8 did you mean?',
              'tasks': [
                {
                  'draft_id': 'd1',
                  'title': 'Call Rahul',
                  'notes': null,
                  'date_expression': 'tomorrow',
                  'time': null,
                  'reminder_type': 'notification',
                  'clarifications': [
                    {
                      'field': 'time',
                      'question': 'Did you mean 8 AM or 8 PM?',
                      'input_type': 'single_choice',
                      'options': ['08:00', '20:00'],
                    },
                  ],
                },
                {
                  'draft_id': 'd2',
                  'title': 'Buy milk',
                  'notes': null,
                  'date_expression': 'tomorrow',
                  'time': null,
                  'reminder_type': null,
                  'clarifications': [],
                },
              ],
              'proposals': [],
              'memory_suggestions': [],
            },
            'availability': {'available': true, 'time_zone': 'Asia/Kolkata'},
            'provider': 'groq',
            'fallback_used': false,
          }),
          200,
        );
      });

      final client = AskClient(
        accessToken: () => 'test-token',
        publishableKey: 'sb_publishable_test',
        client: mockHttp,
      );
      addTearDown(client.close);

      final profile = DeviceProfile('u-1');
      addTearDown(profile.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: Scaffold(
              body: AskPage(client: client, tasks: fakeTasks),
            ),
          ),
        ),
      );
      await settleFrames(tester);

      expect(find.text('Ask Kaamchor'), findsOneWidget);
      expect(find.text('Speaking English (IN)'), findsOneWidget);
      expect(find.text('Allow'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField),
        'Call Rahul tomorrow at 7, actually make it 8, and buy milk tomorrow',
      );
      await tester.tap(find.byKey(const ValueKey('ask_send_button')));
      await settleFrames(tester);

      // Auto-routes straight to assistant without any credit button!
      expect(find.text('Use AI · 1 credit'), findsNothing);
      expect(find.text('Call Rahul'), findsOneWidget);
      expect(find.text('Did you mean 8 AM or 8 PM?'), findsOneWidget);

      // Resolve ambiguity locally (zero extra AI calls!)
      await tester.scrollUntilVisible(
        find.text('8:00 PM'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('8:00 PM'));
      await settleFrames(tester);
      await tester.tap(find.text('8:00 PM'));
      await settleFrames(tester);
      expect(find.text('Did you mean 8 AM or 8 PM?'), findsNothing);
      expect(find.text('Remind:'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Buy milk'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Buy milk'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Confirm 2 tasks'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Confirm 2 tasks'));
      await tester.tap(find.text('Confirm 2 tasks'));
      await settleFrames(tester);

      expect(fakeTasks.added, hasLength(2));
      expect(fakeTasks.added[0].title, 'Call Rahul');
      expect(fakeTasks.added[0].time?.hour, 20);
      expect(fakeTasks.added[1].title, 'Buy milk');
      expect(fakeTasks.added[1].time, isNull);
    },
  );

  testWidgets(
    'AskPage shows Pick time & No time when time clarification has no options',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fakeTasks = _FakeTasks();
      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/v1/availability') ||
            req.url.path.endsWith('/v1/usage')) {
          return http.Response(
            jsonEncode({
              'available': true,
              'time_zone': 'Asia/Kolkata',
              'groq_ready': true,
              'cloudflare_fallback_ready': false,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'reply': {
              'message': 'Added 2 drafts.',
              'tasks': [
                {
                  'draft_id': 'd1',
                  'title': 'Have dinner',
                  'notes': null,
                  'date_expression': 'today',
                  'time': '22:00',
                  'reminder_type': null,
                  'clarifications': [
                    {
                      'field': 'time',
                      'question': 'What time would you like for dinner?',
                      'input_type': 'time_picker',
                      'options': [],
                    },
                  ],
                },
                {
                  'draft_id': 'd2',
                  'title': 'Buy flowers',
                  'notes': null,
                  'date_expression': 'today',
                  'time': null,
                  'reminder_type': null,
                  'clarifications': [
                    {
                      'field': 'time',
                      'question': 'What time would you like to buy flowers?',
                      'input_type': 'time_picker',
                      'options': [],
                    },
                  ],
                },
              ],
              'proposals': [],
              'memory_suggestions': [],
            },
            'availability': {'available': true, 'time_zone': 'Asia/Kolkata'},
            'provider': 'groq',
            'fallback_used': false,
          }),
          200,
        );
      });

      final client = AskClient(
        accessToken: () => 'test-token',
        publishableKey: 'sb_publishable_test',
        client: mockHttp,
      );
      addTearDown(client.close);
      final profile = DeviceProfile('u-1');
      addTearDown(profile.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: Scaffold(
              body: AskPage(client: client, tasks: fakeTasks),
            ),
          ),
        ),
      );
      await settleFrames(tester);

      await tester.enterText(
        find.byType(TextField),
        'have dinner and buy flowers today',
      );
      await tester.tap(find.byKey(const ValueKey('ask_send_button')));
      await settleFrames(tester);

      // Auto-routes straight to assistant without any credit button!
      expect(find.text('Use AI · 1 credit'), findsNothing);
      // First card: empty-options time clarification shows Pick time + No time!
      await tester.scrollUntilVisible(
        find.text('Pick time').first,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Pick time').first);
      await settleFrames(tester);
      expect(find.text('Pick time'), findsAtLeastNWidgets(1));
      expect(find.text('No time'), findsAtLeastNWidgets(1));

      // Tap Pick time -> confirm default 10:00 PM in native picker.
      // Widen briefly so un-themed Ahem test font does not push dialog OK off 390px.
      await tester.tap(find.text('Pick time').first);
      await settleFrames(tester);
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(600, 900));
      await settleFrames(tester);
      await tester.tap(find.text('OK'));
      await settleFrames(tester);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await settleFrames(tester);
      expect(find.text('What time would you like for dinner?'), findsNothing);

      // Second card: also shows Pick time + No time -> tap No time.
      await tester.scrollUntilVisible(
        find.text('No time').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('No time').first);
      await settleFrames(tester);
      expect(find.text('Pick time'), findsOneWidget);
      await tester.tap(find.text('No time').first);
      await settleFrames(tester);
      expect(
        find.text('What time would you like to buy flowers?'),
        findsNothing,
      );

      await tester.scrollUntilVisible(
        find.text('Confirm 2 tasks'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Confirm 2 tasks'));
      await settleFrames(tester);
      await tester.tap(find.text('Confirm 2 tasks'));
      await settleFrames(tester);

      expect(fakeTasks.added, hasLength(2));
      expect(fakeTasks.added[0].time?.hour, 22);
      expect(fakeTasks.added[1].time, isNull);
    },
  );

  testWidgets(
    'AskPage handles simple evening task locally with zero AI calls',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var aiCalls = 0;
      final fakeTasks = _FakeTasks();
      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/v1/availability') ||
            req.url.path.endsWith('/v1/usage')) {
          return http.Response(
            jsonEncode({
              'available': true,
              'time_zone': 'Asia/Kolkata',
              'groq_ready': true,
              'cloudflare_fallback_ready': false,
            }),
            200,
          );
        }
        aiCalls++;
        return http.Response('{}', 500);
      });
      final client = AskClient(
        accessToken: () => 'test-token',
        publishableKey: 'sb_publishable_test',
        client: mockHttp,
      );
      addTearDown(client.close);
      final profile = DeviceProfile('u-1');
      addTearDown(profile.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: Scaffold(
              body: AskPage(client: client, tasks: fakeTasks),
            ),
          ),
        ),
      );
      await settleFrames(tester);

      await tester.enterText(
        find.byType(TextField),
        'I need to get printouts in the evening',
      );
      await tester.tap(find.byKey(const ValueKey('ask_send_button')));
      await settleFrames(tester);

      expect(aiCalls, 0);
      expect(find.text('Kaamchor'), findsOneWidget);
      expect(find.text("Didn't match your expected action?"), findsOneWidget);
      expect(find.text('Ask Pico instead'), findsOneWidget);
      expect(find.text('Get printouts'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Confirm 1 task'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Confirm 1 task'));
      await settleFrames(tester);
      expect(find.text('Confirm 1 task'), findsOneWidget);
      await tester.tap(find.text('Confirm 1 task'));
      await settleFrames(tester);

      expect(fakeTasks.added, hasLength(1));
      expect(fakeTasks.added.first.title, 'Get printouts');
      expect(aiCalls, 0);
    },
  );

  testWidgets(
    'AskPage surfaces Groq complete proposal as Confirm change card and marks task done',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final existingTask = PersonalTask(
        'bf-1',
        '1',
        const TaskDraft('Buy flowers for girlfriend', date: '2026-12-29'),
        createdAt: DateTime.utc(2026, 12, 29),
        done: false,
      );
      final fakeTasks = _FakeTasks()..added.add(existingTask);
      PersonalTask? updatedTask;

      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/v1/availability') ||
            req.url.path.endsWith('/v1/usage')) {
          return http.Response(
            jsonEncode({
              'available': true,
              'time_zone': 'Asia/Kolkata',
              'groq_ready': true,
              'cloudflare_fallback_ready': false,
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/v1/consent')) {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response(
          jsonEncode({
            'reply': {
              'message': 'Got it!',
              'tasks': [],
              'proposals': [
                {
                  'task_ref': 't1',
                  'change': {'action': 'complete'},
                },
              ],
              'memory_suggestions': [],
            },
            'availability': {'available': true, 'time_zone': 'Asia/Kolkata'},
            'provider': 'groq',
            'fallback_used': false,
          }),
          200,
        );
      });

      final client = AskClient(
        accessToken: () => 'test-token',
        publishableKey: 'sb_publishable_test',
        client: mockHttp,
      );
      addTearDown(client.close);
      final profile = DeviceProfile('u-1')..aiContextConsent = true;
      addTearDown(profile.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: Scaffold(
              body: AskPage(
                client: client,
                tasks: fakeTasks,
                currentTasks: [existingTask],
                onTaskUpdated: (t) => updatedTask = t,
              ),
            ),
          ),
        ),
      );
      await settleFrames(tester);

      // Phrase that escalates to Groq (not matched by local completion regex)
      await tester.enterText(
        find.byType(TextField),
        'Could you check off the surprise roses task for me?',
      );
      await tester.tap(find.byKey(const ValueKey('ask_send_button')));
      await settleFrames(tester);

      expect(find.text('Got it!'), findsOneWidget);
      expect(find.text('Confirm change'), findsOneWidget);
      expect(
        find.text('Mark "Buy flowers for girlfriend" done?'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Confirm'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Confirm'));
      await tester.tap(find.text('Confirm'));
      await settleFrames(tester);

      expect(fakeTasks.added.first.done, isTrue);
      expect(updatedTask?.id, 'bf-1');
      expect(updatedTask?.done, isTrue);
      expect(find.text('Confirm change'), findsNothing);
    },
  );

  testWidgets(
    'Ask Pico instead forwards Kaamchor reply text straight to Pico AI',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? sentText;
      var aiCalls = 0;
      final fakeTasks = _FakeTasks();
      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/v1/availability') ||
            req.url.path.endsWith('/v1/usage')) {
          return http.Response(
            jsonEncode({
              'available': true,
              'time_zone': 'Asia/Kolkata',
              'groq_ready': true,
              'cloudflare_fallback_ready': false,
            }),
            200,
          );
        }
        aiCalls++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        sentText = body['text'] as String?;
        return http.Response(
          jsonEncode({
            'reply': {
              'message': 'Pico handled it!',
              'tasks': [],
              'proposals': [],
              'memory_suggestions': [],
            },
            'availability': {'available': true, 'time_zone': 'Asia/Kolkata'},
            'provider': 'groq',
            'fallback_used': false,
          }),
          200,
        );
      });
      final client = AskClient(
        accessToken: () => 'test-token',
        publishableKey: 'sb_publishable_test',
        client: mockHttp,
      );
      addTearDown(client.close);
      final profile = DeviceProfile('u-1');
      addTearDown(profile.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: Scaffold(
              body: AskPage(client: client, tasks: fakeTasks),
            ),
          ),
        ),
      );
      await settleFrames(tester);

      await tester.enterText(
        find.byType(TextField),
        'I need to get printouts in the evening',
      );
      await tester.tap(find.byKey(const ValueKey('ask_send_button')));
      await settleFrames(tester);

      expect(aiCalls, 0);
      expect(find.text('Kaamchor'), findsOneWidget);
      expect(find.text('Ask Pico instead'), findsOneWidget);

      await tester.tap(find.text('Ask Pico instead'));
      await settleFrames(tester);

      expect(aiCalls, 1);
      expect(sentText, 'I need to get printouts in the evening');
      expect(find.text('Pico'), findsOneWidget);
      expect(find.text('Pico handled it!'), findsOneWidget);
      // Stale Kaamchor draft card is cleared when forwarding to Pico.
      expect(find.text('Confirm 1 task'), findsNothing);
      // User bubble is not duplicated.
      expect(
        find.text('I need to get printouts in the evening'),
        findsOneWidget,
      );
      // Pico's own bubble does NOT show another "Ask Pico instead" link.
      expect(find.text('Ask Pico instead'), findsOneWidget);
    },
  );

  test(
    'AskClient surfaces rate-limit 429 cleanly without leaking raw body',
    () async {
      final mockHttp = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': 'AI capacity is busy right now.',
            'code': 'rate_limited',
          }),
          429,
        ),
      );
      final client = AskClient(
        accessToken: () => 'tok',
        publishableKey: 'sb_publishable_test',
        client: mockHttp,
      );
      addTearDown(client.close);

      expect(
        () => client.ask(
          text: 'Buy milk',
          idempotencyKey: 'k-1',
          localDate: '2026-12-29',
          localTime: '12:00',
          timeZone: 'Asia/Kolkata',
          outputLanguage: 'English',
          spokenLocale: 'en-IN',
          intent: 'extract',
        ),
        throwsA(
          isA<AiApiException>()
              .having((e) => e.status, 'status', 429)
              .having((e) => e.code, 'code', 'rate_limited'),
        ),
      );
    },
  );
}
