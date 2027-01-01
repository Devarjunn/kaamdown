import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/features/ask/router/local_router.dart';
import 'package:kaamdown/features/ask/router/router_models.dart';

void main() {
  final raw = File('test/fixtures/kaamdown_router_vectors.json')
      .readAsStringSync();
  final doc = jsonDecode(raw) as Map<String, dynamic>;
  final defaults = doc['defaults'] as Map<String, dynamic>;
  final reminderMap = doc['reminderById'] as Map<String, dynamic>;
  final revMap = doc['rowRevisionById'] as Map<String, dynamic>;
  final baseTasks = [
    for (final row in (doc['personalTasks'] as List))
      () {
        final m = row as Map<String, dynamic>;
        final id = m['id'] as String;
        return RouterTask(
          id: id,
          title: m['title'] as String,
          notes: (m['notes'] as String?) ?? '',
          day: m['day'] as String?,
          time: m['time'] as String?,
          done: m['done'] == true,
          reminder: RouterReminder.parse(reminderMap[id] as String?),
          revision: (revMap[id] as num?)?.toInt() ?? 1,
        );
      }(),
  ];

  for (final item in (doc['cases'] as List)) {
    final c = item as Map<String, dynamic>;
    final id = c['id'] as String;
    final inputText = c['input'] as String;
    final overrides = (c['overrides'] as Map<String, dynamic>?) ?? const {};
    final expected = c['expected'] as Map<String, dynamic>;

    test('$id: $inputText', () {
      final cfg = {...defaults, ...overrides};
      final nowIso = cfg['now'] as String;
      final localDate = nowIso.substring(0, 10);
      final localTime = nowIso.substring(11, 16);
      final qh = cfg['quietHours'] as Map<String, dynamic>;

      RouterFocus? focus;
      final rawFocus = cfg['focus'] as Map<String, dynamic>?;
      if (rawFocus != null) {
        final vals = rawFocus['values'] as Map<String, dynamic>?;
        focus = RouterFocus(
          kind: RouterFocusKind.values.byName(rawFocus['kind'] as String),
          ageSeconds: (rawFocus['ageSeconds'] as num).toInt(),
          conversation: rawFocus['conversation'] as String,
          cardId: rawFocus['cardId'] as String,
          revision: (rawFocus['revision'] as num).toInt(),
          taskId: rawFocus['taskId'] as String?,
          rowRevision: (rawFocus['rowRevision'] as num?)?.toInt(),
          action: rawFocus['action'] as String?,
          draftValues: vals == null
              ? null
              : RouterDraftValues(
                  title: vals['title'] as String,
                  day: vals['day'] as String?,
                  time: vals['time'] as String?,
                  reminder: RouterReminder.parse(vals['reminder'] as String?),
                ),
        );
      }

      final decision = routeTurn(
        RouterInput(
          text: inputText,
          localDate: localDate,
          localTime: localTime,
          tasks: baseTasks,
          quietHours: RouterQuietHours(
            start: qh['start'] as String,
            end: qh['end'] as String,
          ),
          conversation: cfg['conversation'] as String,
          surface: cfg['surface'] as String,
          source: cfg['source'] as String,
          isFinal: cfg['isFinal'] == true,
          localeHint: cfg['localeHint'] as String,
          complete: cfg['complete'] == true,
          focus: focus,
          online: cfg['online'] == true,
          authenticated: cfg['authenticated'] == true,
          aiAvailable: cfg['aiAvailable'] != false,
          aiConsentGranted: cfg['aiConsentGranted'] != false,
          aiContextConsent: cfg['aiContextConsent'] == true,
          selectedIds: [
            for (final s in (cfg['selectedIds'] as List? ?? const []))
              s as String,
          ],
        ),
      );

      expect(decision.route.wire, expected['route']);
      expect(decision.reason, expected['reason']);
      expect(decision.providerCalls, expected['providerCalls']);
      expect(decision.taskWrites, expected['taskWrites']);
      expect(decision.schedulerWrites, expected['schedulerWrites']);

      if (expected.containsKey('resultIds')) {
        expect(decision.resultIds, expected['resultIds']);
      }
      if (expected.containsKey('count')) {
        expect(decision.count, expected['count']);
      }
      if (expected.containsKey('candidateIds')) {
        expect(decision.candidateIds, expected['candidateIds']);
      }
      if (expected.containsKey('disclosedIds')) {
        expect(decision.disclosedIds, expected['disclosedIds']);
      }
      if (expected.containsKey('canInferCompletionDay')) {
        expect(
          decision.canInferCompletionDay,
          expected['canInferCompletionDay'],
        );
      }
      if (expected.containsKey('canScheduleCondition')) {
        expect(decision.canScheduleCondition, expected['canScheduleCondition']);
      }
      if (expected.containsKey('requiresTarget')) {
        expect(decision.requiresTarget, expected['requiresTarget']);
      }
      if (expected.containsKey('confirmed')) {
        expect(decision.confirmed, expected['confirmed']);
      }
      if (expected.containsKey('rawRetained')) {
        expect(decision.rawRetained, expected['rawRetained']);
      }
      if (expected.containsKey('reusesCard')) {
        expect(decision.reusesCard, expected['reusesCard']);
      }
      if (expected.containsKey('previousTime')) {
        expect(decision.previousTime, expected['previousTime']);
      }
      if (expected.containsKey('dismissedCard')) {
        expect(decision.dismissedCard, expected['dismissedCard']);
      }
      if (expected.containsKey('aiRequest')) {
        final expReq = expected['aiRequest'] as Map<String, dynamic>;
        expect(decision.aiRequest, isNotNull);
        expect(decision.aiRequest!.operation.wire, expReq['operation']);
      }
      if (expected.containsKey('draft')) {
        final expDraft = expected['draft'] as Map<String, dynamic>;
        expect(decision.draft, isNotNull);
        expect(decision.draft!.title, expDraft['title']);
        expect(decision.draft!.day, expDraft['day']);
        expect(decision.draft!.time, expDraft['time']);
        expect(decision.draft!.reminder.wire, expDraft['reminder']);
      }
      if (expected.containsKey('suggestions')) {
        expect([
          for (final s in decision.suggestions) s.toJson(),
        ], expected['suggestions']);
      }
      if (expected.containsKey('dateOptions')) {
        expect(decision.dateOptions, expected['dateOptions']);
      }
      if (expected.containsKey('chipConflicts')) {
        expect(decision.chipConflicts, expected['chipConflicts']);
      }
      if (expected.containsKey('exactIds')) {
        expect(decision.exactIds, expected['exactIds']);
      }
      if (expected.containsKey('nearbyIds')) {
        expect(decision.nearbyIds, expected['nearbyIds']);
      }
      if (expected.containsKey('blockers')) {
        expect(decision.blockers, expected['blockers']);
      }
      if (expected.containsKey('proposal')) {
        final expP = expected['proposal'] as Map<String, dynamic>;
        expect(decision.proposal, isNotNull);
        expect(decision.proposal!.action, expP['action']);
        expect(decision.proposal!.taskId, expP['taskId']);
        expect(decision.proposal!.set, expP['set']);
      }
      if (expected.containsKey('preservedReminder')) {
        expect(
          decision.proposal!.preservedReminder?.wire,
          expected['preservedReminder'],
        );
      }
      if (expected.containsKey('targetScoreFraction')) {
        final frac = expected['targetScoreFraction'] as List;
        expect(decision.targetScoreNumerator, frac[0]);
        expect(decision.targetScoreDenominator, frac[1]);
      }
      if (expected.containsKey('destructiveCard')) {
        final dc = expected['destructiveCard'] as Map<String, dynamic>;
        expect(decision.proposal, isNotNull);
        expect(decision.proposal!.taskId, dc['taskId']);
        expect(decision.proposal!.requiresDeleteTap, dc['requiresDeleteTap']);
      }
      if (expected.containsKey('checks')) {
        final expChecks = expected['checks'] as List;
        expect(decision.checks.length, expChecks.length);
        for (var i = 0; i < expChecks.length; i++) {
          final ec = expChecks[i] as Map<String, dynamic>;
          expect(decision.checks[i].day, ec['day']);
          expect(decision.checks[i].time, ec['time']);
          expect(decision.checks[i].exactIds, ec['exactIds']);
        }
      }
    });
  }

  test('Colliding tasks scan reports no collisions, exact clashes, and nearby gaps', () {
    final none = routeTurn(
      RouterInput(
        text: 'Do I have any colliding tasks ?',
        localDate: '2026-12-29',
        localTime: '13:30',
        tasks: baseTasks,
      ),
    );
    expect(none.route, RouterRouteKind.localConflictCheck);
    expect(none.reason, 'COLLISIONS');
    expect(none.draft, isNull);
    expect(none.checks, isEmpty);
    expect(none.message, contains('No colliding tasks'));

    final exactTasks = [
      ...baseTasks,
      const RouterTask(id: 'X', title: 'Gym', day: '2026-12-29', time: '18:00'),
      const RouterTask(
        id: 'Y',
        title: 'Walk',
        day: '2026-12-29',
        time: '18:20',
      ),
    ];
    final hit = routeTurn(
      RouterInput(
        text: 'Do I have any colliding tasks?',
        localDate: '2026-12-29',
        localTime: '13:30',
        tasks: exactTasks,
      ),
    );
    expect(hit.route, RouterRouteKind.localConflictCheck);
    expect(hit.reason, 'COLLISIONS');
    expect(hit.draft, isNull);
    expect(
      hit.checks.any(
        (c) => c.exactIds.contains('C') && c.exactIds.contains('X'),
      ),
      isTrue,
    );
    expect(hit.checks.any((c) => c.nearbyIds.contains('Y')), isTrue);
    expect(hit.message, contains('Call Mom & Gym'));
    expect(hit.message, contains('Nearby'));
  });

  test('Typo queries stay local; ambiguous single-line queries escalate in 1 call (never fake drafts)', () {
    // Typo in collision keyword -> handled 100% locally in 0 AI calls!
    final typoCol = routeTurn(
      RouterInput(
        text: 'any coliding taks',
        localDate: '2026-12-29',
        localTime: '13:30',
        tasks: baseTasks,
      ),
    );
    expect(typoCol.route, RouterRouteKind.localConflictCheck);
    expect(typoCol.reason, 'COLLISIONS');
    expect(typoCol.draft, isNull);

    // Unrecognized query with context allowed -> escalates in ONE assistant call!
    final esc = routeTurn(
      RouterInput(
        text: 'Are there any bills next week?',
        localDate: '2026-12-29',
        localTime: '13:30',
        tasks: baseTasks,
        aiContextConsent: true,
        selectedIds: ['A'],
      ),
    );
    expect(esc.route, RouterRouteKind.escalateAi);
    expect(esc.reason, 'UNKNOWN_QUESTION');
    expect(esc.aiRequest?.operation, RouterAiOperation.assistant);
    expect(esc.draft, isNull);

    // Low-confidence non-task phrasing (no verb / no wrapper) -> escalates instead of fake draft!
    final lowConf = routeTurn(
      RouterInput(
        text: 'tell me wat I missed recently',
        localDate: '2026-12-29',
        localTime: '13:30',
        tasks: baseTasks,
        aiContextConsent: true,
        selectedIds: ['A'],
      ),
    );
    expect(lowConf.route, RouterRouteKind.escalateAi);
    expect(lowConf.draft, isNull);

    // Without context consent -> honest fallback instead of creating a fake draft!
    final noCtx = routeTurn(
      RouterInput(
        text: 'Are there any bills next week?',
        localDate: '2026-12-29',
        localTime: '13:30',
        tasks: baseTasks,
        aiContextConsent: false,
      ),
    );
    expect(noCtx.route, RouterRouteKind.fallbackUnavailable);
    expect(noCtx.reason, 'CONTEXT_REQUIRED');
    expect(noCtx.draft, isNull);
  });

  test('Natural completion phrases and gerund/stop-word matching resolve locally', () {
    final tasks = [
      const RouterTask(
        id: 'BF',
        title: 'Buy flowers for girlfriend',
        day: '2026-12-29',
        time: '18:00',
      ),
      const RouterTask(
        id: 'CR',
        title: 'Call Rahul',
        day: '2026-12-29',
        time: '20:00',
      ),
    ];

    final doneWithGerund = routeTurn(
      RouterInput(
        text: 'Im done buying flowers to my girlfriend',
        localDate: '2026-12-29',
        localTime: '18:30',
        tasks: tasks,
      ),
    );
    expect(doneWithGerund.route, RouterRouteKind.localProposal);
    expect(doneWithGerund.reason, 'COMPLETE');
    expect(doneWithGerund.proposal?.action, 'complete');
    expect(doneWithGerund.proposal?.taskId, 'BF');

    final markGerund = routeTurn(
      RouterInput(
        text: 'Mark buying flowers done',
        localDate: '2026-12-29',
        localTime: '18:30',
        tasks: tasks,
      ),
    );
    expect(markGerund.route, RouterRouteKind.localProposal);
    expect(markGerund.reason, 'COMPLETE');
    expect(markGerund.proposal?.action, 'complete');
    expect(markGerund.proposal?.taskId, 'BF');

    final finishedCall = routeTurn(
      RouterInput(
        text: 'Finished calling Rahul',
        localDate: '2026-12-29',
        localTime: '20:10',
        tasks: tasks,
      ),
    );
    expect(finishedCall.route, RouterRouteKind.localProposal);
    expect(finishedCall.reason, 'COMPLETE');
    expect(finishedCall.proposal?.action, 'complete');
    expect(finishedCall.proposal?.taskId, 'CR');

    // Guard: "I have a meeting tomorrow" must NOT trigger completion matching.
    final notCompletion = routeTurn(
      RouterInput(
        text: 'I have a meeting tomorrow at 7 PM',
        localDate: '2026-12-29',
        localTime: '13:30',
        tasks: tasks,
      ),
    );
    expect(notCompletion.route, isNot(RouterRouteKind.localProposal));
    expect(notCompletion.reason, isNot('TARGET_NOT_FOUND'));
  });

  test('Shift/reschedule commands tweak existing tasks (never create duplicate drafts)', () {
    final tasks = [
      const RouterTask(
        id: 'BC_10',
        title: 'Buy chocolate',
        day: '2026-12-30',
        time: '22:00',
        reminder: RouterReminder.alarm,
      ),
      const RouterTask(
        id: 'BF',
        title: 'Buy flowers',
        day: '2026-12-30',
        time: '18:00',
      ),
    ];

    final shifted = routeTurn(
      RouterInput(
        text: 'shift buying chocolate task from 10pm to 11pm',
        localDate: '2026-12-30',
        localTime: '19:00',
        tasks: tasks,
      ),
    );
    expect(shifted.route, RouterRouteKind.localProposal);
    expect(shifted.reason, 'RESCHEDULE');
    expect(shifted.proposal?.action, 'reschedule');
    expect(shifted.proposal?.taskId, 'BC_10');
    expect(shifted.proposal?.set['time'], '23:00');
    expect(shifted.proposal?.preservedReminder, RouterReminder.alarm);

    // Two tasks with same title -> "from 10pm" disambiguates cleanly.
    final dupTasks = [
      ...tasks,
      const RouterTask(
        id: 'BC_14',
        title: 'Buy chocolate',
        day: '2026-12-30',
        time: '14:00',
      ),
    ];
    final disambig = routeTurn(
      RouterInput(
        text: 'shift buying chocolate task from 10pm to 11pm',
        localDate: '2026-12-30',
        localTime: '19:00',
        tasks: dupTasks,
      ),
    );
    expect(disambig.route, RouterRouteKind.localProposal);
    expect(disambig.proposal?.taskId, 'BC_10');
    expect(disambig.proposal?.set['time'], '23:00');

    // Missing task -> target not found, NEVER creates a bogus new task.
    final missing = routeTurn(
      RouterInput(
        text: 'shift buying apples task from 10pm to 11pm',
        localDate: '2026-12-30',
        localTime: '19:00',
        tasks: tasks,
      ),
    );
    expect(missing.route, isNot(RouterRouteKind.localDraft));
    expect(missing.reason, 'NO_MATCH');

    // Shifting a task on today to a bare hour whose AM half already passed picks PM.
    final bareShift = routeTurn(
      RouterInput(
        text: 'shift buy flowers to 8',
        localDate: '2026-12-30',
        localTime: '13:30',
        tasks: tasks,
      ),
    );
    expect(bareShift.route, RouterRouteKind.localProposal);
    expect(bareShift.proposal?.taskId, 'BF');
    expect(bareShift.proposal?.set['time'], '20:00');
  });

  test('Current-time awareness picks upcoming PM for "today at 8" after 8 AM has passed', () {
    // At 1:30 PM -> 8:00 AM is already past, so "today at 8" selects 20:00 for review.
    final afternoon = routeTurn(
      const RouterInput(
        text: 'I need to buy flowers today at 8',
        localDate: '2026-12-30',
        localTime: '13:30',
        tasks: [],
      ),
    );
    expect(afternoon.route, RouterRouteKind.localDraft);
    expect(afternoon.draft?.day, '2026-12-30');
    expect(afternoon.draft?.time, '20:00');
    expect(afternoon.blockers, isNot(contains('PAST_TIME')));
    expect(afternoon.message, contains('8:00 PM'));

    // At 6:00 AM -> both 8 AM and 8 PM are still upcoming, so keep asking AM vs PM.
    final earlyMorning = routeTurn(
      const RouterInput(
        text: 'I need to buy flowers today at 8',
        localDate: '2026-12-30',
        localTime: '06:00',
        tasks: [],
      ),
    );
    expect(earlyMorning.reason, 'AMBIGUOUS_TIME');
    expect(earlyMorning.draft?.time, isNull);
    expect(earlyMorning.suggestions.map((s) => s.time), ['08:00', '20:00']);

    // Explicit "8am" at 1:30 PM is never overridden — flags PAST_TIME honestly.
    final explicitAm = routeTurn(
      const RouterInput(
        text: 'I need to buy flowers today at 8am',
        localDate: '2026-12-30',
        localTime: '13:30',
        tasks: [],
      ),
    );
    expect(explicitAm.draft?.time, '08:00');
    expect(explicitAm.blockers, contains('PAST_TIME'));

    // "tomorrow at 8" at 1:30 PM keeps asking AM vs PM.
    final tmrw = routeTurn(
      const RouterInput(
        text: 'I need to buy flowers tomorrow at 8',
        localDate: '2026-12-30',
        localTime: '13:30',
        tasks: [],
      ),
    );
    expect(tmrw.reason, 'AMBIGUOUS_TIME');
    expect(tmrw.draft?.time, isNull);
    expect(tmrw.suggestions.map((s) => s.time), ['08:00', '20:00']);
  });
}
