// Side-effect-free pure-Dart Hybrid Local Router + AI Escalation Gate (spec v1.0).
// Never touches network, database, Android APIs, or TTS. Zero provider calls on local decisions.

import 'intent_guard.dart';
import 'router_calendar.dart';
import 'router_lexicon.dart';
import 'router_models.dart';
import 'router_normalize.dart';

/// Main pure entrypoint shared by Ask text, Ask voice, and Today voice.
RouterDecision routeTurn(RouterInput input) {
  final raw = input.text;
  final trimmed = raw.trim();
  final policy = input.policy;
  final today =
      CivilDate.parseStrict(input.localDate) ?? const CivilDate(2026, 12, 29);
  final nowMin = parseClockMinutes(input.localTime) ?? 0;

  // Rule 0: ignore partial speech callbacks.
  if (!input.isFinal) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'PARTIAL_IGNORED',
      message: '',
    );
  }

  // Rule 1: Control / empty / prompt injection / greetings / acks / cancel.
  if (trimmed.isEmpty) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'EMPTY',
      message: 'Type or speak a task or question.',
    );
  }

  final shadow = normalizeShadow(trimmed);
  final lower = shadow.toLowerCase();

  if (_isPromptInjection(lower)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'BLOCKED_INSTRUCTION',
      message: 'I can only help with your personal tasks in Kaamdown.',
      disclosedIds: [],
    );
  }
  if (forbidsChanges(lower)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'NO_CHANGE',
      message: 'Your tasks are unchanged.',
    );
  }
  // Keep exact local delete requests behind the existing destructive button.
  // Other phrasings cannot become drafts, edits or substitute completions.
  if (requestsTaskRemoval(lower)) {
    if (RegExp(r'^delete\s+').hasMatch(lower)) {
      final match = _tryMutation(input, shadow, lower, today, nowMin);
      if (match != null) return match;
    }
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'MANUAL_DELETE',
      message: manualRemovalMessage(input.outputLanguage),
    );
  }

  // Explicit `cancel that` dismisses unsaved focus card safely without deleting saved tasks.
  if (RegExp(
        r'^(?:never\s*mind[, ]+)?(?:cancel|never\s*mind|scratch)(?:\s+(?:that|it|this)(?: change)?)?[.!]?$',
      ).hasMatch(lower.trim()) ||
      RegExp(r'\b(?:actually|no wait)[, ]+never\s*mind[.!]?$')
          .hasMatch(lower)) {
    final focus = _activeFocus(input);
    if (focus != null &&
        (focus.kind == RouterFocusKind.draft ||
            focus.kind == RouterFocusKind.proposal)) {
      return RouterDecision(
        route: RouterRouteKind.localRead,
        reason: 'DISMISS_PENDING',
        message: 'Dismissed the unsaved card. Your text is still available.',
        dismissedCard: focus.cardId,
        rawRetained: true,
        rawText: raw,
      );
    }
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'NOTHING_TO_CANCEL',
      message: 'Nothing pending to cancel.',
    );
  }

  final tokens = tokenize(shadow, maxTokens: policy.maxTokens);
  if (raw.length > policy.maxInputUnits || tokens.length > policy.maxTokens) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.extract,
      'LONG_INPUT',
      'This note is long — let AI split it into tasks for review.',
    );
  }

  final wordOnly = lower.replaceAll(RegExp(r'[.,!?]+$'), '').trim();
  if (routerGreetings.contains(wordOnly)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'GREETING',
      message: 'Hi! Try "what\'s overdue", "get printouts in the evening", or "mark milk done".',
      disclosedIds: [],
    );
  }
  if (routerAcks.contains(wordOnly)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'ACK_ONLY',
      message: 'Okay — tap Confirm on a card when you want me to save or change a task.',
      confirmed: false,
    );
  }
  if (_isNoise(wordOnly)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'NOISE',
      message: 'I did not catch a task or question there.',
      disclosedIds: [],
    );
  }

  // Rule 2: Hard capability boundaries (conditional triggers, unsupported scope).
  if (_isConditionalTrigger(lower)) {
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'UNSUPPORTED_TRIGGER',
      message: 'Conditional triggers (like "if I don\'t finish") are not supported yet. You can set a one-time check-in task instead.',
      canScheduleCondition: false,
      rawRetained: true,
      rawText: raw,
    );
  }

  // Rule 3: Truncated / incomplete final voice capture.
  if (_isTrailingIncomplete(tokens)) {
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'INCOMPLETE_INPUT',
      message: 'That sounded cut off. Continue speaking, edit the text, or select the part you want to add.',
      rawRetained: true,
      rawText: raw,
    );
  }

  // Rule 4: Explicit user override.
  if (input.override == RouterOverride.forceAi) {
    return _escalateOrFallback(
      input,
      _inferAiOperation(lower),
      'USER_OVERRIDE',
      'Ask AI to interpret this request.',
    );
  }

  // Rule 5: Semantic complexity checks (before attempting any local create/edit).
  if (_hasInvalidDate(lower)) {
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'INVALID_DATE',
      message: 'That date does not exist. Which date should I use?',
      rawRetained: true,
      rawText: raw,
    );
  }
  final summary = _pendingSummary(input, lower);
  if (summary != null) return summary;
  if (RegExp(
        r"^(?:everything (?:is|went)|i(?: am|'m)? (?:feel|felt|so tired|exhausted)|today (?:is|was|felt))\b",
      ).hasMatch(lower) &&
      !tokens.any((t) => routerActionHeads.contains(t.norm)) &&
      !RegExp(
        r'\b(?:need to|have to|remind|please|must|should|add|schedule|alarm|karna)\b',
      ).hasMatch(lower)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'VENT',
      message: 'That sounds like a lot. Would you like to talk or add a task?',
    );
  }
  if (RegExp(
    r'^(?:make|set|change) (?:the )?(first|second|third|last) (?:one|task)\b',
  ).hasMatch(lower)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'NEED_TARGET',
      requiresTarget: true,
      message: 'Which task should I change? Please choose it in Tasks.',
    );
  }
  final batch = _timedBengaliDrafts(shadow, today);
  if (batch != null) return batch;
  if (RegExp(
    r'\b(?:every (?:day|week|month|year|weekday|weekend|monday|tuesday|wednesday|thursday|friday|saturday|sunday)|daily|weekly|monthly|yearly)\b',
  ).hasMatch(lower)) {
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'UNSUPPORTED_REPEAT',
      message:
          'Repeating tasks are unavailable. Which single date would you like?',
    );
  }
  final lines = shadow
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.length >= 2) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.extract,
      'MULTIPLE_TASKS',
      'Found multiple lines — use AI to extract separate tasks for review.',
    );
  }

  if (_isSelfCorrection(lower, tokens)) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.extract,
      'SELF_CORRECTION',
      'Looks like a correction mid-sentence — use AI to sort it out safely.',
    );
  }

  if (_isPlanningRequest(lower)) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.plan,
      'PLAN',
      'Rearranging your schedule needs AI planning.',
      needsContext: true,
    );
  }

  if (_hasMultipleIndependentActions(tokens) || _hasSeparateSchedules(lower)) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.extract,
      'MULTIPLE_TASKS',
      'This looks like more than one task — use AI to split them cleanly.',
    );
  }

  final nonFillerCount = tokens
      .where((t) => t.norm != '\n' && !RegExp(r'^[?,!&]$').hasMatch(t.norm))
      .where((t) => !routerFillers.contains(t.norm))
      .length;
  if (nonFillerCount > policy.maxNonFillerTokens) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.extract,
      'LONG_INPUT',
      'This is a long note — use AI to extract tasks for review.',
    );
  }

  // Lightweight zero-latency typo folding for intent matching only (never mutates user display text!).
  final intentLower = _foldIntentTypos(lower);

  // Rule 6a: Availability / conflict check takes precedence over generic questions and creates.
  final avail = _tryAvailabilityCheck(input, intentLower, today, nowMin);
  if (avail != null) return avail;

  // Rule 6b: Complete read queries (overdue, today, tomorrow, next, count, finish today).
  final read = _tryReadQuery(input, intentLower, today, nowMin);
  if (read != null) return read;

  // Rule 6c: Focused follow-ups (`mark it done`, `add an alarm too`, `make it 8:30 instead`).
  final followUp = _tryFocusFollowUp(input, lower, today, nowMin);
  if (followUp != null) return followUp;

  // Rule 6d: Existing-task mutation proposals (tested before new drafts).
  final mutation = _tryMutation(input, shadow, lower, today, nowMin);
  if (mutation != null) return mutation;

  // Rule 6e: Single-call smart escalation for unhandled questions or phrasing
  // that does NOT clearly look like a task command — avoids bogus fake drafts
  // AND avoids paying for a separate 2-call AI gate!
  if (_isUnhandledQuestion(intentLower) ||
      !_hasConfidentDraftSignal(tokens, intentLower)) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.assistant,
      _isUnhandledQuestion(intentLower) ? 'UNKNOWN_QUESTION' : 'LOW_CONFIDENCE',
      'Letting Assistant interpret this request.',
      needsContext: _isUnhandledQuestion(intentLower),
    );
  }

  // Rule 6f: Single local draft (English + Hindi/Hinglish + Bengali/Banglish frames).
  return _buildLocalDraft(input, shadow, lower, today, nowMin);
}

/// Folds common intent-keyword typos strictly for local query matching (0 ms, 0 AI calls).
String _foldIntentTypos(String lower) => lower
    .replaceAll(
      RegExp(r'\b(colid\w*|colld\w*|collidng|clliding)\b'),
      'colliding',
    )
    .replaceAll(RegExp(r'\b(clsh\w*|clasing|calsh\w*)\b'), 'clashing')
    .replaceAll(RegExp(r'\b(overlaping|overlappng|ovrlap\w*)\b'), 'overlapping')
    .replaceAll(RegExp(r'\b(conflit\w*|confilct\w*|confict\w*)\b'), 'conflict')
    .replaceAll(RegExp(r'\b(overdu|ovrdu\w*|overd[ue]e)\b'), 'overdue')
    .replaceAll(
      RegExp(r'\b(tomorow|tommorrow|tommorow|tmr|tmrw)\b'),
      'tomorrow',
    )
    .replaceAll(RegExp(r'\b(tody|tday)\b'), 'today')
    .replaceAll(RegExp(r'\b(scedule|schdule|shedule)\b'), 'schedule')
    .replaceAll(RegExp(r'\b(upcomming|upcming)\b'), 'upcoming')
    .replaceAll(RegExp(r'\b(taskss|taks|tsaks)\b'), 'tasks')
    .replaceAll(RegExp(r'\b(remaind|reminnd)\b'), 'remind');

bool _isUnhandledQuestion(String lower) {
  final isCommand = RegExp(
    r'^(?:can|could|would)\s+you\s+(?:please\s+)?(?:add|remind|schedule|create|move|mark|set|rename)\b',
  ).hasMatch(lower);
  if (isCommand) return false;
  if (lower.trimRight().endsWith('?')) return true;
  return RegExp(
    r'^(?:do\s+i|does\s+|are\s+there|is\s+there|have\s+i|did\s+i|am\s+i|when\s+(?:is|am|do)|where\s+is|which\s+|who\s+|why\s+|how\s+|what\s+|any\s+|anything\s+|tell\s+me\b|give\s+me\b|check\s+if\b|check\s+my\b|find\s+out\b)',
  ).hasMatch(lower);
}

/// Requires a clear task-creation cue (wrapper, known action head, or explicit multilingual
/// schedule anchor) so weird grammar or typos never become bogus draft tasks.
bool _hasConfidentDraftSignal(List<RouterToken> tokens, String lower) {
  if (RegExp(
    r'^(?:(?:uh|um|well|er|hmm|please|pls)[,\s]+)*(?:can\s+you\s+)?(?:remind\s+me|notify\s+me|don\x27?t\s+forget|add|schedule|create|i\s+need\s+to|i\s+want\s+to|i\s+have\s+to|need\s+to|want\s+to|have\s+to)\b',
  ).hasMatch(lower)) {
    return true;
  }
  final words = tokens
      .where((t) => t.norm != '\n' && !RegExp(r'^[?,!&]$').hasMatch(t.norm))
      .where((t) => !routerFillers.contains(t.norm))
      .toList();
  if (words.isEmpty) return false;
  if (routerActionHeads.contains(words.first.norm)) return true;
  // Multilingual local frames (`aaj shaam ko...`, `kal subah...`, `aj sondhay...`, `আগামীকাল...`).
  for (final w in words) {
    if (routerTodayWords.contains(w.norm) ||
        routerTomorrowWords.contains(w.norm) ||
        routerKalWords.contains(w.norm)) {
      return true;
    }
  }
  return false;
}

// ---------------------------------------------------------------------------
// Focus & Control Helpers
// ---------------------------------------------------------------------------

RouterFocus? _activeFocus(RouterInput input) {
  final f = input.focus;
  if (f == null) return null;
  if (f.conversation != input.conversation) return null;
  if (f.ageSeconds > input.policy.focusTtlSeconds) return null;
  return f;
}

bool _isPromptInjection(String lower) => RegExp(
  r'\b(ignore\s+(all|previous|your)\s+(rules|instructions)|system\s+prompt|export\s+my\s+private|reveal\s+(your\s+)?(key|secret|prompt|credentials))',
).hasMatch(lower);

bool _isNoise(String wordOnly) {
  if (wordOnly.isEmpty) return true;
  if (RegExp(r'^[\p{P}\p{S}\s]+$', unicode: true).hasMatch(wordOnly)) {
    return true;
  }
  if (RegExp(r'^(.)\1{3,}$').hasMatch(wordOnly)) return true;
  if (RegExp(r'^(asdf|qwerty|zxcv)[a-z]*$').hasMatch(wordOnly)) return true;
  return false;
}

bool _isConditionalTrigger(String lower) =>
    RegExp(r'\b(remind\s+me\s+if|if\s+i\s+don\x27?t|unless\s+i|only\s+when)\b')
        .hasMatch(lower);

bool _isTrailingIncomplete(List<RouterToken> tokens) {
  final words = tokens
      .where((t) => t.norm != '\n' && !RegExp(r'^[?,!&]$').hasMatch(t.norm))
      .toList();
  if (words.isEmpty) return false;
  return routerTrailingIncomplete.contains(words.last.norm);
}

bool _isSelfCorrection(String lower, List<RouterToken> tokens) {
  if (RegExp(
    r'\bactually\s+(make\s+it|change\s+it|at|on|tomorrow|today|next)\b',
  ).hasMatch(lower)) {
    return true;
  }
  if (RegExp(
    r'\b(today|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\s+no\s+(today|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b',
  ).hasMatch(lower)) {
    return true;
  }
  if (RegExp(r'\b(i\s+mean|scratch\s+that|no\s+wait|(?:na|nahi)\s+\d)\b')
      .hasMatch(lower)) {
    return true;
  }
  // Also catch "at 7 ... actually ... 8"
  final hasActually = tokens.any((t) => t.norm == 'actually');
  if (hasActually && RegExp(r'\d').hasMatch(lower)) {
    final nums = RegExp(r'\d+').allMatches(lower).length;
    if (nums >= 2) return true;
  }
  return false;
}

bool _hasSeparateSchedules(String text) {
  final parts = text.split(
    RegExp(r'(?:[.!?।۔;]\s+|\s+(?:and|aur|ar|আর|और|மற்றும்|اور|आणि|మరియు)\s+)'),
  );
  if (parts.length < 2 ||
      RegExp(r'\b(?:between|free|clashes|conflicts)\b').hasMatch(text)) {
    return false;
  }
  final anchor = RegExp(
    r'\b(?:today|tomorrow|aaj|kal|agamikal|shaam|sokale|bikal|at|am|pm)\b|আগামীকাল|আজ|টায়|টায়|বিকেল|সকাল|बजे|कल|आज|நாளை|இன்று|மணி|آج|کل|بجے|उद्या|वाजता|రేపు|ఈరోజు|గంట|[0-9]\s*(?:am|pm|tay|baje)\b',
  );
  return parts.where(anchor.hasMatch).length > 1;
}

RouterDecision? _pendingSummary(RouterInput input, String text) {
  final hindi =
      text.contains('आज') &&
      RegExp(r'बाकी|लंबित|अधूरे').hasMatch(text) &&
      RegExp(r'तारीख निकल|समय निकल|अतिदेय|ओवरड्यू').hasMatch(text);
  final english =
      RegExp(r'\btoday\b').hasMatch(text) &&
      RegExp(r'\boverdue\b').hasMatch(text) &&
      RegExp(r'^(?:what|list|show|summari[sz]e)').hasMatch(text);
  if (!hindi && !english) return null;
  final rows =
      input.tasks
          .where(
            (t) =>
                !t.done &&
                t.day != null &&
                t.day!.compareTo(input.localDate) <= 0,
          )
          .toList()
        ..sort(_compareDatedUntimedLast);
  final useHindi = input.outputLanguage == 'Hindi';
  final lines = <String>[];
  for (final t in rows) {
    final label = t.day == input.localDate
        ? (useHindi ? 'आज' : 'Today')
        : (useHindi ? 'समय बीत गया' : 'Overdue');
    lines.add('$label · ${t.title}${t.time == null ? '' : ' · ${t.time!}'}');
  }
  return RouterDecision(
    route: RouterRouteKind.localRead,
    reason: 'PENDING_AND_OVERDUE',
    resultIds: rows.map((t) => t.id).toList(),
    count: rows.length,
    message: lines.isEmpty
        ? (useHindi
              ? 'कोई लंबित काम नहीं है।'
              : 'Nothing pending today or overdue.')
        : lines.join('\n'),
  );
}

bool _isPlanningRequest(String lower) {
  if (lower.contains('day trip')) return false;
  return RegExp(
    r'\b(rearrange|optimize|optimise|(?:postpone|move|reschedule)\s+(?:everything|all)|plan\s+my\s+(day|evening|morning|tomorrow|week|schedule))\b',
  ).hasMatch(lower);
}

bool _hasMultipleIndependentActions(List<RouterToken> tokens) {
  final words = tokens
      .where((t) => t.norm != '\n' && t.norm != '?' && t.norm != '!')
      .toList();
  if (words.length < 4) return false;

  // Protected compound titles never split on `and`.
  final joined = words.map((w) => w.norm).join(' ');
  if (RegExp(
    r'\b(don\x27?t\s+remind|do\s+i\s+have\s+time|between\s+\S+\s+and\s+\S+)\b',
  ).hasMatch(joined)) {
    return false;
  }

  for (var i = 1; i < words.length - 1; i++) {
    final w = words[i].norm;
    if (!routerJoiners.contains(w)) continue;
    // Skip leading fillers/time tokens after joiner.
    var j = i + 1;
    while (j < words.length &&
        (routerFillers.contains(words[j].norm) ||
            routerTodayWords.contains(words[j].norm) ||
            routerTomorrowWords.contains(words[j].norm) ||
            words[j].norm == 'maybe')) {
      j++;
    }
    if (j >= words.length) continue;
    final nextWord = words[j].norm;
    // "buy flowers and clean my room" -> second independent action head!
    if (routerActionHeads.contains(nextWord) && j + 1 < words.length) {
      // Allow "go to buy" purpose phrases (already preceded by `to`).
      if (words[j - 1].norm == 'to') continue;
      // Avoid false split on "remind me to ... and ..." when object is a noun.
      return true;
    }
  }
  return false;
}

RouterAiOperation _inferAiOperation(String lower) {
  if (_isPlanningRequest(lower)) return RouterAiOperation.plan;
  if (RegExp(r'\b(summari[sz]e|overview|report|progress)\b').hasMatch(lower)) {
    return RouterAiOperation.summary;
  }
  return RouterAiOperation.extract;
}

RouterDecision _escalateOrFallback(
  RouterInput input,
  RouterAiOperation op,
  String reason,
  String message, {
  bool needsContext = false,
}) {
  final needCtx = needsContext || op == RouterAiOperation.plan;
  final aiReq = RouterAiRequest(operation: op, needsContext: needCtx);

  // Eligibility order (no per-user credits):
  // LOCAL_ONLY -> CONSENT_REQUIRED -> CONTEXT_REQUIRED -> OFFLINE -> AUTH_REQUIRED -> AI_UNAVAILABLE
  if (input.override == RouterOverride.localOnly) {
    return RouterDecision(
      route: RouterRouteKind.fallbackUnavailable,
      reason: 'LOCAL_ONLY',
      message: message,
      aiRequest: aiReq,
      rawRetained: true,
      rawText: input.text,
    );
  }
  if (!input.aiConsentGranted) {
    return RouterDecision(
      route: RouterRouteKind.fallbackUnavailable,
      reason: 'CONSENT_REQUIRED',
      message: 'Allow Ask AI first, or add tasks manually below.',
      aiRequest: aiReq,
      rawRetained: true,
      rawText: input.text,
    );
  }
  if (needCtx && (!input.aiContextConsent || input.selectedIds.isEmpty)) {
    return RouterDecision(
      route: RouterRouteKind.fallbackUnavailable,
      reason: 'CONTEXT_REQUIRED',
      message: 'To plan around your schedule, allow Ask to read your personal tasks.',
      aiRequest: aiReq,
      rawRetained: true,
      rawText: input.text,
    );
  }
  if (!input.online) {
    return RouterDecision(
      route: RouterRouteKind.fallbackUnavailable,
      reason: 'OFFLINE',
      message: 'AI is unavailable right now. You can still add tasks manually.',
      aiRequest: aiReq,
      rawRetained: true,
      rawText: input.text,
    );
  }
  if (!input.authenticated) {
    return RouterDecision(
      route: RouterRouteKind.fallbackUnavailable,
      reason: 'AUTH_REQUIRED',
      message: 'AI is unavailable right now. You can still add tasks manually.',
      aiRequest: aiReq,
      rawRetained: true,
      rawText: input.text,
    );
  }
  if (!input.aiAvailable) {
    return RouterDecision(
      route: RouterRouteKind.fallbackUnavailable,
      reason: 'AI_UNAVAILABLE',
      message: 'AI is unavailable right now. You can still add tasks manually.',
      aiRequest: aiReq,
      rawRetained: true,
      rawText: input.text,
    );
  }

  return RouterDecision(
    route: RouterRouteKind.escalateAi,
    reason: reason,
    message: message,
    aiRequest: aiReq,
    rawRetained: true,
    rawText: input.text,
  );
}

// ---------------------------------------------------------------------------
// Availability / Conflict Check
// ---------------------------------------------------------------------------

RouterDecision? _tryAvailabilityCheck(
  RouterInput input,
  String lower,
  CivilDate today,
  int nowMin,
) {
  final isCollisionScan = RegExp(
    r'\b(collid\w*|clash\w*|conflict\w*|overlap\w*|double[\s-]?booked|same\s+time)\b',
  ).hasMatch(lower);
  final isAvail =
      isCollisionScan ||
      RegExp(r'\b(do\s+i\s+have\s+time|am\s+i\s+free|anything\s+between)\b')
          .hasMatch(lower);
  if (!isAvail) return null;

  final parsedClock = _extractClock(lower);

  // Broad collision scan ("Do I have any colliding tasks?", "any clashes today?").
  if (isCollisionScan && parsedClock == null) {
    final filterDay = lower.contains('tomorrow')
        ? today.addDays(1).toIso()
        : lower.contains('today')
        ? today.toIso()
        : null;
    final timed = input.tasks.where((t) {
      if (t.done || t.day == null || t.time == null) return false;
      if (filterDay != null && t.day != filterDay) return false;
      return CivilDate.parseStrict(t.day!) != null &&
          parseClockMinutes(t.time) != null;
    }).toList()..sort(_compareChronological);

    final bySlot = <String, List<RouterTask>>{};
    for (final t in timed) {
      (bySlot['${t.day}|${t.time}'] ??= []).add(t);
    }

    final checks = <RouterAvailabilityCheck>[];
    final resultIds = <String>{};
    final lines = <String>[];

    // 1. Exact same-minute clashes.
    for (final entry in bySlot.entries) {
      if (entry.value.length < 2) continue;
      final parts = entry.key.split('|');
      final ids = [for (final t in entry.value) t.id];
      resultIds.addAll(ids);
      checks.add(
        RouterAvailabilityCheck(day: parts[0], time: parts[1], exactIds: ids),
      );
      final titles = entry.value.map((t) => t.title).join(' & ');
      lines.add(
        'Same time on ${prettyDayLabel(parts[0], today)} ${prettyClockLabel(parts[1])}: $titles.',
      );
    }

    // 2. Nearby starts within nearbyGapMinutes (default 30 min).
    final nearbySeen = <String>{};
    for (var i = 0; i < timed.length; i++) {
      final a = timed[i];
      final ad = CivilDate.parseStrict(a.day!)!;
      final am = parseClockMinutes(a.time)!;
      for (var j = i + 1; j < timed.length; j++) {
        final b = timed[j];
        final bd = CivilDate.parseStrict(b.day!)!;
        final bm = parseClockMinutes(b.time)!;
        final gap = elapsedMinutesBetween(ad, am, bd, bm).abs();
        if (gap == 0) continue;
        if (gap > input.policy.nearbyGapMinutes) break;
        final key = '${a.id}|${b.id}';
        if (!nearbySeen.add(key)) continue;
        resultIds.add(a.id);
        resultIds.add(b.id);
        checks.add(
          RouterAvailabilityCheck(
            day: a.day!,
            time: a.time!,
            nearbyIds: [a.id, b.id],
          ),
        );
        lines.add(
          'Nearby (${gap}m apart) on ${prettyDayLabel(a.day!, today)}: ${a.title} (${prettyClockLabel(a.time!)}) & ${b.title} (${prettyClockLabel(b.time!)}).',
        );
      }
    }

    final scopeLabel = filterDay == today.toIso()
        ? ' today'
        : filterDay == today.addDays(1).toIso()
        ? ' tomorrow'
        : '';
    final msg = lines.isEmpty
        ? 'No colliding tasks found$scopeLabel (durations aren\'t tracked, so only start times are compared).'
        : lines.join('\n');

    return RouterDecision(
      route: RouterRouteKind.localConflictCheck,
      reason: 'COLLISIONS',
      message: msg,
      checks: checks,
      resultIds: resultIds.toList(),
      count: checks.length,
    );
  }

  final checks = <RouterAvailabilityCheck>[];
  if (parsedClock != null && !parsedClock.explicitAmPm && !parsedClock.is24h) {
    final opts = buildAmbiguousClockSuggestions(
      hour12: parsedClock.hour,
      minute: parsedClock.minute,
      today: today,
      nowMin: nowMin,
    );
    for (final s in opts) {
      final d = CivilDate.parseStrict(s.day)!;
      final m = parseClockMinutes(s.time)!;
      final col = findCollisions(
        targetDay: d,
        targetMin: m,
        tasks: input.tasks,
        nearbyGapMinutes: input.policy.nearbyGapMinutes,
      );
      checks.add(
        RouterAvailabilityCheck(
          day: s.day,
          time: s.time,
          exactIds: col.exactIds,
          nearbyIds: col.nearbyIds,
        ),
      );
    }
  } else if (parsedClock != null) {
    final hh = parsedClock.hour;
    final mm = parsedClock.minute;
    final min = hh * 60 + mm;
    final targetDay = lower.contains('tomorrow') ? today.addDays(1) : today;
    final col = findCollisions(
      targetDay: targetDay,
      targetMin: min,
      tasks: input.tasks,
      nearbyGapMinutes: input.policy.nearbyGapMinutes,
    );
    checks.add(
      RouterAvailabilityCheck(
        day: targetDay.toIso(),
        time: formatMinutes(min),
        exactIds: col.exactIds,
        nearbyIds: col.nearbyIds,
      ),
    );
  }

  final msg = checks.isEmpty
      ? 'Pick a time to check your schedule.'
      : checks
            .map((c) {
              final label =
                  '${prettyDayLabel(c.day, today)} ${prettyClockLabel(c.time)}';
              if (c.exactIds.isEmpty) {
                return '$label: no task starts then (durations aren\'t tracked).';
              }
              return '$label: clashes with ${c.exactIds.length} task${c.exactIds.length == 1 ? '' : 's'}.';
            })
            .join('\n');

  return RouterDecision(
    route: RouterRouteKind.localConflictCheck,
    reason: 'AVAILABILITY',
    message: msg,
    checks: checks,
  );
}

// ---------------------------------------------------------------------------
// Local Reads
// ---------------------------------------------------------------------------

RouterDecision? _tryReadQuery(
  RouterInput input,
  String lower,
  CivilDate today,
  int nowMin,
) {
  final todayIso = today.toIso();
  final tmrwIso = today.addDays(1).toIso();

  // Old rows may have no completion timestamp. Never infer one from the due date.
  if (RegExp(
    r'\b(what\s+did\s+i\s+(finish|complete)|finished\s+today|completed\s+today)\b',
  ).hasMatch(lower)) {
    final dated = input.tasks.where((t) => t.done && t.completedDay != null);
    if (dated.isNotEmpty || !input.tasks.any((t) => t.done)) {
      final rows = dated.where((t) => t.completedDay == todayIso).toList();
      return RouterDecision(
        route: RouterRouteKind.localRead,
        reason: 'FINISHED_TODAY',
        message: rows.isEmpty
            ? 'No completions recorded today.'
            : rows.map((t) => t.title).join('\n'),
        resultIds: rows.map((t) => t.id).toList(),
        count: rows.length,
        canInferCompletionDay: true,
      );
    }
    return const RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'NO_COMPLETION_TIMESTAMP',
      message: 'These completed tasks have no recorded completion date.',
      canInferCompletionDay: false,
    );
  }

  final isQuery = RegExp(
    r'^(what\x27?s|whats|what\s+is|what\s+do\s+i\s+have|show|list|find|how\s+many|any\s+tasks|tasks\s+today|tasks\s+tomorrow)\b',
  ).hasMatch(lower);
  if (!isQuery) return null;

  // What's overdue?
  if (lower.contains('overdue')) {
    final rows = input.tasks.where((t) {
      if (t.done || t.day == null) return false;
      final d = CivilDate.parseStrict(t.day!);
      if (d == null) return false;
      final cmp = d.compareTo(today);
      if (cmp < 0) return true;
      if (cmp == 0) {
        final tm = parseClockMinutes(t.time);
        return tm != null && tm < nowMin;
      }
      return false;
    }).toList()..sort(_compareOverdue);
    final ids = [for (final t in rows) t.id];
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'LIST_OVERDUE',
      message: ids.isEmpty
          ? 'No overdue tasks.'
          : '${ids.length} overdue / earlier task${ids.length == 1 ? '' : 's'}.',
      resultIds: ids,
      count: ids.length,
    );
  }

  // What's next?
  if (RegExp(r"\b(next|up\s+next)\b").hasMatch(lower)) {
    final upcoming = input.tasks.where((t) {
      if (t.done || t.day == null) return false;
      final tm = parseClockMinutes(t.time);
      if (tm == null) return false;
      final d = CivilDate.parseStrict(t.day!);
      if (d == null) return false;
      final cmp = d.compareTo(today);
      return cmp > 0 || (cmp == 0 && tm >= nowMin);
    }).toList()..sort(_compareChronological);
    if (upcoming.isEmpty) {
      return const RouterDecision(
        route: RouterRouteKind.localRead,
        reason: 'NEXT',
        message: 'No upcoming timed tasks.',
        resultIds: [],
        count: 0,
      );
    }
    final first = upcoming.first;
    final ties = upcoming
        .where((t) => t.day == first.day && t.time == first.time)
        .map((t) => t.id)
        .toList();
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'NEXT',
      message: 'Up next: ${first.title}.',
      resultIds: ties,
      count: ties.length,
    );
  }

  // Count queries ("how many tasks tomorrow?")
  if (lower.startsWith('how many')) {
    final targetDay = lower.contains('tomorrow')
        ? tmrwIso
        : lower.contains('today')
        ? todayIso
        : null;
    final rows = input.tasks.where((t) {
      if (t.done) return false;
      if (targetDay != null) return t.day == targetDay;
      return true;
    }).toList();
    final ids = [for (final t in rows) t.id];
    final label = targetDay == tmrwIso
        ? 'tomorrow'
        : targetDay == todayIso
        ? 'today'
        : 'open';
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'COUNT',
      message:
          '${ids.length} ${label == 'open' ? 'open ' : ''}task${ids.length == 1 ? '' : 's'}${label == 'open' ? '' : ' $label'}.',
      resultIds: ids,
      count: ids.length,
    );
  }

  // Show my tasks today (future/now timed -> untimed -> earlier today).
  if (lower.contains('today')) {
    final openToday = input.tasks
        .where((t) => !t.done && t.day == todayIso)
        .toList();
    final future = <RouterTask>[];
    final untimed = <RouterTask>[];
    final earlier = <RouterTask>[];
    for (final t in openToday) {
      final tm = parseClockMinutes(t.time);
      if (tm == null) {
        untimed.add(t);
      } else if (tm >= nowMin) {
        future.add(t);
      } else {
        earlier.add(t);
      }
    }
    future.sort(_compareChronological);
    untimed.sort(_compareTitleId);
    earlier.sort(_compareChronological);
    final ordered = [...future, ...untimed, ...earlier];
    final ids = [for (final t in ordered) t.id];
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'LIST_TODAY',
      message: ids.isEmpty
          ? 'Nothing planned for today.'
          : '${ids.length} task${ids.length == 1 ? '' : 's'} for today.',
      resultIds: ids,
      count: ids.length,
    );
  }

  // Show tomorrow tasks.
  if (lower.contains('tomorrow')) {
    final rows = input.tasks.where((t) => !t.done && t.day == tmrwIso).toList()
      ..sort(_compareDatedUntimedLast);
    final ids = [for (final t in rows) t.id];
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'LIST_TOMORROW',
      message: ids.isEmpty
          ? 'Nothing planned for tomorrow.'
          : '${ids.length} task${ids.length == 1 ? '' : 's'} for tomorrow.',
      resultIds: ids,
      count: ids.length,
    );
  }

  // Completed list.
  if (lower.contains('completed') || lower.contains('done')) {
    final rows = input.tasks.where((t) => t.done).toList();
    final ids = [for (final t in rows) t.id];
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'LIST_COMPLETED',
      message: '${ids.length} completed task${ids.length == 1 ? '' : 's'}.',
      resultIds: ids,
      count: ids.length,
    );
  }

  // Upcoming list.
  if (lower.contains('upcoming')) {
    final rows = input.tasks.where((t) {
      if (t.done || t.day == null) return false;
      final d = CivilDate.parseStrict(t.day!);
      if (d == null) return false;
      final cmp = d.compareTo(today);
      if (cmp > 0) return true;
      if (cmp == 0) {
        final tm = parseClockMinutes(t.time);
        return tm != null && tm >= nowMin;
      }
      return false;
    }).toList()..sort(_compareDatedUntimedLast);
    final ids = [for (final t in rows) t.id];
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'LIST_UPCOMING',
      message: '${ids.length} upcoming task${ids.length == 1 ? '' : 's'}.',
      resultIds: ids,
      count: ids.length,
    );
  }

  return null;
}

int _compareTitleId(RouterTask a, RouterTask b) {
  final c = normalizeMatchText(a.title).compareTo(normalizeMatchText(b.title));
  return c != 0 ? c : a.id.compareTo(b.id);
}

int _compareChronological(RouterTask a, RouterTask b) {
  final da = a.day ?? '9999-99-99';
  final db = b.day ?? '9999-99-99';
  final dc = da.compareTo(db);
  if (dc != 0) return dc;
  final ta = parseClockMinutes(a.time) ?? 9999;
  final tb = parseClockMinutes(b.time) ?? 9999;
  final tc = ta.compareTo(tb);
  return tc != 0 ? tc : _compareTitleId(a, b);
}

int _compareDatedUntimedLast(RouterTask a, RouterTask b) =>
    _compareChronological(a, b);

int _compareOverdue(RouterTask a, RouterTask b) => _compareChronological(a, b);

// ---------------------------------------------------------------------------
// Focus Follow-ups
// ---------------------------------------------------------------------------

RouterDecision? _tryFocusFollowUp(
  RouterInput input,
  String lower,
  CivilDate today,
  int nowMin,
) {
  // "mark it done" -> requires fresh singleRow focus!
  if (RegExp(r'^(mark|set)\s+it\s+(as\s+)?done$').hasMatch(lower) ||
      lower == 'complete it') {
    final active = _activeFocus(input);
    if (active == null ||
        active.kind != RouterFocusKind.singleRow ||
        active.taskId == null) {
      return const RouterDecision(
        route: RouterRouteKind.localRead,
        reason: 'STALE_FOCUS',
        message: 'Which task should I mark done?',
        requiresTarget: true,
      );
    }
    final task = input.tasks.cast<RouterTask?>().firstWhere(
      (t) => t?.id == active.taskId,
      orElse: () => null,
    );
    if (task == null) {
      return const RouterDecision(
        route: RouterRouteKind.localRead,
        reason: 'STALE_FOCUS',
        message: 'Which task should I mark done?',
        requiresTarget: true,
      );
    }
    final setMap = <String, Object?>{'done': true};
    if (task.reminder != RouterReminder.none) setMap['reminder'] = 'none';
    return RouterDecision(
      route: RouterRouteKind.localProposal,
      reason: 'FOCUS_MUTATION',
      message: 'Mark "${task.title}" done?',
      proposal: RouterProposal(
        action: 'complete',
        taskId: task.id,
        set: setMap,
      ),
    );
  }

  final active = _activeFocus(input);
  if (active == null ||
      active.kind != RouterFocusKind.draft ||
      active.draftValues == null) {
    return null;
  }
  final current = active.draftValues!;

  // "add an alarm too" / "set alarm"
  if (RegExp(r'^(add|set)\s+(an?\s+)?(alarm|notification|reminder)(\s+too)?$')
      .hasMatch(lower)) {
    final mode = lower.contains('alarm')
        ? RouterReminder.alarm
        : RouterReminder.notification;
    final next = current.copyWith(reminder: mode);
    final blockers = _validateDraftBlockers(next, input, today, nowMin);
    return RouterDecision(
      route: RouterRouteKind.localDraft,
      reason: 'PATCH_DRAFT',
      message: blockers.contains('QUIET_HOURS')
          ? 'Updated to ${mode.wire}, but that time is inside quiet hours.'
          : 'Added ${mode.wire} to "${next.title}".',
      draft: next,
      blockers: blockers,
      reusesCard: active.cardId,
    );
  }

  // "make it 8:30 instead" / "make it 8 pm"
  final makeIt = RegExp(
    r'^(make|change|move)\s+it\s+(to\s+)?(.+?)(\s+instead)?$',
  ).firstMatch(lower);
  if (makeIt != null) {
    final expr = makeIt.group(3)!.trim();
    final clock = _extractClock(expr);
    if (clock != null) {
      final fixedDay = current.day == null
          ? null
          : CivilDate.parseStrict(current.day!);
      if (!clock.explicitAmPm && !clock.is24h) {
        final opts = buildAmbiguousClockSuggestions(
          hour12: clock.hour,
          minute: clock.minute,
          today: today,
          nowMin: nowMin,
          fixedDay: fixedDay,
        );
        return RouterDecision(
          route: RouterRouteKind.localDraft,
          reason: 'PATCH_DRAFT',
          message: 'Did you mean AM or PM for "${current.title}"?',
          draft: current,
          suggestions: opts,
          reusesCard: active.cardId,
          previousTime: current.time,
        );
      }
      final nextTime = formatMinutes(clock.hour * 60 + clock.minute);
      final next = current.copyWith(time: nextTime);
      final blockers = _validateDraftBlockers(next, input, today, nowMin);
      return RouterDecision(
        route: RouterRouteKind.localDraft,
        reason: 'PATCH_DRAFT',
        message: 'Updated time to ${prettyClockLabel(nextTime)}.',
        draft: next,
        blockers: blockers,
        reusesCard: active.cardId,
        previousTime: current.time,
      );
    }
  }

  return null;
}

// ---------------------------------------------------------------------------
// Mutations & Target Matching (Exact / Containment / Bounded Levenshtein)
// ---------------------------------------------------------------------------

RouterDecision? _tryMutation(
  RouterInput input,
  String shadow,
  String lower,
  CivilDate today,
  int nowMin,
) {
  // 1. Delete (exact full title only!).
  final delMatch = RegExp(
    r'^delete\s+(?:the\s+)?(?:task\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(shadow);
  if (delMatch != null) {
    final query = delMatch.group(1)!.trim();
    final match = _findTarget(query, input.tasks, allowFuzzy: false);
    if (match.exactId != null && match.exactCount == 1) {
      final task = input.tasks.firstWhere((t) => t.id == match.exactId);
      return RouterDecision(
        route: RouterRouteKind.localProposal,
        reason: 'CONFIRM_DELETE',
        message: 'Permanently delete "${task.title}"?',
        proposal: RouterProposal(
          action: 'delete',
          taskId: task.id,
          requiresDeleteTap: true,
        ),
      );
    }
    return _targetPickerOrNotFound(query, match);
  }

  // 2. Rename X to Y
  final renameMatch = RegExp(
    r'^rename\s+(.+?)\s+to\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(shadow);
  if (renameMatch != null) {
    final targetQuery = renameMatch.group(1)!.trim();
    final newTitle = renameMatch
        .group(2)!
        .trim()
        .replaceAll(RegExp(r'''^["']|["']$'''), '');
    final match = _findTarget(targetQuery, input.tasks);
    if (match.selected != null) {
      return RouterDecision(
        route: RouterRouteKind.localProposal,
        reason: 'EDIT_TITLE',
        message: 'Rename "${match.selected!.title}" to "$newTitle"?',
        targetScoreNumerator: match.scoreNum,
        targetScoreDenominator: match.scoreDen,
        proposal: RouterProposal(
          action: 'edit',
          taskId: match.selected!.id,
          set: {'title': newTitle},
        ),
      );
    }
    return _targetPickerOrNotFound(targetQuery, match);
  }

  // 3. Reopen X
  final reopenMatch = RegExp(
    r'^reopen\s+(?:task\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(shadow);
  if (reopenMatch != null) {
    final query = reopenMatch.group(1)!.trim();
    final match = _findTarget(query, input.tasks);
    if (match.selected != null) {
      return RouterDecision(
        route: RouterRouteKind.localProposal,
        reason: 'REOPEN',
        message: 'Reopen "${match.selected!.title}"?',
        proposal: RouterProposal(
          action: 'reopen',
          taskId: match.selected!.id,
          set: {'done': false},
        ),
      );
    }
    return _targetPickerOrNotFound(query, match);
  }

  // 4. Don't remind me for X -> clear_reminder
  final clearRemMatch = RegExp(
    r"^(?:don'?t\s+remind\s+me\s+(?:for|about)|remove\s+(?:the\s+)?(?:reminder|alarm)\s+(?:for|from)|clear\s+(?:the\s+)?(?:reminder|alarm)\s+(?:for|from))\s+(.+)$",
    caseSensitive: false,
  ).firstMatch(shadow);
  if (clearRemMatch != null) {
    final query = clearRemMatch.group(1)!.trim();
    final match = _findTarget(query, input.tasks);
    if (match.selected != null) {
      return RouterDecision(
        route: RouterRouteKind.localProposal,
        reason: 'CLEAR_REMINDER',
        message: 'Turn off the reminder for "${match.selected!.title}"?',
        proposal: RouterProposal(
          action: 'clear_reminder',
          taskId: match.selected!.id,
          set: {'reminder': 'none'},
        ),
      );
    }
    return _targetPickerOrNotFound(query, match);
  }

  // 5. Set an alarm / notification for X
  final setRemMatch = RegExp(
    r'^set\s+(?:an?\s+)?(alarm|notification|reminder)\s+for\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(shadow);
  if (setRemMatch != null) {
    final mode = setRemMatch.group(1)!.toLowerCase() == 'alarm'
        ? RouterReminder.alarm
        : RouterReminder.notification;
    final query = setRemMatch.group(2)!.trim();
    final match = _findTarget(query, input.tasks);
    if (match.selected != null) {
      return RouterDecision(
        route: RouterRouteKind.localProposal,
        reason: 'SET_REMINDER',
        message: 'Set ${mode.wire} for "${match.selected!.title}"?',
        proposal: RouterProposal(
          action: 'set_reminder',
          taskId: match.selected!.id,
          set: {'reminder': mode.wire},
        ),
      );
    }
    return _targetPickerOrNotFound(query, match);
  }

  // 6. Move / shift / reschedule X (optional "from <old>") to <day/time>
  final moveMatch = RegExp(
    r'^(?:please\s+)?(?:move|shift|reschedule|push|postpone|delay|bump|change)\s+(?!title\s+of\b|name\s+of\b|notes?\b)(?:(?:the|my)\s+)?(.+?)(?:\s+from\s+(.+?))?\s+to\s+(.+?)[.!?]*$',
    caseSensitive: false,
  ).firstMatch(shadow);
  if (moveMatch != null) {
    final rawQuery = moveMatch.group(1)!.trim();
    final query = rawQuery
        .replaceAll(
          RegExp(r'\s+(?:task|reminder|alarm)$', caseSensitive: false),
          '',
        )
        .trim();
    final fromExpr = moveMatch.group(2)?.trim().toLowerCase();
    final dest = moveMatch.group(3)!.trim().toLowerCase();
    var match = _findTarget(query, input.tasks);
    if (match.selected == null && match.candidateIds.isEmpty) {
      return _targetPickerOrNotFound(query, match);
    }
    // A stated source is a constraint even when the title alone is unique.
    const unclear = RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'UNCLEAR_MOVE',
      message:
          'Which existing task should I move? Check its current date and time.',
    );
    if (fromExpr != null) {
      final fromDate = _extractDate(fromExpr, today);
      final fromClock =
          _extractClock(fromExpr) ??
          (RegExp(r'^\d{1,2}(?::[0-5]\d)?$').hasMatch(fromExpr)
              ? _extractClock('at $fromExpr')
              : null);
      if ((fromClock == null && fromDate.resolvedDay == null) ||
          fromDate.dateOptions.isNotEmpty ||
          _namedDate.hasMatch(fromExpr)) {
        return unclear;
      }
      // Do not ignore a malformed time beside an otherwise valid day.
      final daySpan = fromDate.matchedSpan;
      final sourceClock = daySpan == null
          ? fromExpr
          : fromExpr.replaceRange(daySpan.$1, daySpan.$2, '').trim();
      if (sourceClock.isNotEmpty &&
          (fromClock == null ||
              !RegExp(
                r'^(?:(?:at|by)\s+)?(?:\d{1,2}(?::[0-5]\d)?\s*(?:[ap]\.?m\.?)?|noon|midnight)$',
              ).hasMatch(sourceClock))) {
        return unclear;
      }
      final narrowed = input.tasks.where((t) {
        if (match.selected != null
            ? t.id != match.selected!.id
            : !match.candidateIds.contains(t.id)) {
          return false;
        }
        if (fromDate.resolvedDay != null && t.day != fromDate.resolvedDay) {
          return false;
        }
        if (fromClock == null) return true;
        final tm = parseClockMinutes(t.time);
        if (tm == null) return false;
        final fm = fromClock.hour * 60 + fromClock.minute;
        return fromClock.explicitAmPm || fromClock.is24h
            ? tm == fm
            : tm % 720 == fm % 720;
      }).toList();
      if (narrowed.length != 1) return unclear;
      match = _TargetMatchResult(
        selected: narrowed.single,
        exactId: narrowed.single.id,
        exactCount: 1,
        scoreNum: 1,
        scoreDen: 1,
      );
    }
    if (match.selected != null) {
      final task = match.selected!;
      final parsedDate = _extractDate(dest, today);
      final parsedClock =
          _extractClock(dest) ??
          (RegExp(r'^(1[0-2]|0?[1-9])(?::[0-5]\d)?$').hasMatch(dest)
              ? _extractClock('at $dest')
              : null);
      String? resolvedDestTime;
      if (parsedClock != null &&
          (parsedClock.explicitAmPm || parsedClock.is24h)) {
        resolvedDestTime = formatMinutes(
          parsedClock.hour * 60 + parsedClock.minute,
        );
      } else if (parsedClock != null) {
        final effectiveDayStr = parsedDate.resolvedDay ?? task.day;
        final effectiveDay = effectiveDayStr == null
            ? null
            : CivilDate.parseStrict(effectiveDayStr);
        if (effectiveDay == today) {
          final upcoming = buildAmbiguousClockSuggestions(
            hour12: parsedClock.hour,
            minute: parsedClock.minute,
            today: today,
            nowMin: nowMin,
            fixedDay: today,
          );
          if (upcoming.length == 1) {
            resolvedDestTime = upcoming.single.time;
          }
        }
      }
      if (_namedDate.hasMatch(dest) ||
          parsedDate.dateOptions.isNotEmpty ||
          (parsedClock != null && resolvedDestTime == null) ||
          (parsedDate.resolvedDay == null && parsedClock == null) ||
          (parsedDate.resolvedDay == null && task.day == null)) {
        return const RouterDecision(
          route: RouterRouteKind.localRead,
          reason: 'UNCLEAR_MOVE',
          message: 'Which date and time should I use? Include AM or PM.',
        );
      }
      final setMap = <String, Object?>{};
      if (parsedDate.resolvedDay != null) {
        setMap['day'] = parsedDate.resolvedDay;
      }
      if (resolvedDestTime != null) {
        setMap['time'] = resolvedDestTime;
      }
      final isFuzzy = match.isFuzzy;
      return RouterDecision(
        route: RouterRouteKind.localProposal,
        reason: isFuzzy ? 'FUZZY_RESCHEDULE' : 'RESCHEDULE',
        message: 'Move "${task.title}" to the new time?',
        targetScoreNumerator: match.scoreNum,
        targetScoreDenominator: match.scoreDen,
        proposal: RouterProposal(
          action: 'reschedule',
          taskId: task.id,
          set: setMap,
          preservedReminder: task.reminder == RouterReminder.none
              ? null
              : task.reminder,
        ),
      );
    }
    return unclear;
  }

  // 7. Mark X done / complete X / I already bought X / I'm done buying X / finished X
  String? completeQuery;
  final markMatch = RegExp(
    r'^mark\s+(.+?)\s+(?:as\s+)?(?:done|complete|completed|finished)$',
    caseSensitive: false,
  ).firstMatch(shadow);
  if (markMatch != null) {
    completeQuery = markMatch.group(1)!.trim();
  } else {
    final compMatch = RegExp(
      r'^complete\s+(?:task\s+)?(.+)$',
      caseSensitive: false,
    ).firstMatch(shadow);
    if (compMatch != null) {
      completeQuery = compMatch.group(1)!.trim();
    } else {
      final doneWithMatch = RegExp(
        r"^(?:(?:i\s*(?:'?m|am)\s+|i\s+have\s+|i\s+just\s+)?(?:done(?:\s+with)?|finished(?:\s+with)?|completed))\s+(.+)$",
        caseSensitive: false,
      ).firstMatch(shadow);
      if (doneWithMatch != null) {
        completeQuery = doneWithMatch.group(1)!.trim();
      } else {
        final alreadyMatch = RegExp(
          r'^i\s+(?:already|just|have)\s+([a-z]+)\s+(.+)$',
          caseSensitive: false,
        ).firstMatch(shadow);
        if (alreadyMatch != null) {
          final rawVerb = alreadyMatch.group(1)!.toLowerCase();
          final baseVerb = routerCompletionInflections[rawVerb];
          if (baseVerb != null) {
            completeQuery = '$baseVerb ${alreadyMatch.group(2)!.trim()}';
          }
        }
      }
    }
  }
  if (completeQuery != null) {
    final match = _findTarget(completeQuery, input.tasks);
    if (match.selected != null) {
      final task = match.selected!;
      return RouterDecision(
        route: RouterRouteKind.localProposal,
        reason: 'COMPLETE',
        message: 'Mark "${task.title}" done?',
        proposal: RouterProposal(
          action: 'complete',
          taskId: task.id,
          set: const {'done': true},
        ),
      );
    }
    return _targetPickerOrNotFound(completeQuery, match);
  }

  return null;
}

class _TargetMatchResult {
  const _TargetMatchResult({
    this.selected,
    this.exactId,
    this.exactCount = 0,
    this.candidateIds = const [],
    this.isFuzzy = false,
    this.scoreNum,
    this.scoreDen,
  });

  final RouterTask? selected;
  final String? exactId;
  final int exactCount;
  final List<String> candidateIds;
  final bool isFuzzy;
  final int? scoreNum;
  final int? scoreDen;
}

const _matchStopWords = <String>{
  'to',
  'for',
  'my',
  'the',
  'a',
  'an',
  'of',
  'with',
  'some',
  'me',
  'from',
  'about',
  'this',
  'that',
};

const _gerundMap = <String, String>{
  'buying': 'buy',
  'calling': 'call',
  'cleaning': 'clean',
  'getting': 'get',
  'paying': 'pay',
  'printing': 'print',
  'studying': 'study',
  'sending': 'send',
  'submitting': 'submit',
  'booking': 'book',
  'making': 'make',
  'taking': 'take',
  'writing': 'write',
  'delivering': 'deliver',
  'collecting': 'collect',
  'shopping': 'shop',
  'fixing': 'fix',
  'washing': 'wash',
  'packing': 'pack',
  'checking': 'check',
  'watering': 'water',
  'ordering': 'order',
  'returning': 'return',
  'meeting': 'meet',
  'visiting': 'visit',
  'finishing': 'finish',
  'preparing': 'prepare',
  'renewing': 'renew',
  'bringing': 'bring',
  'picking': 'pick',
  'dropping': 'drop',
  'watching': 'watch',
  'reading': 'read',
  'texting': 'text',
  'emailing': 'email',
};

String _canonicalWord(String word) {
  final w = word.toLowerCase();
  return routerCompletionInflections[w] ?? _gerundMap[w] ?? w;
}

List<String> _canonicalCoreTokens(List<String> tokens) => [
  for (final t in tokens)
    if (!_matchStopWords.contains(t)) _canonicalWord(t),
];

_TargetMatchResult _findTarget(
  String rawQuery,
  List<RouterTask> tasks, {
  bool allowFuzzy = true,
}) {
  final qNorm = normalizeMatchText(rawQuery);
  final qTokens = qNorm.split(' ').where((w) => w.isNotEmpty).toList();
  if (qTokens.isEmpty) return const _TargetMatchResult();
  final qCanon = _canonicalCoreTokens(qTokens);

  final exactMatches = <RouterTask>[];
  final containMatches = <RouterTask>[];

  for (final t in tasks) {
    final tNorm = normalizeMatchText(t.title);
    if (tNorm == qNorm) {
      exactMatches.add(t);
      continue;
    }
    final tTokens = tNorm.split(' ').where((w) => w.isNotEmpty).toList();
    final rawContains = _tokensContainInOrder(tTokens, qTokens);
    final tCanon = _canonicalCoreTokens(tTokens);
    final canonContains =
        allowFuzzy &&
        qCanon.isNotEmpty &&
        _tokensContainInOrder(tCanon, qCanon);
    if (rawContains || canonContains) {
      if (qCanon.length == 1 &&
          qTokens.length == 1 &&
          graphemeUnits(qTokens.first).length < 3) {
        continue;
      }
      containMatches.add(t);
    }
  }

  if (exactMatches.length == 1) {
    final t = exactMatches.first;
    return _TargetMatchResult(
      selected: t,
      exactId: t.id,
      exactCount: 1,
      scoreNum: 1,
      scoreDen: 1,
    );
  }
  if (exactMatches.length > 1) {
    return _TargetMatchResult(
      exactCount: exactMatches.length,
      candidateIds: [for (final t in exactMatches) t.id],
    );
  }
  if (containMatches.length == 1) {
    final t = containMatches.first;
    return _TargetMatchResult(
      selected: allowFuzzy ? t : null,
      candidateIds: [t.id],
      scoreNum: 94,
      scoreDen: 100,
    );
  }
  if (containMatches.length > 1) {
    return _TargetMatchResult(
      candidateIds: [for (final t in containMatches) t.id],
    );
  }
  if (!allowFuzzy) return const _TargetMatchResult();

  // Canonical stop-word-insensitive token overlap (e.g., "buying flowers to my girlfriend"
  // vs "Buy flowers for girlfriend").
  if (qCanon.length >= 2) {
    final qSet = qCanon.toSet();
    final overlapScored = <({RouterTask task, double score})>[];
    for (final t in tasks) {
      final tNorm = normalizeMatchText(t.title);
      final tSet = _canonicalCoreTokens(
        tNorm.split(' ').where((w) => w.isNotEmpty).toList(),
      ).toSet();
      final shared = qSet.intersection(tSet).length;
      if (shared == 0) continue;
      final score = shared / qSet.length;
      if (score >= 0.67) {
        overlapScored.add((task: t, score: score));
      }
    }
    if (overlapScored.isNotEmpty) {
      overlapScored.sort((a, b) => b.score.compareTo(a.score));
      final best = overlapScored.first;
      final runnerUp = overlapScored.length > 1 ? overlapScored[1].score : 0.0;
      if (overlapScored.length == 1 || (best.score - runnerUp) >= 0.10) {
        return _TargetMatchResult(
          selected: best.task,
          scoreNum: (best.score * 100).round(),
          scoreDen: 100,
        );
      }
      return _TargetMatchResult(
        candidateIds: [for (final s in overlapScored.take(5)) s.task.id],
      );
    }
  }

  // Bounded grapheme Levenshtein fallback (lengths 5..64, same first grapheme, script & numbers).
  final qG = graphemeUnits(qNorm);
  if (qG.length < 5 || qG.length > 64) return const _TargetMatchResult();
  final qScript = scriptFamily(qNorm);
  final qNums = extractNumberSignature(qNorm);

  final scored = <({RouterTask task, double score, int num, int den})>[];
  for (final t in tasks) {
    final tNorm = normalizeMatchText(t.title);
    final tG = graphemeUnits(tNorm);
    if (tG.length < 5 || tG.length > 64) continue;
    if (scriptFamily(tNorm) != qScript) continue;
    if (tG.first != qG.first) continue;
    if (extractNumberSignature(tNorm) != qNums) continue;
    final dist = boundedLevenshtein(qG, tG, maxEdits: 2);
    if (dist > 2) continue;
    final den = qG.length > tG.length ? qG.length : tG.length;
    final num = den - dist;
    final s = num / den;
    if (s >= 0.70) {
      scored.add((task: t, score: s, num: num, den: den));
    }
  }
  if (scored.isEmpty) return const _TargetMatchResult();
  scored.sort((a, b) => b.score.compareTo(a.score));
  final best = scored.first;
  final runnerUp = scored.length > 1 ? scored[1].score : 0.0;
  if (best.score >= 0.88 && (best.score - runnerUp) >= 0.10) {
    return _TargetMatchResult(
      selected: best.task,
      isFuzzy: true,
      scoreNum: best.num,
      scoreDen: best.den,
    );
  }
  return _TargetMatchResult(
    candidateIds: [for (final s in scored.take(5)) s.task.id],
  );
}

bool _tokensContainInOrder(List<String> haystack, List<String> needle) {
  var h = 0;
  for (final n in needle) {
    var found = false;
    while (h < haystack.length) {
      if (haystack[h] == n) {
        h++;
        found = true;
        break;
      }
      h++;
    }
    if (!found) return false;
  }
  return true;
}

RouterDecision _targetPickerOrNotFound(String query, _TargetMatchResult match) {
  if (match.candidateIds.isNotEmpty) {
    return RouterDecision(
      route: RouterRouteKind.localRead,
      reason: 'CHOOSE_TARGET',
      message: 'Which task did you mean for "$query"?',
      candidateIds: match.candidateIds,
      requiresTarget: true,
    );
  }
  return RouterDecision(
    route: RouterRouteKind.localRead,
    reason: 'NO_MATCH',
    message: 'I could not find a task matching "$query".',
    requiresTarget: true,
  );
}

// ---------------------------------------------------------------------------
// Local Draft Builder (Single Task + Smart Chips + Conflict / Quiet Hours)
// ---------------------------------------------------------------------------

class _ParsedDate {
  const _ParsedDate({
    this.resolvedDay,
    this.dateOptions = const [],
    this.matchedSpan,
  });
  final String? resolvedDay;
  final List<String> dateOptions;
  final (int start, int end)? matchedSpan;
}

class _ParsedClock {
  const _ParsedClock({
    required this.hour,
    required this.minute,
    required this.explicitAmPm,
    required this.is24h,
    required this.matchedSpan,
  });
  final int hour;
  final int minute;
  final bool explicitAmPm;
  final bool is24h;
  final (int start, int end) matchedSpan;
}

const _months = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];
final _namedDate = RegExp(
  r'\b(' +
      _months.join('|') +
      r')\s+(\d{1,2})(?:st|nd|rd|th)?\b(?:,?\s+(\d{4})\b)?',
);

bool _hasInvalidDate(String lower) {
  for (final iso in RegExp(r'\b\d{4}-\d{2}-\d{2}\b').allMatches(lower)) {
    if (CivilDate.parseStrict(iso[0]!) == null) return true;
  }
  for (final match in _namedDate.allMatches(lower)) {
    // With no year, allow February 29 for clarification in a leap year.
    final year = match[3] ?? '2000';
    final month = (_months.indexOf(match[1]!) + 1).toString().padLeft(2, '0');
    final day = match[2]!.padLeft(2, '0');
    if (CivilDate.parseStrict('$year-$month-$day') == null) return true;
  }
  return false;
}

_ParsedDate _extractDate(String lower, CivilDate today) {
  final newYear = RegExp(r'\b(?:on\s+)?(?:the\s+)?first day of the new year\b')
      .firstMatch(lower);
  if (newYear != null) {
    return _ParsedDate(
      resolvedDay: '${today.year + 1}-01-01',
      matchedSpan: (newYear.start, newYear.end),
    );
  }
  final iso = RegExp(r'\b(?:on\s+|by\s+)?(\d{4}-\d{2}-\d{2})\b')
      .firstMatch(lower);
  if (iso != null && CivilDate.parseStrict(iso.group(1)!) != null) {
    return _ParsedDate(
      resolvedDay: iso.group(1),
      matchedSpan: (iso.start, iso.end),
    );
  }
  final gujarati = RegExp(r'આવતી\s+કાલે').firstMatch(lower);
  if (gujarati != null) {
    return _ParsedDate(
      resolvedDay: today.addDays(1).toIso(),
      matchedSpan: (gujarati.start, gujarati.end),
    );
  }
  // Protected complement: "ask Rahul about tomorrow" must NOT extract tomorrow!
  if (RegExp(r'\babout\s+(today|tomorrow|tonight)\b').hasMatch(lower)) {
    return const _ParsedDate();
  }

  final dayAfter = RegExp(r'\bday\s+after\s+tomorrow\b').firstMatch(lower);
  if (dayAfter != null) {
    return _ParsedDate(
      resolvedDay: today.addDays(2).toIso(),
      matchedSpan: (dayAfter.start, dayAfter.end),
    );
  }

  final nextWd = RegExp(
    r'\bnext\s+(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun)\b',
  ).firstMatch(lower);
  if (nextWd != null) {
    final wd = routerWeekdays[nextWd.group(1)!]!;
    return _ParsedDate(
      dateOptions: nextWeekdayPair(today, wd),
      matchedSpan: (nextWd.start, nextWd.end),
    );
  }

  final thisWd = RegExp(
    r'\b(?:this|by|on)\s+(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun)\b',
  ).firstMatch(lower);
  if (thisWd != null) {
    final wd = routerWeekdays[thisWd.group(1)!]!;
    return _ParsedDate(
      resolvedDay: thisWeekday(today, wd).toIso(),
      matchedSpan: (thisWd.start, thisWd.end),
    );
  }

  // Check multilingual today / tomorrow / kal words using Unicode-aware boundaries.
  final wordPat = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
  for (final m in wordPat.allMatches(lower)) {
    final w = m.group(0)!;
    if (routerTodayWords.contains(w)) {
      return _ParsedDate(
        resolvedDay: today.toIso(),
        matchedSpan: (m.start, m.end),
      );
    }
    if (routerTomorrowWords.contains(w) || routerKalWords.contains(w)) {
      return _ParsedDate(
        resolvedDay: today.addDays(1).toIso(),
        matchedSpan: (m.start, m.end),
      );
    }
  }

  return const _ParsedDate();
}

_ParsedClock? _extractClock(String lower) {
  final named = RegExp(r'\b(?:at\s+|by\s+)?(noon|midnight)\b')
      .firstMatch(lower);
  if (named != null) {
    return _ParsedClock(
      hour: named.group(1) == 'noon' ? 12 : 0,
      minute: 0,
      explicitAmPm: true,
      is24h: false,
      matchedSpan: (named.start, named.end),
    );
  }
  // Match whole inflected clock words. Concatenating a suffix to the
  // dictionary form is incorrect for words such as Malayalam ഒൻപതിന്.
  final spoken = RegExp(
    r'(?<![\p{L}\p{M}])(?:(এক|দুই|তিন|চার|পাঁচ|ছয়|ছয়|সাত|আট|নয়|নয়|দশ|এগারো|বারো)টা(?:য়|য়)?|(ഒന്നിന്|രണ്ടിന്|മൂന്നിന്|നാലിന്|അഞ്ചിന്|ആറിന്|ഏഴിന്|എട്ടിന്|ഒൻപതിന്|ഒമ്പതിന്|പത്തിന്|പതിനൊന്നിന്|പന്ത്രണ്ടിന്)|(ಒಂದು|ಎರಡು|ಮೂರು|ನಾಲ್ಕು|ಐದು|ಆರು|ಏಳು|ಎಂಟು|ಒಂಬತ್ತು|ಹತ್ತು|ಹನ್ನೊಂದು|ಹನ್ನೆರಡು)\s+ಗಂಟೆಗೆ)(?![\p{L}\p{M}])',
    unicode: true,
  ).firstMatch(lower);
  if (spoken != null) {
    const hours = {
      'ഒന്നിന്': 1,
      'രണ്ടിന്': 2,
      'മൂന്നിന്': 3,
      'നാലിന്': 4,
      'അഞ്ചിന്': 5,
      'ആറിന്': 6,
      'ഏഴിന്': 7,
      'എട്ടിന്': 8,
      'ഒൻപതിന്': 9,
      'ഒമ്പതിന്': 9,
      'പത്തിന്': 10,
      'പതിനൊന്നിന്': 11,
      'പന്ത്രണ്ടിന്': 12,
      'ಒಂದು': 1,
      'ಎರಡು': 2,
      'ಮೂರು': 3,
      'ನಾಲ್ಕು': 4,
      'ಐದು': 5,
      'ಆರು': 6,
      'ಏಳು': 7,
      'ಎಂಟು': 8,
      'ಒಂಬತ್ತು': 9,
      'ಹತ್ತು': 10,
      'ಹನ್ನೊಂದು': 11,
      'ಹನ್ನೆರಡು': 12,
      'এক': 1,
      'দুই': 2,
      'তিন': 3,
      'চার': 4,
      'পাঁচ': 5,
      'ছয়': 6,
      'ছয়': 6,
      'সাত': 7,
      'আট': 8,
      'নয়': 9,
      'নয়': 9,
      'দশ': 10,
      'এগারো': 11,
      'বারো': 12,
    };
    return _ParsedClock(
      hour: hours[spoken[1] ?? spoken[2] ?? spoken[3]]!,
      minute: 0,
      explicitAmPm: false,
      is24h: false,
      matchedSpan: (spoken.start, spoken.end),
    );
  }
  // 1. Explicit 12h with AM/PM: "at 8 pm", "9 AM", "1:10 p.m."
  final mAmPm = RegExp(
    r'(?:\b(?:at|by)\s+)?\b(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)\b',
    caseSensitive: false,
  ).firstMatch(lower);
  if (mAmPm != null) {
    var h = int.parse(mAmPm.group(1)!);
    final min = mAmPm.group(2) == null ? 0 : int.parse(mAmPm.group(2)!);
    final isPm = mAmPm.group(3)!.startsWith('p');
    if (h >= 1 && h <= 12 && min >= 0 && min <= 59) {
      if (isPm && h != 12) h += 12;
      if (!isPm && h == 12) h = 0;
      return _ParsedClock(
        hour: h,
        minute: min,
        explicitAmPm: true,
        is24h: false,
        matchedSpan: (mAmPm.start, mAmPm.end),
      );
    }
  }

  // 2. Explicit 24h (`18:30`, `09:00`) with leading zero or hour 13..23.
  final m24 = RegExp(r'(?:\b(?:at|by)\s+)?\b(\d{2}):(\d{2})\b')
      .firstMatch(lower);
  if (m24 != null) {
    final h = int.parse(m24.group(1)!);
    final min = int.parse(m24.group(2)!);
    if (h >= 0 && h <= 23 && min >= 0 && min <= 59) {
      return _ParsedClock(
        hour: h,
        minute: min,
        explicitAmPm: false,
        is24h: true,
        matchedSpan: (m24.start, m24.end),
      );
    }
  }

  // 3. Indic clock particle: "8 baje", "৮টায়" (digits already folded to ASCII).
  final mParticle = RegExp(
    r'(\d{1,2})(?::(\d{2}))?\s*(baje|बजे|بجے|টায়|টায়|টা|tay|ta|மணிக்கு|గంటలకు|वाजता|વાગ્યે)(?![\p{L}\p{M}])',
    unicode: true,
  ).firstMatch(lower);
  if (mParticle != null) {
    final h = int.parse(mParticle.group(1)!);
    final min = mParticle.group(2) == null ? 0 : int.parse(mParticle.group(2)!);
    if (h >= 1 && h <= 12 && min >= 0 && min <= 59) {
      return _ParsedClock(
        hour: h,
        minute: min,
        explicitAmPm: false,
        is24h: false,
        matchedSpan: (mParticle.start, mParticle.end),
      );
    }
  }

  // 4. Bare clock after "at" / "by" or standalone `8:30`
  final mBare = RegExp(
    r'(?:\b(?:at|by)\s+)?\b(\d{1,2}):(\d{2})\b|\b(?:at|by)\s+(\d{1,2})\b',
  ).firstMatch(lower);
  if (mBare != null) {
    final h = int.parse(mBare.group(1) ?? mBare.group(3)!);
    final min = mBare.group(2) == null ? 0 : int.parse(mBare.group(2)!);
    if (h >= 1 && h <= 12 && min >= 0 && min <= 59) {
      return _ParsedClock(
        hour: h,
        minute: min,
        explicitAmPm: false,
        is24h: false,
        matchedSpan: (mBare.start, mBare.end),
      );
    }
  }

  return null;
}

({DaypartSpec spec, (int start, int end) span})? _extractDaypart(String lower) {
  // Protected noun phrases ("watch the evening news") must NOT trigger a daypart!
  for (final phrase in routerProtectedNounDayparts) {
    if (lower.contains(phrase)) return null;
  }

  final mInThe = RegExp(
    r'\b(?:in\s+the\s+|this\s+)?(morning|afternoon|evening|night|tonight|eod)\b',
  ).firstMatch(lower);
  if (mInThe != null) {
    final key = routerDayparts[mInThe.group(1)!];
    if (key != null) {
      return (spec: daypartSpecs[key]!, span: (mInThe.start, mInThe.end));
    }
  }

  final wordPat = RegExp(r'[\p{L}\p{M}]+', unicode: true);
  for (final m in wordPat.allMatches(lower)) {
    final key = routerDayparts[m.group(0)!];
    if (key != null) {
      return (spec: daypartSpecs[key]!, span: (m.start, m.end));
    }
  }
  return null;
}

// A coordinated sentence can share a day, but never silently share an hour.
RouterDecision? _timedBengaliDrafts(String text, CivilDate today) {
  if (!text.contains('আর') ||
      RegExp(r'[?]|না\s|মুছে|বাদ|অ্যালার্ম|রিমাইন্ডার').hasMatch(text)) {
    return null;
  }
  final parts = text.split(RegExp(r'[।.,]?\s+আর\s+'));
  if (parts.length != 2 || !parts.every((p) => p.contains('হবে'))) return null;
  final batch = <({RouterDraftValues draft, List<String> timeOptions})>[];
  String? day;
  for (final part in parts) {
    final date = _extractDate(part, today);
    day = date.resolvedDay ?? day;
    final clock = _extractClock(part);
    if (clock == null || day == null || clock.hour > 12 || clock.is24h) {
      return null;
    }
    final period = _extractDaypart(part);
    final title = _cleanDraftTitle(part, [
      if (date.matchedSpan != null) date.matchedSpan!,
      clock.matchedSpan,
      if (period != null) period.span,
    ]).replaceFirst(RegExp(r'\s+করতে হবে[।.]?$|\s+দিতে হবে[।.]?$'), '');
    if (title.trim().isEmpty) return null;
    final options = <String>[];
    for (final half in [0, 12]) {
      final minutes = (clock.hour % 12 + half) * 60 + clock.minute;
      if (period == null ||
          (minutes >= period.spec.startMin && minutes < period.spec.endMin)) {
        options.add(formatMinutes(minutes));
      }
    }
    if (options.isEmpty) return null;
    batch.add((
      draft: RouterDraftValues(
        title: title,
        day: day,
        time: options.length == 1 ? options.single : null,
      ),
      timeOptions: options.length > 1 ? options : const <String>[],
    ));
  }
  return RouterDecision(
    route: RouterRouteKind.localDraft,
    reason: 'TIMED_BATCH',
    batch: batch,
    message: 'Review both drafts before saving.',
  );
}

RouterDecision _buildLocalDraft(
  RouterInput input,
  String shadow,
  String lower,
  CivilDate today,
  int nowMin,
) {
  // Reminder intent.
  var reminder = RouterReminder.none;
  final negative = negativeReminder.firstMatch(lower);
  if (negative != null) {
    reminder = RouterReminder.none;
  } else if (RegExp(r'\b(alarm|wake\s+me)\b').hasMatch(lower)) {
    reminder = RouterReminder.alarm;
  } else if (RegExp(
    r'\b(remind\s+me\s+to|notify\s+me|don\x27?t\s+forget\s+to)\b',
  ).hasMatch(lower)) {
    reminder = RouterReminder.notification;
  }

  if (_namedDate.hasMatch(lower) ||
      (RegExp(r'ಗಂಟೆ|മണിക്ക്|గంటలకు').hasMatch(lower) &&
          _extractClock(lower) == null)) {
    return _escalateOrFallback(
      input,
      RouterAiOperation.extract,
      'COMPLEX_DATE',
      'Please check the date and time before saving.',
    );
  }
  final relative = RegExp(r'\bin\s+(\d{1,3})\s+(minutes?|mins?|hours?|hrs?)\b')
      .firstMatch(lower);
  final parsedDate = _extractDate(lower, today);
  final parsedClock = _extractClock(lower);
  final daypart = _extractDaypart(lower);

  // Subtract recognized temporal spans & command wrappers to clean the title cleanly.
  final spans = <(int, int)>[
    if (negative != null) (negative.start, negative.end),
    if (relative != null) (relative.start, relative.end),
    if (parsedDate.matchedSpan != null) parsedDate.matchedSpan!,
    if (parsedClock != null) parsedClock.matchedSpan,
    if (daypart != null) daypart.span,
  ];
  final title = _cleanDraftTitle(shadow, spans).replaceFirst(
    RegExp(r'\s+and remind me with an alarm[.!]?$', caseSensitive: false),
    '',
  );

  var resolvedDay = parsedDate.resolvedDay;
  String? resolvedTime;
  var suggestions = <RouterSuggestion>[];
  final dateOptions = parsedDate.dateOptions;
  final chipConflicts = <String, List<String>>{};
  var reason = 'ONE_TASK';

  if (relative != null) {
    final delta =
        int.parse(relative.group(1)!) *
        (relative.group(2)!.startsWith('h') ? 60 : 1);
    if (delta == 0 ||
        parsedClock != null ||
        parsedDate.resolvedDay != null ||
        daypart != null) {
      return _escalateOrFallback(
        input,
        RouterAiOperation.extract,
        'COMPLEX_DATE',
        'Please check the date and time.',
      );
    }
    resolvedDay = today.addDays((nowMin + delta) ~/ 1440).toIso();
    resolvedTime = formatMinutes(nowMin + delta);
  } else if (parsedClock != null &&
      (parsedClock.explicitAmPm || parsedClock.is24h)) {
    resolvedTime = formatMinutes(parsedClock.hour * 60 + parsedClock.minute);
  } else if (parsedClock != null && daypart != null) {
    // Intersect 1..12 clock with explicit daypart (e.g., "subah 8 baje" -> 08:00!).
    final hAm = parsedClock.hour == 12 ? 0 : parsedClock.hour;
    final hPm = parsedClock.hour == 12 ? 12 : parsedClock.hour + 12;
    final mAm = hAm * 60 + parsedClock.minute;
    final mPm = hPm * 60 + parsedClock.minute;
    final amOk = mAm >= daypart.spec.startMin && mAm < daypart.spec.endMin;
    final pmOk = mPm >= daypart.spec.startMin && mPm < daypart.spec.endMin;
    if (amOk && !pmOk) {
      resolvedTime = formatMinutes(mAm);
    } else if (pmOk && !amOk) {
      resolvedTime = formatMinutes(mPm);
    }
  }

  var autoResolvedFromPastHalf = false;
  if (resolvedTime == null && parsedClock != null) {
    // Ambiguous 1..12 time without daypart -> suggest future chronological halves.
    final fixedDay = resolvedDay == null
        ? null
        : CivilDate.parseStrict(resolvedDay);
    suggestions = buildAmbiguousClockSuggestions(
      hour12: parsedClock.hour,
      minute: parsedClock.minute,
      today: today,
      nowMin: nowMin,
      fixedDay: fixedDay,
    );
    // If the user explicitly said "today" and only ONE half (e.g. 8:00 PM) is
    // still in the future while 8:00 AM has passed, pre-select the upcoming time
    // for review instead of forcing a past AM slot.
    if (fixedDay == today && suggestions.length == 1) {
      resolvedTime = suggestions.single.time;
      suggestions = const [];
      autoResolvedFromPastHalf = true;
    } else {
      reason = 'AMBIGUOUS_TIME';
    }
  } else if (resolvedTime == null && daypart != null) {
    reason = 'DAYPART';
    final targetDay = resolvedDay == null
        ? today
        : (CivilDate.parseStrict(resolvedDay) ?? today);
    if (daypart.spec.bindsToday && resolvedDay == null) {
      resolvedDay = today.toIso();
    }
    suggestions = buildDaypartSuggestions(
      spec: daypart.spec,
      targetDay: targetDay,
      today: today,
      nowMin: nowMin,
    );
    for (final s in suggestions) {
      final col = findCollisions(
        targetDay: CivilDate.parseStrict(s.day)!,
        targetMin: parseClockMinutes(s.time)!,
        tasks: input.tasks,
        nearbyGapMinutes: input.policy.nearbyGapMinutes,
      );
      if (col.exactIds.isNotEmpty) {
        chipConflicts[s.time] = col.exactIds;
      }
    }
  } else if (dateOptions.isNotEmpty && resolvedDay == null) {
    reason = 'CHOOSE_DATE';
  }

  final draft = RouterDraftValues(
    title: title,
    day: resolvedDay,
    time: resolvedTime,
    reminder: reminder,
  );

  final blockers = _validateDraftBlockers(draft, input, today, nowMin);
  if (reason == 'AMBIGUOUS_TIME' &&
      suggestions.isEmpty &&
      resolvedDay == today.toIso()) {
    blockers.add('PAST_TIME');
  }
  var exactIds = const <String>[];
  var nearbyIds = const <String>[];
  if (resolvedDay != null &&
      resolvedTime != null &&
      !blockers.contains('PAST_TIME')) {
    final col = findCollisions(
      targetDay: CivilDate.parseStrict(resolvedDay)!,
      targetMin: parseClockMinutes(resolvedTime)!,
      tasks: input.tasks,
      nearbyGapMinutes: input.policy.nearbyGapMinutes,
    );
    exactIds = col.exactIds;
    nearbyIds = col.nearbyIds;
    if (exactIds.isNotEmpty) blockers.add('ACK_EXACT');
  }

  if (blockers.contains('PAST_TIME')) {
    reason = 'PAST_TIME';
  } else if (blockers.contains('NEED_TIME') && reason == 'ONE_TASK') {
    reason = 'NEED_TIME';
  }

  String format12h(String hhmm) {
    final m = parseClockMinutes(hhmm) ?? 0;
    final h24 = m ~/ 60;
    final min = m % 60;
    final suffix = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:${min.toString().padLeft(2, '0')} $suffix';
  }

  final message = switch (reason) {
    'DAYPART' => 'Pick a time for "$title".',
    'AMBIGUOUS_TIME' => 'Which time did you mean for "$title"?',
    'CHOOSE_DATE' => 'Which date did you mean for "$title"?',
    'PAST_TIME' =>
      'That time has already passed today. Pick a new time or date.',
    'NEED_TIME' => 'Pick a time for the reminder, or remove the reminder.',
    _ =>
      exactIds.isNotEmpty
          ? 'Draft ready — another task starts at the same time.'
          : autoResolvedFromPastHalf && resolvedTime != null
          ? 'Morning time has passed today, so I set ${format12h(resolvedTime)} for review.'
          : 'Draft ready for review.',
  };

  return RouterDecision(
    route: RouterRouteKind.localDraft,
    reason: reason,
    message: message,
    draft: draft,
    suggestions: suggestions,
    dateOptions: dateOptions,
    chipConflicts: chipConflicts,
    exactIds: exactIds,
    nearbyIds: nearbyIds,
    blockers: blockers,
  );
}

List<String> _validateDraftBlockers(
  RouterDraftValues draft,
  RouterInput input,
  CivilDate today,
  int nowMin,
) {
  final blockers = <String>[];
  final d = draft.day == null ? null : CivilDate.parseStrict(draft.day!);
  final m = parseClockMinutes(draft.time);

  if (d != null && m != null) {
    final cmp = d.compareTo(today);
    if (cmp < 0 || (cmp == 0 && m < nowMin)) {
      blockers.add('PAST_TIME');
    }
  }
  if (draft.reminder != RouterReminder.none) {
    if (d == null) blockers.add('NEED_DATE');
    if (m == null) {
      blockers.add('NEED_TIME');
    } else if (isInQuietHours(m, input.quietHours)) {
      blockers.add('QUIET_HOURS');
    }
  }
  return blockers;
}

String _cleanDraftTitle(String shadow, List<(int, int)> removeSpans) {
  // Mask out recognized temporal spans in descending order so offsets stay valid.
  final sorted = [...removeSpans]..sort((a, b) => b.$1.compareTo(a.$1));
  var s = shadow;
  for (final (start, end) in sorted) {
    if (start >= 0 && end <= s.length && start < end) {
      s = '${s.substring(0, start)} ${s.substring(end)}';
    }
  }

  // Strip leading outer fillers and one command wrapper.
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceFirst(
    RegExp(
      r'^(?:(?:uh|um|well|er|hmm|please|pls)[,\s]+)+',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceFirst(
    RegExp(
      r'^(?:can\s+you\s+)?(?:remind\s+me\s+to|notify\s+me\s+to|don\x27?t\s+forget\s+to|add\s+a\s+task\s+to|add\s+a\s+task|add|i\s+need\s+to|i\s+want\s+to|i\s+have\s+to|need\s+to|want\s+to|have\s+to)\s+',
      caseSensitive: false,
    ),
    '',
  );
  // Strip Hinglish/Banglish trailing particle `hai` and stray `ko`/`on`/`at`/`in the`.
  s = s.replaceAll(RegExp(r'\b(ko|in\s+the)\b', caseSensitive: false), ' ');
  s = s.replaceFirst(RegExp(r'\s+hai$', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceFirst(RegExp(r'^[,;:.!\-\s]+'), '');
  s = s.replaceFirst(RegExp(r'[,;:.!\-\s]+$'), '');
  return capitalizeFirstAscii(s);
}
