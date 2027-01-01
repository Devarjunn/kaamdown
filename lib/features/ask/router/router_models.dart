// Pure-Dart immutable models and versioned policy for the Kaamdown Hybrid Local Router.
// No personal credits, balances, pricing quotes, Flutter, IO, network, or database imports.

enum RouterRouteKind {
  localRead('LOCAL_READ'),
  localDraft('LOCAL_DRAFT'),
  localProposal('LOCAL_PROPOSAL'),
  localConflictCheck('LOCAL_CONFLICT_CHECK'),
  escalateAi('ESCALATE_AI'),
  fallbackUnavailable('FALLBACK_UNAVAILABLE');

  const RouterRouteKind(this.wire);
  final String wire;
}

enum RouterReminder {
  none('none'),
  notification('notification'),
  alarm('alarm');

  const RouterReminder(this.wire);
  final String wire;

  static RouterReminder parse(String? raw) => switch (raw) {
    'notification' => notification,
    'alarm' => alarm,
    _ => none,
  };
}

enum RouterFocusKind { draft, proposal, singleRow, picker, query }

enum RouterOverride { auto, forceAi, localOnly }

enum RouterAiOperation {
  extract('extract'),
  assistant('assistant'),
  summary('summary'),
  edit('edit'),
  plan('plan'),
  bulk('bulk');

  const RouterAiOperation(this.wire);
  final String wire;
}

/// Versioned v1 product policies — keep every tunable threshold in one place.
class RouterPolicy {
  const RouterPolicy({
    this.maxInputUnits = 2048,
    this.maxTokens = 128,
    this.maxNonFillerTokens = 40,
    this.focusTtlSeconds = 120,
    this.nearbyGapMinutes = 30,
    this.fuzzyDirectThreshold = 0.88,
    this.fuzzyLeadMargin = 0.10,
    this.fuzzyCandidateThreshold = 0.70,
    this.maxFuzzyLength = 64,
    this.minFuzzyLength = 5,
    this.maxFuzzyEdits = 2,
    this.maxFuzzyCandidates = 32,
    this.maxInlineRows = 5,
  });

  static const v1 = RouterPolicy();

  final int maxInputUnits;
  final int maxTokens;
  final int maxNonFillerTokens;
  final int focusTtlSeconds;
  final int nearbyGapMinutes;
  final double fuzzyDirectThreshold;
  final double fuzzyLeadMargin;
  final double fuzzyCandidateThreshold;
  final int maxFuzzyLength;
  final int minFuzzyLength;
  final int maxFuzzyEdits;
  final int maxFuzzyCandidates;
  final int maxInlineRows;
}

class RouterTask {
  const RouterTask({
    required this.id,
    required this.title,
    this.notes = '',
    this.day,
    this.time,
    this.done = false,
    this.reminder = RouterReminder.none,
    this.revision = 1,
    this.completedDay,
  });

  final String id;
  final String title;
  final String notes;
  final String? day;
  final String? time;
  final bool done;
  final String? completedDay;
  final RouterReminder reminder;
  final int revision;
}

class RouterDraftValues {
  const RouterDraftValues({
    required this.title,
    this.notes = '',
    this.day,
    this.time,
    this.reminder = RouterReminder.none,
  });

  final String title;
  final String notes;
  final String? day;
  final String? time;
  final RouterReminder reminder;

  RouterDraftValues copyWith({
    String? title,
    String? notes,
    String? day,
    bool clearDay = false,
    String? time,
    bool clearTime = false,
    RouterReminder? reminder,
  }) => RouterDraftValues(
    title: title ?? this.title,
    notes: notes ?? this.notes,
    day: clearDay ? null : (day ?? this.day),
    time: clearTime ? null : (time ?? this.time),
    reminder: reminder ?? this.reminder,
  );
}

class RouterFocus {
  const RouterFocus({
    required this.kind,
    required this.ageSeconds,
    required this.conversation,
    required this.cardId,
    required this.revision,
    this.taskId,
    this.rowRevision,
    this.action,
    this.draftValues,
    this.pickerIds = const [],
  });

  final RouterFocusKind kind;
  final int ageSeconds;
  final String conversation;
  final String cardId;
  final int revision;
  final String? taskId;
  final int? rowRevision;
  final String? action;
  final RouterDraftValues? draftValues;
  final List<String> pickerIds;
}

class RouterQuietHours {
  const RouterQuietHours({required this.start, required this.end});
  final String start;
  final String end;
}

class RouterInput {
  const RouterInput({
    required this.text,
    required this.localDate,
    required this.localTime,
    required this.tasks,
    this.zone = 'Asia/Kolkata',
    this.quietHours = const RouterQuietHours(start: '22:00', end: '07:00'),
    this.account = 'u1',
    this.conversation = 'ask1',
    this.surface = 'ask',
    this.source = 'text',
    this.isFinal = true,
    this.localeHint = 'en-IN',
    this.outputLanguage = 'English',
    this.complete = true,
    this.focus,
    this.online = true,
    this.authenticated = true,
    this.aiAvailable = true,
    this.aiConsentGranted = true,
    this.aiContextConsent = false,
    this.selectedIds = const [],
    this.override = RouterOverride.auto,
    this.notificationsAllowed = true,
    this.exactAlarmsAllowed = true,
    this.policy = RouterPolicy.v1,
  });

  final String text;
  final String localDate;
  final String localTime;
  final List<RouterTask> tasks;
  final String zone;
  final RouterQuietHours quietHours;
  final String account;
  final String conversation;
  final String surface;
  final String source;
  final bool isFinal;
  final String localeHint;
  final String outputLanguage;
  final bool complete;
  final RouterFocus? focus;
  final bool online;
  final bool authenticated;
  final bool aiAvailable;
  final bool aiConsentGranted;
  final bool aiContextConsent;
  final List<String> selectedIds;
  final RouterOverride override;
  final bool notificationsAllowed;
  final bool exactAlarmsAllowed;
  final RouterPolicy policy;
}

class RouterSuggestion {
  const RouterSuggestion({required this.day, required this.time});
  final String day;
  final String time;

  Map<String, String> toJson() => {'day': day, 'time': time};
}

class RouterAvailabilityCheck {
  const RouterAvailabilityCheck({
    required this.day,
    required this.time,
    this.exactIds = const [],
    this.nearbyIds = const [],
  });

  final String day;
  final String time;
  final List<String> exactIds;
  final List<String> nearbyIds;
}

class RouterProposal {
  const RouterProposal({
    required this.action,
    required this.taskId,
    this.set = const {},
    this.preservedReminder,
    this.requiresDeleteTap = false,
  });

  final String action;
  final String taskId;
  final Map<String, Object?> set;
  final RouterReminder? preservedReminder;
  final bool requiresDeleteTap;
}

class RouterAiRequest {
  const RouterAiRequest({required this.operation, this.needsContext = false});

  final RouterAiOperation operation;
  final bool needsContext;
}

class RouterDecision {
  const RouterDecision({
    required this.route,
    required this.reason,
    required this.message,
    this.providerCalls = 0,
    this.taskWrites = 0,
    this.schedulerWrites = 0,
    this.resultIds = const [],
    this.count,
    this.candidateIds = const [],
    this.disclosedIds = const [],
    this.draft,
    this.batch = const [],
    this.suggestions = const [],
    this.dateOptions = const [],
    this.chipConflicts = const {},
    this.exactIds = const [],
    this.nearbyIds = const [],
    this.blockers = const [],
    this.proposal,
    this.targetScoreNumerator,
    this.targetScoreDenominator,
    this.checks = const [],
    this.aiRequest,
    this.reusesCard,
    this.previousTime,
    this.dismissedCard,
    this.rawRetained = false,
    this.rawText,
    this.canInferCompletionDay,
    this.canScheduleCondition,
    this.requiresTarget,
    this.confirmed,
  });

  final RouterRouteKind route;
  final String reason;
  final String message;
  final int providerCalls;
  final int taskWrites;
  final int schedulerWrites;
  final List<String> resultIds;
  final int? count;
  final List<String> candidateIds;
  final List<String> disclosedIds;
  final RouterDraftValues? draft;
  final List<({RouterDraftValues draft, List<String> timeOptions})> batch;
  final List<RouterSuggestion> suggestions;
  final List<String> dateOptions;
  final Map<String, List<String>> chipConflicts;
  final List<String> exactIds;
  final List<String> nearbyIds;
  final List<String> blockers;
  final RouterProposal? proposal;
  final int? targetScoreNumerator;
  final int? targetScoreDenominator;
  final List<RouterAvailabilityCheck> checks;
  final RouterAiRequest? aiRequest;
  final String? reusesCard;
  final String? previousTime;
  final String? dismissedCard;
  final bool rawRetained;
  final String? rawText;
  final bool? canInferCompletionDay;
  final bool? canScheduleCondition;
  final bool? requiresTarget;
  final bool? confirmed;

  bool get isLocal =>
      route != RouterRouteKind.escalateAi &&
      route != RouterRouteKind.fallbackUnavailable;
}
