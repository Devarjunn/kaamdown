import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/navigation/planner_shell.dart';
import 'package:kaamdown/app/navigation/planner_tabs.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/auth/hosted_auth.dart';
import 'package:kaamdown/features/capture/capture_page.dart';
import 'package:kaamdown/features/capture/review_note.dart';
import 'package:kaamdown/features/capture/voice_input.dart';
import 'package:kaamdown/features/insights/insights_dashboard.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/settings/profile_page.dart';
import 'package:kaamdown/features/settings/settings_page.dart';
import 'package:kaamdown/features/tasks/personal_schedule.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/tasks/quick_create_sheet.dart';
import 'package:kaamdown/features/tasks/task_change.dart';
import 'package:kaamdown/features/tasks/task_filter.dart';
import 'package:kaamdown/features/tasks/task_list.dart';
import 'package:kaamdown/features/tasks/task_page.dart';
import 'package:kaamdown/features/tasks/task_search_page.dart';
import 'package:kaamdown/features/today/screens/today_screen.dart';
import 'package:kaamdown/features/workspaces/workspace_models.dart';
import 'package:kaamdown/features/workspaces/workspace_repository.dart';
import 'package:kaamdown/features/workspaces/workspace_scope.dart';
import 'package:kaamdown/features/workspaces/workspaces_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;

import 'test_channels.dart';
import 'test_settle.dart';

class _MemTasks implements PersonalTasks {
  _MemTasks([List<PersonalTask>? seed]) : items = [...?seed];
  final List<PersonalTask> items;
  int _seq = 0;

  @override
  Future<List<PersonalTask>> load() async => [...items];

  @override
  Future<PersonalTask> add(TaskDraft draft) async {
    final t = PersonalTask(
      'new-${++_seq}',
      'v1',
      draft,
      createdAt: DateTime(2026, 12, 28, 12),
      done: false,
    );
    items.add(t);
    return t;
  }

  @override
  Future<List<PersonalTask>> addReviewed(
    List<TaskDraft> drafts,
    CaptureSource origin,
  ) async => [for (final d in drafts) await add(d)];

  @override
  Future<Set<String>> undoReviewed(List<PersonalTask> batch) async => {
    for (final t in batch)
      if (items.remove(t)) t.id,
  };

  @override
  Future<PersonalTask> edit(PersonalTask task, TaskDraft draft) async {
    final updated = PersonalTask(
      task.id,
      'v2',
      draft,
      createdAt: task.createdAt,
      done: task.done,
      completedAt: task.completedAt,
    );
    items[items.indexWhere((x) => x.id == task.id)] = updated;
    return updated;
  }

  @override
  Future<PersonalTask> setDone(
    PersonalTask task,
    bool done, {
    DateTime? completedAt,
  }) async {
    final updated = PersonalTask(
      task.id,
      'v2',
      task.draft,
      createdAt: task.createdAt,
      done: done,
      completedAt: done ? (completedAt ?? DateTime.now().toUtc()) : null,
    );
    items[items.indexWhere((x) => x.id == task.id)] = updated;
    return updated;
  }

  @override
  Future<void> delete(PersonalTask task) async {
    items.removeWhere((x) => x.id == task.id);
  }
}

class _FixtureWorkspaces implements WorkspaceRepository {
  _FixtureWorkspaces(this.ownerId);
  @override
  final String ownerId;

  late final _now = DateTime(2026, 12, 28, 14, 0);
  late final _family = Workspace(
    id: 'ws-fam',
    name: 'Family',
    kind: WorkspaceKind.family,
    ownerId: 'mom',
    createdAt: _now,
  );
  late final _team = Workspace(
    id: 'ws-team',
    name: 'College project',
    kind: WorkspaceKind.team,
    ownerId: ownerId,
    createdAt: _now,
  );

  @override
  Future<List<Workspace>> listWorkspaces() async => [_family, _team];

  @override
  Future<List<WorkspaceMember>> listMembers(String workspaceId) async => [
    WorkspaceMember(
      workspaceId: workspaceId,
      userId: ownerId,
      role: 'owner',
      displayName: 'Demouser',
      handle: 'demouser',
    ),
    WorkspaceMember(
      workspaceId: workspaceId,
      userId: 'mom',
      role: 'member',
      displayName: 'Mom',
      handle: 'mom',
    ),
  ];

  @override
  Future<List<SharedTask>> listTasks(String workspaceId) async =>
      workspaceId == 'ws-fam'
      ? [
          SharedTask(
            id: 'st-1',
            workspaceId: 'ws-fam',
            senderId: 'mom',
            assigneeId: ownerId,
            title: 'Buy groceries',
            dueAt: DateTime(2026, 12, 29, 18, 0),
            state: SharedTaskState.pending,
            isDone: false,
            revision: 1,
            createdAt: _now,
            updatedAt: _now,
          ),
          SharedTask(
            id: 'st-2',
            workspaceId: 'ws-fam',
            senderId: ownerId,
            assigneeId: 'mom',
            title: 'Pick up medicines',
            dueDate: '2026-12-29',
            state: SharedTaskState.pending,
            isDone: false,
            revision: 1,
            createdAt: _now,
            updatedAt: _now,
          ),
          SharedTask(
            id: 'st-3',
            workspaceId: 'ws-fam',
            senderId: 'mom',
            assigneeId: ownerId,
            title: 'Water terrace plants',
            dueDate: '2026-12-28',
            state: SharedTaskState.accepted,
            isDone: false,
            revision: 2,
            createdAt: _now,
            updatedAt: _now,
          ),
        ]
      : [
          SharedTask(
            id: 'st-4',
            workspaceId: 'ws-team',
            senderId: ownerId,
            assigneeId: 'mom',
            title: 'Review slide deck',
            dueDate: '2026-12-30',
            state: SharedTaskState.negotiating,
            proposedDueDate: '2026-12-31',
            isDone: false,
            revision: 2,
            createdAt: _now,
            updatedAt: _now,
          ),
        ];

  @override
  Future<List<SharedChecklist>> listChecklists(String workspaceId) async => [
    SharedChecklist(
      id: 'cl-1',
      workspaceId: workspaceId,
      title: 'Market list',
      createdBy: 'mom',
    ),
  ];

  @override
  Future<List<SharedChecklistItem>> listChecklistItems(
    String checklistId,
  ) async => [
    SharedChecklistItem(
      id: 'cli-1',
      checklistId: checklistId,
      workspaceId: 'ws-fam',
      title: 'Milk (2L)',
      claimedBy: ownerId,
      isDone: false,
      revision: 1,
    ),
    const SharedChecklistItem(
      id: 'cli-2',
      checklistId: '',
      workspaceId: 'ws-fam',
      title: 'Fresh tomatoes',
      isDone: false,
      revision: 1,
    ),
  ];

  @override
  Future<List<WorkspaceInvitation>> listInvites(String workspaceId) async =>
      const [];
  @override
  Future<Workspace> createWorkspace({
    required String name,
    required WorkspaceKind kind,
    required String displayName,
    required String handle,
  }) => throw UnimplementedError();
  @override
  Future<void> removeMember(String workspaceId, String userId) async {}
  @override
  Future<void> deleteWorkspace(String workspaceId) async {}
  @override
  Future<CreatedInvite> createInvite(
    String workspaceId, {
    int ttlHours = 168,
  }) => throw UnimplementedError();
  @override
  Future<InvitePreview> previewInvite(String code) =>
      throw UnimplementedError();
  @override
  Future<String?> respondInvite({
    required String code,
    required bool accept,
    required String displayName,
    required String handle,
  }) => throw UnimplementedError();
  @override
  Future<void> revokeInvite(String inviteId) async {}
  @override
  Future<SharedTask> sendTask({
    required String workspaceId,
    required String? assigneeId,
    required String title,
    String? notes,
    String? dueDate,
    DateTime? dueAt,
  }) => throw UnimplementedError();
  @override
  Future<SharedTask> respondTask(
    SharedTask task,
    SharedTaskAction action, {
    String? dueDate,
    DateTime? dueAt,
  }) async => task;
  @override
  Future<SharedTask> setTaskDone(SharedTask task, bool done) async => task;
  @override
  Future<SharedChecklist> createChecklist(String workspaceId, String title) =>
      throw UnimplementedError();
  @override
  Future<SharedChecklistItem> addChecklistItem({
    required String workspaceId,
    required String checklistId,
    required String title,
  }) => throw UnimplementedError();
  @override
  Future<SharedChecklistItem> claimItem(String itemId) =>
      throw UnimplementedError();
  @override
  Future<SharedChecklistItem> releaseItem(String itemId) =>
      throw UnimplementedError();
  @override
  Future<SharedChecklistItem> setItemDone(String itemId, bool done) =>
      throw UnimplementedError();
  @override
  Future<Uint8List?> downloadLogo(String workspaceId, String path) async =>
      null;
  @override
  Future<Workspace> replaceLogo(
    String workspaceId,
    Uint8List bytes,
    String mimeType, {
    String? previousPath,
  }) => throw UnimplementedError();
  @override
  Future<Workspace> removeLogo(String workspaceId, {String? path}) =>
      throw UnimplementedError();
  @override
  Future<List<MemberAlias>> listAliases(String workspaceId) async => const [];
  @override
  Future<MemberAlias> addAlias(
    String workspaceId,
    String targetUserId,
    String alias,
  ) => throw UnimplementedError();
  @override
  Future<MemberAlias> updateAlias(String aliasId, String alias) =>
      throw UnimplementedError();
  @override
  Future<void> deleteAlias(String aliasId) async {}
  @override
  Future<SharedTask> claimUnassignedTask(SharedTask task) async => task;
  @override
  Future<SharedTask> reassignUnassignedTask(
    SharedTask task,
    String assigneeId,
  ) async => task;
  @override
  Future<DepartureConsequencePreview> previewDeparture(
    String workspaceId, {
    String? targetUserId,
  }) async => DepartureConsequencePreview(
    workspaceId: workspaceId,
    targetUserId: targetUserId ?? ownerId,
    isOwner: false,
    unassignedTasksCount: 0,
    releasedClaimsCount: 0,
    closedRequestsCount: 0,
    removedAliasesCount: 0,
    digest: '0',
  );
  @override
  Future<DepartureConsequencePreview> leaveOrRemoveMember(
    String workspaceId, {
    String? targetUserId,
    String? expectedDigest,
  }) => previewDeparture(workspaceId, targetUserId: targetUserId);
  @override
  Future<WorkspaceDeletionPreview> previewDeletion(String workspaceId) async =>
      WorkspaceDeletionPreview(
        workspaceId: workspaceId,
        memberCount: 1,
        sharedTasksCount: 0,
        checklistsCount: 0,
        activeInvitesCount: 0,
        hasLogo: false,
      );
  @override
  Future<List<OwnershipTransfer>> listTransfers(String workspaceId) async =>
      const [];
  @override
  Future<List<OwnershipTransfer>> listIncomingTransfers() async => const [];
  @override
  Future<OwnershipTransfer> requestTransfer(
    String workspaceId,
    String toUserId,
  ) => throw UnimplementedError();
  @override
  Future<OwnershipTransfer> cancelTransfer(String transferId) =>
      throw UnimplementedError();
  @override
  Future<OwnershipTransfer> respondTransfer(String transferId, bool accept) =>
      throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadTestFonts);
  setUp(installOptionalChannelMocks);
  tearDown(clearOptionalChannelMocks);

  final now = DateTime(2026, 12, 28, 14, 30); // Monday, 28 December
  final today = calendarDay(now);

  PersonalTask mkTask(
    String id,
    String title, {
    String? date,
    DateTime? instant,
    String? notes,
    bool done = false,
    DateTime? created,
  }) => PersonalTask(
    id,
    'v1',
    TaskDraft(title, notes: notes, date: date, instant: instant),
    createdAt: created ?? DateTime(2026, 12, 27, 10),
    done: done,
  );

  List<PersonalTask> richFixture() => [
    mkTask(
      'ov-1',
      'Submit assignment',
      date: '2026-12-27',
      notes: 'Upload PDF before portal closes.',
    ),
    mkTask('ov-2', 'Return library book', date: '2026-12-24'),
    mkTask(
      'early-1',
      'Pay electricity bill',
      instant: DateTime(2026, 12, 28, 10, 0),
    ),
    mkTask(
      'next-1',
      'Collect printouts',
      instant: DateTime(2026, 12, 28, 17, 30),
      notes: 'Ask for double-sided A4 copies.',
    ),
    mkTask(
      'later-1',
      'Review lecture notes',
      instant: DateTime(2026, 12, 28, 19, 0),
    ),
    mkTask('any-1', 'Buy groceries', date: today),
    mkTask('done-1', 'Call home', date: today, done: true),
    mkTask('tmrw-1', 'Dentist check-up', date: '2026-12-29'),
    mkTask('fut-1', 'Plan weekend trip', date: '2027-01-03'),
    mkTask('und-1', 'Organise desk', notes: 'Sort cables and notebooks.'),
  ];

  group('UI-03 unified scheduling', () {
    test('TodayPlan places every task in at most one bucket', () {
      final plan = TodayPlan.fromTasks(richFixture(), now);
      expect(plan.upNext?.id, 'next-1');
      expect(plan.isUpNextToday, isTrue);
      expect(plan.isUpNextFuture, isFalse);
      expect(plan.earlierToday.map((t) => t.id), ['early-1']);
      expect(plan.overdue.map((t) => t.id), ['ov-2', 'ov-1']);
      expect(plan.anytimeToday.map((t) => t.id), ['later-1', 'any-1']);
      expect(plan.completedToday.map((t) => t.id), ['done-1']);
      expect(plan.upcomingCount, 2);

      // No duplicates across buckets.
      final seen = <String>{
        if (plan.upNext != null) plan.upNext!.id,
        ...plan.earlierToday.map((t) => t.id),
        ...plan.anytimeToday.map((t) => t.id),
        ...plan.overdue.map((t) => t.id),
        ...plan.completedToday.map((t) => t.id),
      };
      expect(seen.length, 7);
    });

    test('future upNext is flagged explicitly and never counted as today', () {
      final tasks = [
        mkTask('fut', 'Morning train', instant: DateTime(2026, 12, 29, 7, 30)),
        mkTask('ov', 'Old bill', date: '2026-12-26'),
      ];
      final plan = TodayPlan.fromTasks(tasks, now);
      expect(plan.upNext?.id, 'fut');
      expect(plan.isUpNextFuture, isTrue);
      expect(plan.totalTodayCount, 0);
      expect(plan.isDayCompleted, isFalse);
      expect(plan.overdue.map((t) => t.id), ['ov']);
    });

    test('overdue-only day never claims all done', () {
      final tasks = [
        mkTask('ov', 'Missed call', date: '2026-12-27'),
        mkTask('done', 'Finished earlier', date: today, done: true),
      ];
      final plan = TodayPlan.fromTasks(tasks, now);
      expect(plan.upNext, isNull);
      expect(plan.isDayCompleted, isFalse);
    });

    test('TaskFilter.open vs active (Due or undated) semantics', () {
      final rows = richFixture();
      final open = TaskFilter.open.select(rows, today, today);
      final dueOrUndated = TaskFilter.active.select(rows, today, today);
      expect(open.any((t) => t.done), isFalse);
      expect(open.any((t) => t.id == 'fut-1'), isTrue);
      expect(open.any((t) => t.id == 'und-1'), isTrue);
      expect(dueOrUndated.any((t) => t.id == 'fut-1'), isFalse);
      expect(dueOrUndated.any((t) => t.id == 'und-1'), isTrue);
      expect(TaskFilter.active.label, 'Due or undated');
    });
  });

  group('UI-02 personal Search', () {
    testWidgets('matches titles, notes, done, undated and RTL text', (
      tester,
    ) async {
      final tasks = [
        ...richFixture(),
        mkTask('ur', 'امی کو فون کرنا ہے', notes: 'شام کو'),
      ];
      final schedule = PersonalSchedule(clock: () => now)..replace(tasks);
      addTearDown(schedule.dispose);
      PersonalTask? opened;

      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: TaskSearchPage(
            schedule: schedule,
            onOpenTask: (t) => opened = t,
          ),
        ),
      );
      await settleFrames(tester);
      expect(find.text('Search your personal tasks'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('search_input')),
        'double-sided',
      );
      await settleFrames(tester);
      expect(find.text('Collect printouts'), findsOneWidget);
      await tester.tap(find.text('Collect printouts'));
      await settleFrames(tester);
      expect(opened?.id, 'next-1');

      await tester.enterText(find.byKey(const ValueKey('search_input')), 'امی');
      await settleFrames(tester);
      expect(find.text('امی کو فون کرنا ہے'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('search_input')),
        'zzzz-no-match',
      );
      await settleFrames(tester);
      expect(find.text('No matching tasks'), findsOneWidget);
    });
  });

  group('UI-05 Quick create sheet', () {
    testWidgets('creates a task with date chip and hands off multiline notes', (
      tester,
    ) async {
      final store = _MemTasks();
      TaskChange? saved;
      var multilineRequested = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: HoneyPot.theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  saved = await showQuickCreateSheet(
                    context,
                    tasks: store,
                    initialDay: today,
                    onOpenMultiline: () => multilineRequested = true,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await settleFrames(tester);
      await tester.enterText(
        find.byKey(const ValueKey('quick_create_title')),
        'Buy batteries',
      );
      await tester.tap(find.text('Tomorrow'));
      await settleFrames(tester);
      await tester.tap(find.byKey(const ValueKey('quick_create_save')));
      await settleFrames(tester);
      expect(saved?.after?.title, 'Buy batteries');
      expect(saved?.after?.day, tomorrow(calendarDay(DateTime.now())));

      await tester.tap(find.text('Open'));
      await settleFrames(tester);
      await tester.tap(find.text('Write multiple tasks'));
      await settleFrames(tester);
      expect(multilineRequested, isTrue);
    });
  });

  group('UI-10 visual previews', () {
    Future<void> snap(
      WidgetTester tester,
      String name,
      Widget child, {
      Size size = const Size(390, 844),
      double scale = 1.0,
      bool dark = false,
      bool precache = true,
    }) async {
      const dir = String.fromEnvironment('PREVIEW_DIR');
      if (dir.isEmpty) return;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);

      if (precache) {
        await tester.pumpWidget(const SizedBox.shrink());
        final ctx = tester.element(find.byType(SizedBox).first);
        await tester.runAsync(() async {
          final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
          await Future.wait([
            for (final p in assets.listAssets().where(
              (x) => x.endsWith('.png'),
            ))
              precacheImage(AssetImage(p), ctx),
          ]);
        });
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? HoneyPot.darkTheme : HoneyPot.theme,
            builder: (context, inner) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: inner!,
            ),
            home: child,
          ),
        ),
      );
      await settleFrames(tester);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('shot')),
      );
      await tester.runAsync(() async {
        final outDir = Directory(dir);
        if (!outDir.existsSync()) outDir.createSync(recursive: true);
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    testWidgets('capture 20+ real redesigned screen previews', (tester) async {
      const dir = String.fromEnvironment('PREVIEW_DIR');
      if (dir.isEmpty) return;

      final rich = richFixture();
      final richPlan = TodayPlan.fromTasks(rich, now);
      final schedule = PersonalSchedule(clock: () => now)..replace(rich);
      final profile =
          DeviceProfile(
              'demo',
              email: 'demouser@example.invalid',
              name: 'Demouser',
            )
            ..ready = true
            ..allowed = true;
      final wsRepo = _FixtureWorkspaces('demo');
      final badge = ValueNotifier<int>(2);
      addTearDown(schedule.dispose);
      addTearDown(profile.dispose);
      addTearDown(badge.dispose);

      // 1. Today with tasks (light)
      await snap(
        tester,
        '01_today_populated_light',
        PersonalScope(
          schedule: schedule,
          openTasks: () {},
          child: Scaffold(
            backgroundColor: HoneyPot.teal,
            bottomNavigationBar: PlannerTabs(
              selected: PlannerTab.today,
              sharedBadgeCount: 2,
              onSelect: (_) {},
            ),
            body: SafeArea(
              bottom: false,
              child: ColoredBox(
                color: HoneyPot.vanilla,
                child: TodayScreen(
                  tasks: const [],
                  plan: richPlan,
                  name: 'Demouser',
                  fixedTime: now,
                  onViewAll: () {},
                ),
              ),
            ),
          ),
        ),
      );

      // 2. Empty Today
      await snap(
        tester,
        '02_today_empty',
        Scaffold(
          backgroundColor: HoneyPot.teal,
          bottomNavigationBar: PlannerTabs(
            selected: PlannerTab.today,
            onSelect: (_) {},
          ),
          body: SafeArea(
            bottom: false,
            child: ColoredBox(
              color: HoneyPot.vanilla,
              child: TodayScreen(
                tasks: const [],
                plan: TodayPlan.fromTasks(const [], now),
                name: 'Demouser',
                fixedTime: now,
                onViewAll: () {},
              ),
            ),
          ),
        ),
      );

      // 3. Completed Today
      await snap(
        tester,
        '03_today_completed',
        Scaffold(
          backgroundColor: HoneyPot.teal,
          bottomNavigationBar: PlannerTabs(
            selected: PlannerTab.today,
            onSelect: (_) {},
          ),
          body: SafeArea(
            bottom: false,
            child: ColoredBox(
              color: HoneyPot.vanilla,
              child: TodayScreen(
                tasks: const [],
                plan: TodayPlan.fromTasks([
                  mkTask('d1', 'Call home', date: today, done: true),
                ], now),
                name: 'Demouser',
                fixedTime: now,
                onViewAll: () {},
              ),
            ),
          ),
        ),
      );

      // 4. Overdue-only Today
      await snap(
        tester,
        '04_today_overdue_only',
        Scaffold(
          backgroundColor: HoneyPot.teal,
          bottomNavigationBar: PlannerTabs(
            selected: PlannerTab.today,
            onSelect: (_) {},
          ),
          body: SafeArea(
            bottom: false,
            child: ColoredBox(
              color: HoneyPot.vanilla,
              child: TodayScreen(
                tasks: const [],
                plan: TodayPlan.fromTasks([
                  mkTask('ov1', 'Submit report', date: '2026-12-26'),
                  mkTask('ov2', 'Pay rent', date: '2026-12-27'),
                ], now),
                name: 'Demouser',
                fixedTime: now,
                onViewAll: () {},
              ),
            ),
          ),
        ),
      );

      // 5. Today multilingual + dark mode
      await snap(
        tester,
        '05_today_multilingual_dark',
        dark: true,
        Scaffold(
          backgroundColor: HoneyPot.teal,
          bottomNavigationBar: PlannerTabs(
            selected: PlannerTab.today,
            sharedBadgeCount: 2,
            onSelect: (_) {},
          ),
          body: SafeArea(
            bottom: false,
            child: ColoredBox(
              color: HoneyPot.night,
              child: TodayScreen(
                tasks: const [],
                plan: TodayPlan.fromTasks([
                  mkTask(
                    'bn',
                    'কাল সাতটায় মাকে ফোন করতে হবে।',
                    instant: DateTime(2026, 12, 28, 19, 0),
                  ),
                  mkTask(
                    'hi',
                    'कल सुबह पुस्तकालय की किताबें वापस करनी हैं',
                    date: today,
                  ),
                  mkTask('ur', 'امی کو فون کرنا ہے', date: today),
                ], now),
                name: 'Demouser',
                fixedTime: now,
                onViewAll: () {},
              ),
            ),
          ),
        ),
      );

      // 6. Tasks with Open grouping
      await snap(
        tester,
        '06_tasks_open_grouped',
        Scaffold(
          backgroundColor: HoneyPot.teal,
          bottomNavigationBar: PlannerTabs(
            selected: PlannerTab.tasks,
            sharedBadgeCount: 2,
            onSelect: (_) {},
          ),
          body: SafeArea(
            bottom: false,
            child: ColoredBox(
              color: HoneyPot.vanilla,
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Container(
                      color: HoneyPot.teal,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Tasks',
                            style: HoneyPot.type(
                              26,
                              800,
                              color: HoneyPot.vanilla,
                            ),
                          ),
                          const Icon(Icons.search, color: HoneyPot.vanilla),
                        ],
                      ),
                    ),
                  ),
                  TaskList(
                    tasks: rich,
                    day: today,
                    initialFilter: TaskFilter.open,
                    onAdd: (_) {},
                    onEdit: (_, _) {},
                    onToggle: (_) {},
                    onView: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 7. Personal search
      await snap(
        tester,
        '07_personal_search',
        TaskSearchPage(schedule: schedule, onOpenTask: (_) {}),
      );

      // 8. Task details page
      await snap(
        tester,
        '08_task_details',
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: TaskDetails(
            rich[3],
            onEdit: () {},
            onReschedule: () {},
            onToggle: () {},
          ),
        ),
      );

      // 9. Quick create sheet
      await snap(
        tester,
        '09_quick_create_sheet',
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: Scaffold(
            body: Builder(
              builder: (context) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  showQuickCreateSheet(
                    context,
                    tasks: _MemTasks(),
                    initialDay: today,
                    onOpenMultiline: () {},
                    onOpenFullEditor: () {},
                  );
                });
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );

      // 10. Voice input (permission denied honest state)
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('kaamdown/device_speech'),
            (call) async {
              if (call.method == 'listen') {
                throw PlatformException(code: 'denied');
              }
              return null;
            },
          );
      await snap(
        tester,
        '10_voice_denied',
        VoiceInput(onWords: (_) {}, onType: () {}, onCancel: () {}),
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('kaamdown/device_speech'),
            null,
          );

      // 11. Batch review
      await snap(
        tester,
        '11_batch_review',
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: CapturePage(
            source: CaptureSource.text,
            tasks: _MemTasks(),
            restore: const ReviewNote(
              CaptureSource.text,
              'Call Mom tomorrow at 7\nBuy milk',
              [
                ReviewDraft('Call Mom', day: '2026-12-29', hourUnclear: 7),
                ReviewDraft('Buy milk', notes: 'Two litres'),
              ],
            ),
          ),
        ),
      );

      // 12. Shared landing page with badge & actionable request
      await snap(
        tester,
        '12_shared_landing',
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: WorkspaceScope(
            repository: wsRepo,
            sharedBadge: badge,
            child: Scaffold(
              backgroundColor: HoneyPot.teal,
              bottomNavigationBar: PlannerTabs(
                selected: PlannerTab.shared,
                sharedBadgeCount: 2,
                onSelect: (_) {},
              ),
              body: SafeArea(
                bottom: false,
                child: WorkspacesPage(
                  repository: wsRepo,
                  profile: profile,
                  embedded: true,
                  badgeNotifier: badge,
                ),
              ),
            ),
          ),
        ),
      );

      // 13. Insights page
      await snap(
        tester,
        '13_insights_light',
        InsightsPage(tasks: rich, today: today),
      );

      // 14. Profile page
      await snap(
        tester,
        '14_profile_light',
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          onRecover: () {},
          child: PersonalScope(
            schedule: schedule,
            openTasks: () {},
            child: const ProfilePage(timeZone: 'IST'),
          ),
        ),
      );

      // 15. Profile dark mode
      await snap(
        tester,
        '15_profile_dark',
        dark: true,
        ProfileScope(
          profile: profile..dark = true,
          onSignOut: () {},
          onRecover: () {},
          child: PersonalScope(
            schedule: schedule,
            openTasks: () {},
            child: const ProfilePage(timeZone: 'IST'),
          ),
        ),
      );

      // 16. Settings (Appearance open)
      await snap(
        tester,
        '16_settings_appearance',
        ProfileScope(
          profile: profile..dark = false,
          onSignOut: () {},
          child: const SettingsPage(initialSection: SettingsSection.appearance),
        ),
      );

      // 17. Auth welcome / sign-in
      final fakeAuth = GoTrueClient(
        url: 'http://127.0.0.1:54321/auth/v1',
        autoRefreshToken: false,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      addTearDown(fakeAuth.dispose);
      await snap(
        tester,
        '17_auth_signin',
        HostedAuth(auth: fakeAuth, codes: const Stream.empty()),
      );

      // 18. Today at 200% text (360 dp)
      await snap(
        tester,
        '18_today_200_360',
        size: const Size(360, 760),
        scale: 2.0,
        Scaffold(
          backgroundColor: HoneyPot.teal,
          bottomNavigationBar: PlannerTabs(
            selected: PlannerTab.today,
            sharedBadgeCount: 2,
            onSelect: (_) {},
          ),
          body: SafeArea(
            bottom: false,
            child: ColoredBox(
              color: HoneyPot.vanilla,
              child: TodayScreen(
                tasks: const [],
                plan: richPlan,
                name: 'Demouser',
                fixedTime: now,
                onViewAll: () {},
              ),
            ),
          ),
        ),
      );

      // 19. Shared landing dark mode
      await snap(
        tester,
        '19_shared_dark',
        dark: true,
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: WorkspaceScope(
            repository: wsRepo,
            sharedBadge: badge,
            child: Scaffold(
              backgroundColor: HoneyPot.teal,
              bottomNavigationBar: PlannerTabs(
                selected: PlannerTab.shared,
                sharedBadgeCount: 2,
                onSelect: (_) {},
              ),
              body: SafeArea(
                bottom: false,
                child: WorkspacesPage(
                  repository: wsRepo,
                  profile: profile,
                  embedded: true,
                  badgeNotifier: badge,
                ),
              ),
            ),
          ),
        ),
      );

      // 20. Wind-up menu open
      await snap(
        tester,
        '20_windup_menu',
        PersonalScope(
          schedule: schedule,
          openTasks: () {},
          openInsights: () {},
          openSearch: () {},
          child: ProfileScope(
            profile: profile,
            onSignOut: () {},
            child: PlannerShell(
              schedule: schedule,
              name: 'Demouser',
              fixedTime: now,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Menu'));
      await settleFrames(tester);
      final menuBoundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('shot')),
      );
      await tester.runAsync(() async {
        final image = await menuBoundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File('$dir/20_windup_menu.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      });
    });
  });
}
