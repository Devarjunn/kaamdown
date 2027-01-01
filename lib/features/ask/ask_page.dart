import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../app/navigation/wind_up_menu.dart';
import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/app_snackbar.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/writing_direction.dart';
import '../capture/voice_input.dart';
import '../mascot/mascot_widget.dart';
import '../settings/device_profile.dart';
import '../speech/local_tts.dart';
import '../speech/spoken_language_sheet.dart';
import '../speech/spoken_languages.dart';
import '../tasks/personal_tasks.dart';
import '../tasks/task_review.dart';
import 'ask_client.dart';
import 'router/intent_guard.dart';
import 'ask_models.dart';
import 'ask_widgets.dart';
import 'reply_review.dart';
import 'router/local_router.dart';
import 'router/router_calendar.dart';
import 'router/router_models.dart';

class _LiveTurn {
  const _LiveTurn({
    required this.user,
    required this.text,
    this.badge,
    this.retryWithPicoText,
  });
  final bool user;
  final String text;
  final String? badge;
  final String? retryWithPicoText;
}

/// Ask Kaamchor — Kaamdown V3 conversational personal assistant.
/// - On-device rule router replies as "Kaamchor" with a one-tap escape to "Pico" (AI).
/// - Cloud AI replies as "Pico" (the official mascot) via the Supabase Edge Function.
/// - Voice capture stays strictly on-device in the selected spoken language.
/// - Never claims anything is saved until the personal database write succeeds.
/// - Retains [preview] hook for synthetic widget tests and offline previews.
class AskPage extends StatefulWidget {
  const AskPage({
    this.isActive = true,
    this.nextTitle,
    this.nextTime,
    this.onAddTask,
    this.onVoice,
    this.client,
    this.tasks,
    this.currentTasks = const [],
    this.onTasksSaved,
    this.onTaskUpdated,
    this.onTaskDeleted,
    this.autoStartVoiceTrigger,
    this.preview,
    this.onConfirmPreview,
    this.onCancelPreview,
    this.onSelectClarification,
    this.onRetryPreview,
    super.key,
  });

  final bool isActive;
  final String? nextTitle;
  final String? nextTime;
  final VoidCallback? onAddTask;
  final VoidCallback? onVoice;
  final AskClient? client;
  final PersonalTasks? tasks;
  final List<PersonalTask> currentTasks;
  final ValueChanged<List<PersonalTask>>? onTasksSaved;
  final ValueChanged<PersonalTask>? onTaskUpdated;
  final ValueChanged<PersonalTask>? onTaskDeleted;
  final ValueListenable<int>? autoStartVoiceTrigger;

  /// Test-only / synthetic preview state. Left null in live mode.
  final AskPreviewState? preview;
  final VoidCallback? onConfirmPreview;
  final VoidCallback? onCancelPreview;
  final ValueChanged<String>? onSelectClarification;
  final VoidCallback? onRetryPreview;

  @override
  State<AskPage> createState() => _AskPageState();
}

class _AskPageState extends State<AskPage> {
  static const _noticeDuration = Duration(seconds: 3);

  final _composer = TextEditingController();
  final _turns = <_LiveTurn>[];
  final _tts = LocalTts();
  List<AiDraftTask> _drafts = const [];
  List<AiMemorySuggestion> _memorySuggestions = const [];
  AiAvailability? _availability;
  bool _sending = false;
  DateTime? _draftsAt;
  bool _savingBatch = false;
  String? _proposalVersion;
  DateTime? _availabilityAt;
  bool _enablingContext = false;
  int _lastVoiceTrigger = 0;
  String? _error;
  String? _lastSentText;
  RouterFocus? _focus;
  DateTime? _focusAt;
  RouterDecision? _pendingDecision;
  List<RouterSuggestion> _localSuggestions = const [];
  Map<String, List<String>> _localChipConflicts = const {};
  List<String> _localDateOptions = const [];
  List<String> _localBlockers = const [];
  bool _highlightedNotice = false;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _noticeController;
  int _noticeToken = 0;

  @override
  void initState() {
    super.initState();
    _lastVoiceTrigger = widget.autoStartVoiceTrigger?.value ?? 0;
    widget.autoStartVoiceTrigger?.addListener(_onVoiceTrigger);
    if (widget.client != null && widget.preview == null) {
      unawaited(_loadAvailability());
    }
  }

  void _onVoiceTrigger() {
    final trigger = widget.autoStartVoiceTrigger;
    if (trigger == null || trigger.value == _lastVoiceTrigger) return;
    _lastVoiceTrigger = trigger.value;
    if (!mounted) return;
    unawaited(_startLocalVoice(autoSend: true));
  }

  Future<void> _enableContextConsent() async {
    if (_enablingContext) return;
    final profile = ProfileScope.of(context);
    setState(() {
      _enablingContext = true;
      _error = null;
    });
    if (profile != null) {
      if (profile.ready) {
        profile.change(() => profile.aiContextConsent = true);
      } else {
        profile.aiContextConsent = true;
      }
    }
    try {
      final client = widget.client;
      if (client != null) {
        await client.syncPreferences(
          true,
          profile?.aiSummaryConsent ?? false,
          profile?.aiFallbackConsent ?? false,
          profile?.eveningCheckIn ?? false,
        );
      }
      if (!mounted) return;
      showKaamdownSnackBar(
        context,
        message: 'Ask can now read your personal tasks.',
        duration: _noticeDuration,
      );
    } catch (_) {
      if (!mounted) return;
      showKaamdownSnackBar(
        context,
        message: 'Enabled on this device. Will sync when you send.',
        duration: _noticeDuration,
      );
    } finally {
      if (mounted) setState(() => _enablingContext = false);
    }
  }

  List<Map<String, dynamic>> _prioritizedTaskRefs(
    String today, {
    Map<String, PersonalTask>? refToTask,
  }) {
    int rank(PersonalTask t) {
      if (t.done) return 4;
      final day = t.day;
      if (day == null) return 3;
      final cmp = day.compareTo(today);
      if (cmp < 0) return 0; // overdue first
      if (cmp == 0) return 1; // due today
      return 2; // upcoming
    }

    final sorted = List<PersonalTask>.of(widget.currentTasks)
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        final da = a.day ?? '9999-99-99';
        final db = b.day ?? '9999-99-99';
        return da.compareTo(db);
      });

    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < sorted.length && i < 20; i++) {
      final ref = 't${i + 1}';
      refToTask?[ref] = sorted[i];
      out.add({
        'ref': ref,
        'title': sorted[i].title,
        'due_date': sorted[i].day,
        'due_time': sorted[i].time == null
            ? null
            : '${sorted[i].time!.hour.toString().padLeft(2, '0')}:${sorted[i].time!.minute.toString().padLeft(2, '0')}',
        'done': sorted[i].done,
      });
    }
    return out;
  }

  Future<void> _loadAvailability() async {
    try {
      final status = await widget.client!.fetchAvailability();
      if (mounted) {
        setState(() {
          _availability = status;
          _availabilityAt = DateTime.now();
        });
      }
    } catch (_) {
      // Service status stays hidden gracefully until reachable.
    }
  }

  void _dismissAskNotice({
    bool resetHighlight = true,
    bool deferClose = false,
  }) {
    _noticeToken++;
    closeKaamdownSnackBar(_noticeController, defer: deferClose);
    _noticeController = null;
    if (resetHighlight && mounted && _highlightedNotice) {
      setState(() => _highlightedNotice = false);
    }
  }

  void _explainV3Notice() {
    _dismissAskNotice(resetHighlight: false);
    final token = _noticeToken;
    if (!_highlightedNotice) {
      setState(() => _highlightedNotice = true);
    }
    final controller = showKaamdownSnackBar(
      context,
      message: 'AI service is not connected yet. Use Add task instead.',
      duration: _noticeDuration,
      actionLabel: widget.onAddTask == null ? null : 'Add task',
      onAction: widget.onAddTask == null
          ? null
          : () {
              _dismissAskNotice();
              widget.onAddTask?.call();
            },
    );
    if (controller == null) return;
    _noticeController = controller;
    controller.closed.then((_) {
      if (!mounted || token != _noticeToken) return;
      _noticeController = null;
      if (_highlightedNotice) {
        setState(() => _highlightedNotice = false);
      }
    });
  }

  List<RouterTask> _routerTasks(DeviceProfile? profile) => [
    for (final t in widget.currentTasks)
      RouterTask(
        id: t.id,
        title: t.title,
        notes: t.notes ?? '',
        day: t.day,
        time: t.time == null
            ? null
            : '${t.time!.hour.toString().padLeft(2, '0')}:${t.time!.minute.toString().padLeft(2, '0')}',
        done: t.done,
        completedDay: t.completedAt == null
            ? null
            : calendarDay(t.completedAt!.toLocal()),
        reminder: switch (profile?.configFor(t.id)?.mode) {
          ReminderAlertType.alarm => RouterReminder.alarm,
          ReminderAlertType.notification => RouterReminder.notification,
          null => RouterReminder.none,
        },
      ),
  ];

  RouterFocus? _currentFocusSnapshot() {
    final f = _focus;
    final at = _focusAt;
    if (f == null || at == null) return null;
    final age = DateTime.now().difference(at).inSeconds;
    return RouterFocus(
      kind: f.kind,
      ageSeconds: age < 0 ? 0 : age,
      conversation: f.conversation,
      cardId: f.cardId,
      revision: f.revision,
      taskId: f.taskId,
      rowRevision: f.rowRevision,
      action: f.action,
      draftValues: f.draftValues,
      pickerIds: f.pickerIds,
    );
  }

  void _setDraftFocus(AiDraftTask draft) {
    final day = _resolveDay(draft.dateExpression);
    _focusAt = DateTime.now();
    _focus = RouterFocus(
      kind: RouterFocusKind.draft,
      ageSeconds: 0,
      conversation: 'ask1',
      cardId: draft.draftId.isEmpty ? 'local-1' : draft.draftId,
      revision: (_focus?.revision ?? 0) + 1,
      draftValues: RouterDraftValues(
        title: draft.title,
        notes: draft.notes ?? '',
        day: day,
        time: draft.time,
        reminder: RouterReminder.parse(draft.reminderType),
      ),
    );
  }

  Future<void> _send(
    String raw, {
    String intent = 'assistant',
    RouterOverride override = RouterOverride.auto,
  }) async {
    final text = raw.trim();
    if (text.isEmpty || _sending || _savingBatch) return;
    if (widget.client == null) {
      _explainV3Notice();
      return;
    }
    FocusScope.of(context).unfocus();
    final profile = ProfileScope.of(context);
    final now = DateTime.now();
    final localDate = calendarDay(now);
    final localTime =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final spokenLocale = profile?.spokenLocale ?? 'en-IN';
    final quietHours = profile == null || !profile.quietHoursEnabled
        ? const RouterQuietHours(start: '00:00', end: '00:00')
        : RouterQuietHours(
            start: formatMinutes(profile.start),
            end: formatMinutes(profile.end),
          );

    final language = profile?.language ?? 'English';
    if (override == RouterOverride.auto &&
        _draftsAt != null &&
        now.difference(_draftsAt!).inSeconds <=
            RouterPolicy.v1.focusTtlSeconds) {
      final revised = resolveTimeAnswer(_drafts, text);
      if (revised != null) {
        setState(() {
          _drafts = revised;
          _draftsAt = now;
          _error = null;
          _composer.clear();
          _turns.add(_LiveTurn(user: true, text: text));
          _turns.add(
            _LiveTurn(
              user: false,
              text: reviewMessage(language),
              badge: 'Kaamchor',
            ),
          );
        });
        return;
      }
    }
    final decision = routeTurn(
      RouterInput(
        text: text,
        localDate: localDate,
        localTime: localTime,
        tasks: _routerTasks(profile),
        quietHours: quietHours,
        localeHint: spokenLocale,
        outputLanguage: language,
        focus: _currentFocusSnapshot(),
        authenticated: true,
        aiAvailable:
            _availability?.available != false ||
            _availabilityAt == null ||
            now.difference(_availabilityAt!) >= const Duration(seconds: 30) ||
            _availability?.aiFallbackConsent != profile?.aiFallbackConsent,
        aiConsentGranted: true,
        aiContextConsent: profile?.aiContextConsent == true,
        selectedIds: profile?.aiContextConsent == true
            ? [for (final t in widget.currentTasks.take(20)) t.id]
            : const [],
        override: override,
      ),
    );

    setState(() {
      _error = null;
      _lastSentText = text;
      if (override != RouterOverride.forceAi) {
        _turns.add(_LiveTurn(user: true, text: text));
      }
      _composer.clear();
    });

    switch (decision.route) {
      case RouterRouteKind.localRead:
        if (decision.reason == 'DISMISS_PENDING' ||
            (decision.reason == 'NOTHING_TO_CANCEL' &&
                (_drafts.isNotEmpty || _pendingDecision?.proposal != null))) {
          setState(() {
            _drafts = const [];
            _pendingDecision = null;
            _localSuggestions = const [];
            _localDateOptions = const [];
            _localBlockers = const [];
            _focus = null;
            _turns.add(
              _LiveTurn(
                user: false,
                text:
                    'Cancelled the pending change. Saved tasks are unchanged.',
                badge: 'Kaamchor',
                retryWithPicoText: text,
              ),
            );
          });
        } else {
          setState(() {
            _pendingDecision = decision;
            if (decision.rawRetained && decision.rawText != null) {
              _composer.text = decision.rawText!;
            }
            _turns.add(
              _LiveTurn(
                user: false,
                text: decision.message,
                badge: 'Kaamchor',
                retryWithPicoText: text,
              ),
            );
          });
        }
        return;
      case RouterRouteKind.localConflictCheck:
        setState(() {
          _pendingDecision = decision;
          _turns.add(
            _LiveTurn(
              user: false,
              text: decision.message,
              badge: 'Kaamchor',
              retryWithPicoText: text,
            ),
          );
        });
        return;
      case RouterRouteKind.localProposal:
        setState(() {
          _proposalVersion = widget.currentTasks
              .where((t) => t.id == decision.proposal?.taskId)
              .firstOrNull
              ?.updatedAt;
          _pendingDecision = decision;
          _drafts = const [];
          _turns.add(
            _LiveTurn(
              user: false,
              text: decision.message,
              badge: 'Kaamchor',
              retryWithPicoText: text,
            ),
          );
        });
        return;
      case RouterRouteKind.localDraft:
        if (decision.batch.isNotEmpty) {
          setState(() {
            _draftsAt = now;
            _focus = null;
            _pendingDecision = null;
            _localBlockers = const [];
            _localDateOptions = const [];
            _localSuggestions = const [];
            _localChipConflicts = const {};
            _drafts = [
              for (final (i, item) in decision.batch.indexed)
                AiDraftTask(
                  draftId: 'batch-$i',
                  title: item.draft.title,
                  dateExpression: item.draft.day,
                  time: item.draft.time,
                  notes: item.draft.notes.isEmpty ? null : item.draft.notes,
                  reminderType: item.draft.reminder == RouterReminder.none
                      ? null
                      : item.draft.reminder.wire,
                  clarifications: [
                    if (item.timeOptions.isNotEmpty)
                      AiClarification(
                        field: 'time',
                        inputType: 'single_choice',
                        question: language == 'Bengali'
                            ? 'কোন সময়টি বোঝাতে চেয়েছেন?'
                            : 'Which time did you mean?',
                        options: item.timeOptions,
                      ),
                  ],
                ),
            ];
            _turns.add(
              _LiveTurn(
                user: false,
                text: reviewMessage(language),
                badge: 'Kaamchor',
              ),
            );
          });
          return;
        }
        final d = decision.draft!;
        final draft = AiDraftTask(
          draftId:
              decision.reusesCard ??
              'local-${DateTime.now().millisecondsSinceEpoch}',
          title: d.title,
          notes: d.notes.isEmpty ? null : d.notes,
          dateExpression: d.day,
          time: d.time,
          reminderType: d.reminder == RouterReminder.none
              ? null
              : d.reminder.wire,
        );
        setState(() {
          _pendingDecision = null;
          _drafts = [draft];
          _draftsAt = null;
          _localSuggestions = decision.suggestions;
          _localChipConflicts = decision.chipConflicts;
          _localDateOptions = decision.dateOptions;
          _localBlockers = [
            ...decision.blockers,
            if (decision.reason == 'AMBIGUOUS_TIME') 'NEED_TIME',
          ];
          _turns.add(
            _LiveTurn(
              user: false,
              text: decision.message,
              badge: 'Kaamchor',
              retryWithPicoText: text,
            ),
          );
        });
        _setDraftFocus(draft);
        return;
      case RouterRouteKind.escalateAi:
        // Auto-route seamlessly on submit — no extra credit confirmation step!
        await _sendToGroq(
          text,
          intent: decision.aiRequest?.operation.wire ?? intent,
        );
        return;
      case RouterRouteKind.fallbackUnavailable:
        setState(() {
          _pendingDecision = decision;
          if (decision.rawRetained && decision.rawText != null) {
            _composer.text = decision.rawText!;
          }
          _turns.add(
            _LiveTurn(
              user: false,
              text: decision.message,
              badge: 'Kaamchor',
              retryWithPicoText: text,
            ),
          );
        });
        return;
    }
  }

  Future<void> _forwardToPico(String rawText) async {
    if (_sending || _savingBatch || widget.client == null) return;
    setState(() {
      _drafts = const [];
      _localChipConflicts = const {};
      _focus = null;
    });
    await _sendToGroq(rawText, intent: 'assistant');
  }

  Future<void> _sendToGroq(String raw, {required String intent}) async {
    final text = raw.trim();
    if (text.isEmpty || _sending || _savingBatch || widget.client == null) {
      return;
    }
    final profile = ProfileScope.of(context);
    final now = DateTime.now();
    final localDate = calendarDay(now);
    final localTime =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final spokenLocale = profile?.spokenLocale ?? 'en-IN';
    final outputLanguage = profile?.language ?? 'English';
    final contextAllowed = profile?.aiContextConsent == true;

    final requestedMove =
        isMoveCommand(text) && !forbidsChanges(text) && intent != 'summary';
    final moveTasks = requestedMove
        ? _routerTasks(profile)
        : const <RouterTask>[];
    final moveVersions = {
      if (requestedMove)
        for (final t in widget.currentTasks) t.id: t.updatedAt,
    };
    final refToTask = <String, PersonalTask>{};
    final taskRefs = contextAllowed
        ? _prioritizedTaskRefs(localDate, refToTask: refToTask)
        : const <Map<String, dynamic>>[];

    final recent = contextAllowed
        ? [
            for (final turn in _turns.take(
              _turns.isNotEmpty && _turns.last.user && _turns.last.text == text
                  ? _turns.length - 1
                  : _turns.length,
            ))
              {'role': turn.user ? 'user' : 'assistant', 'text': turn.text},
          ]
        : const <Map<String, String>>[];

    setState(() {
      _sending = true;
      _error = null;
      _pendingDecision = null;
      _localSuggestions = const [];
      _localDateOptions = const [];
      _localBlockers = const [];
      _lastSentText = text;
      _composer.clear();
    });

    try {
      if (profile != null) {
        await widget.client!.syncPreferences(
          contextAllowed,
          profile.aiSummaryConsent,
          profile.aiFallbackConsent,
          profile.eveningCheckIn,
        );
        if (!mounted) return;
        if (contextAllowed != profile.aiContextConsent) {
          throw const AiApiException(
            409,
            'Privacy settings changed. Please send again.',
          );
        }
      }
      final result = await widget.client!.ask(
        text: text,
        idempotencyKey: newIdempotencyKey(),
        localDate: localDate,
        localTime: localTime,
        timeZone: 'Asia/Kolkata',
        outputLanguage: outputLanguage,
        spokenLocale: spokenLocale,
        intent: intent,
        tasks: taskRefs,
        recentTurns: recent,
      );
      if (!mounted) return;
      var reply = reviewAssistantReply(
        result.reply,
        text: text,
        intent: intent,
        language: outputLanguage,
        localDate: localDate,
        localTime: localTime,
      );
      RouterDecision? proposedDecision;
      String? version;
      if (reply.proposals.isNotEmpty) {
        const allowedActions = {
          'complete',
          'reopen',
          'edit',
          'reschedule',
          'set_reminder',
          'clear_reminder',
        };
        final p = reply.proposals.first;
        final target = refToTask[p.taskRef];
        final validSchedule =
            p.action != 'reschedule' ||
            ((p.dateExpression != null || p.time != null) &&
                (p.dateExpression == null
                    ? target?.day != null
                    : _resolveDay(p.dateExpression) != null) &&
                (p.time == null || parseClockMinutes(p.time) != null));
        if (target != null &&
            allowedActions.contains(p.action) &&
            validSchedule) {
          version = target.updatedAt;
          final setMap = <String, Object?>{
            if (p.action == 'complete') 'done': true,
            if (p.action == 'reopen') 'done': false,
            if (p.title != null) 'title': p.title,
            if (p.dateExpression != null) 'day': _resolveDay(p.dateExpression),
            if (p.time != null) 'time': p.time,
            if (p.action == 'clear_reminder') 'reminder': 'none',
            if (p.action == 'set_reminder' && p.reminderType != null)
              'reminder': p.reminderType,
          };
          final label = switch (p.action) {
            'complete' => 'Mark "${target.title}" done?',
            'reopen' => 'Reopen "${target.title}"?',
            'edit' =>
              'Rename "${target.title}" to "${p.title ?? target.title}"?',
            'reschedule' =>
              'Move "${target.title}" to ${setMap['day'] ?? target.day} ${p.time ?? target.time?.format(context) ?? ''}?',
            'set_reminder' => 'Set reminder for "${target.title}"?',
            'clear_reminder' => 'Turn off reminder for "${target.title}"?',
            _ => 'Apply change to "${target.title}"?',
          };
          proposedDecision = RouterDecision(
            route: RouterRouteKind.localProposal,
            reason: 'AI_PROPOSAL',
            message: label,
            proposal: RouterProposal(
              action: p.action,
              taskId: target.id,
              set: setMap,
              preservedReminder: p.action == 'reschedule'
                  ? switch (profile?.configFor(target.id)?.mode) {
                      ReminderAlertType.alarm => RouterReminder.alarm,
                      ReminderAlertType.notification =>
                        RouterReminder.notification,
                      null => null,
                    }
                  : null,
            ),
          );
        }
      }
      // Older gateways may return a new draft or ignore a contradictory source.
      // Re-derive explicit moves against the same task snapshot before display.
      if (requestedMove) {
        final move = routeTurn(
          RouterInput(
            text: text,
            localDate: localDate,
            localTime: localTime,
            tasks: moveTasks,
          ),
        );
        proposedDecision = move.proposal?.action == 'reschedule' ? move : null;
        version = moveVersions[proposedDecision?.proposal?.taskId];
        reply = AiReply(
          message:
              proposedDecision?.message ??
              'Check the original task and the new date and time.',
        );
      }
      setState(() {
        _sending = false;
        _availability = result.availability;
        _turns.add(
          _LiveTurn(
            user: false,
            text: reply.message,
            badge: result.fallbackUsed ? 'Pico (fallback)' : 'Pico',
          ),
        );
        _drafts = reply.tasks;
        _draftsAt = DateTime.now();
        _focus = null;
        _pendingDecision = proposedDecision;
        _proposalVersion = version;
        _memorySuggestions = reply.memorySuggestions;
      });
      if (profile?.speakReplies == true) {
        unawaited(_tts.speak(reply.message, locale: spokenLocale));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = error is AiApiException
            ? error.message
            : 'Pico could not answer. Try again or type a task.';
        _composer.text = text;
      });
    }
  }

  Future<void> _startLocalVoice({bool autoSend = false}) async {
    final profile = ProfileScope.of(context);
    final locale = profile?.spokenLocale ?? 'en-IN';
    String? captured;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => VoiceInput(
          initialLocale: locale,
          onWords: (words) {
            captured = words;
            Navigator.pop(context);
          },
          onType: () => Navigator.pop(context),
          onCancel: () => Navigator.pop(context),
        ),
      ),
    );
    if (!mounted || captured == null || captured!.trim().isEmpty) return;
    if (autoSend && widget.client != null) {
      await _send(captured!, intent: 'extract');
    } else {
      setState(() => _composer.text = captured!);
    }
  }

  Future<void> _pickLanguage() async {
    final profile = ProfileScope.of(context);
    final current = profile?.spokenLocale ?? 'en-IN';
    final picked = await showSpokenLanguageSheet(
      context,
      selectedLocale: current,
    );
    if (picked != null && profile != null) {
      profile.change(() => profile.spokenLocale = picked);
      if (mounted) setState(() {});
    }
  }

  DateTime? _resolveInstant(String? dateExpr, String? timeStr) {
    final day = _resolveDay(dateExpr);
    if (day == null || timeStr == null) return null;
    final parts = timeStr.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || parseClockMinutes(timeStr) == null) {
      return null;
    }
    final d = DateTime.parse(day);
    final instant = DateTime(d.year, d.month, d.day, h, m);
    return calendarDay(instant) == day &&
            instant.hour == h &&
            instant.minute == m
        ? instant
        : null;
  }

  String? _resolveDay(String? expr) {
    if (expr == null || expr.trim().isEmpty) return null;
    final lower = expr.trim().toLowerCase();
    final now = DateTime.now();
    if (CivilDate.parseStrict(lower) != null) return lower;
    if (lower == 'today' || lower == 'aaj') return calendarDay(now);
    if (lower == 'tomorrow' || lower == 'kal') {
      return tomorrow(calendarDay(now));
    }
    return null;
  }

  bool get _hasUnresolvedDrafts =>
      _drafts.any((d) => d.clarifications.isNotEmpty);

  Future<bool> _allowSchedule(
    List<TaskEntry> entries, {
    String? excludeId,
    bool rescheduling = true,
  }) async {
    final approved =
        await TaskReview(
          () => widget.currentTasks,
          ProfileScope.of(context),
        ).approve(
          context,
          entries,
          excludeId: excludeId,
          checkSchedule: rescheduling,
        );
    if (!mounted) return false;
    if (!approved) {
      setState(() => _savingBatch = false);
      return false;
    }
    if (excludeId != null &&
        !widget.currentTasks.any(
          (t) => t.id == excludeId && t.updatedAt == _proposalVersion,
        )) {
      setState(() {
        _savingBatch = false;
        _pendingDecision = null;
        _error = 'That task changed. Please check it again.';
      });
      return false;
    }
    if (rescheduling &&
        entries.any((e) => e.draft.instant?.isAfter(DateTime.now()) == false)) {
      setState(() {
        _savingBatch = false;
        _error = 'Pick a future time or date before confirming.';
      });
      return false;
    }
    return true;
  }

  Future<void> _confirmProposal(RouterProposal proposal) async {
    final store = widget.tasks;
    if (store == null || _savingBatch || _sending) return;
    final task = widget.currentTasks.cast<PersonalTask?>().firstWhere(
      (t) => t?.id == proposal.taskId,
      orElse: () => null,
    );
    if (task == null || task.updatedAt != _proposalVersion) {
      setState(() {
        _pendingDecision = null;
        _error = task == null
            ? 'That task is no longer in your list.'
            : 'That task changed. Please check it again.';
      });
      return;
    }
    final profile = ProfileScope.of(context);
    setState(() {
      _savingBatch = true;
      _error = null;
    });
    try {
      switch (proposal.action) {
        case 'complete':
          final updated = await store.setDone(task, true);
          if (profile != null) profile.chooseConfig(task.id, null);
          widget.onTaskUpdated?.call(updated);
          break;
        case 'reopen':
          final updated = await store.setDone(task, false);
          widget.onTaskUpdated?.call(updated);
          break;
        case 'edit':
          final newTitle = (proposal.set['title'] as String?) ?? task.title;
          final renamed = TaskDraft(
            newTitle,
            notes: task.notes,
            date: task.draft.date,
            instant: task.draft.instant,
          );
          if (!await _allowSchedule(
            [(draft: renamed, reminder: profile?.configFor(task.id))],
            excludeId: task.id,
            rescheduling: false,
          )) {
            return;
          }
          final updated = await store.edit(task, renamed);
          widget.onTaskUpdated?.call(updated);
          break;
        case 'reschedule':
          final day = (proposal.set['day'] as String?) ?? task.day;
          final time =
              (proposal.set['time'] as String?) ??
              (task.time == null
                  ? null
                  : '${task.time!.hour.toString().padLeft(2, '0')}:${task.time!.minute.toString().padLeft(2, '0')}');
          final instant = _resolveInstant(day, time);
          final moved = TaskDraft(
            task.title,
            notes: task.notes,
            date: instant == null ? day : null,
            instant: instant,
          );
          if (day == null ||
              _resolveDay(day) == null ||
              (time != null && instant == null)) {
            setState(() {
              _savingBatch = false;
              _error = 'Check the date and time before saving.';
            });
            return;
          }
          final alarm = instant == null
              ? null
              : profile?.configFor(task.id)?.copyWith(at: instant);
          if (!await _allowSchedule([
            (draft: moved, reminder: alarm),
          ], excludeId: task.id)) {
            return;
          }
          final updated = await store.edit(task, moved);
          if (alarm != null) profile?.chooseConfig(task.id, alarm);
          widget.onTaskUpdated?.call(updated);
          break;
        case 'set_reminder':
          final mode = proposal.set['reminder'] as String?;
          final due = task.draft.instant;
          if (profile != null &&
              due != null &&
              (mode == 'notification' || mode == 'alarm')) {
            profile.chooseConfig(
              task.id,
              ReminderConfig(at: due, mode: ReminderAlertType.parse(mode)),
            );
            profile.updateTasks(widget.currentTasks);
          }
          break;
        case 'clear_reminder':
          if (profile != null) {
            profile.chooseConfig(task.id, null);
            profile.updateTasks(widget.currentTasks);
          }
          break;
        case 'delete':
          await store.delete(task);
          if (profile != null) profile.chooseConfig(task.id, null);
          widget.onTaskDeleted?.call(task);
          break;
      }
      if (!mounted) return;
      setState(() {
        _savingBatch = false;
        _pendingDecision = null;
      });
      showKaamdownSnackBar(
        context,
        message: proposal.action == 'delete'
            ? 'Task deleted.'
            : 'Updated "${task.title}".',
        duration: _noticeDuration,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingBatch = false;
        _error = 'Could not update that task. Please try again.';
      });
    }
  }

  void _applySuggestionChip(RouterSuggestion s) {
    if (_drafts.isEmpty) return;
    final d = _drafts.first;
    final next = d.copyWith(dateExpression: s.day, time: s.time);
    final profile = ProfileScope.of(context);
    final blockers = <String>[];
    final today = CivilDate.parseStrict(calendarDay(DateTime.now()))!;
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final td = CivilDate.parseStrict(s.day);
    final tm = parseClockMinutes(s.time);
    if (td != null && tm != null) {
      if (td.compareTo(today) < 0 || (td == today && tm < nowMin)) {
        blockers.add('PAST_TIME');
      }
      final col = findCollisions(
        targetDay: td,
        targetMin: tm,
        tasks: _routerTasks(profile),
      );
      if (col.exactIds.isNotEmpty) blockers.add('ACK_EXACT');
    }
    setState(() {
      _drafts = [next, ..._drafts.skip(1)];
      _localBlockers = blockers;
      _error = null;
    });
    _setDraftFocus(next);
  }

  void _splitFallbackByLines(String rawText) {
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    setState(() {
      _pendingDecision = null;
      _localSuggestions = const [];
      _localDateOptions = const [];
      _localBlockers = const [];
      _drafts = [
        for (var i = 0; i < lines.length; i++)
          AiDraftTask(draftId: 'line-$i', title: lines[i]),
      ];
      _composer.clear();
    });
  }

  Widget _buildPendingCard(BuildContext context, RouterDecision d) {
    if (d.route == RouterRouteKind.fallbackUnavailable) {
      final rawText = d.rawText ?? _composer.text;
      final hasMultipleLines = rawText.trim().contains('\n');
      return Container(
        decoration: HoneyPot.groupedCard(context, radius: 14),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'AI is unavailable right now. You can still add tasks manually.',
                    style: HoneyPot.type(14, 650),
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() => _pendingDecision = null),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PaperButton(
                  'Add manually',
                  highlighted: true,
                  onPressed: () {
                    if (hasMultipleLines) {
                      _splitFallbackByLines(rawText);
                    } else if (rawText.trim().isNotEmpty) {
                      setState(() {
                        _pendingDecision = null;
                        _drafts = [
                          AiDraftTask(draftId: 'raw-1', title: rawText.trim()),
                        ];
                        _composer.clear();
                      });
                    } else {
                      setState(() => _pendingDecision = null);
                      widget.onAddTask?.call();
                    }
                  },
                ),
                if (d.reason == 'CONTEXT_REQUIRED' &&
                    ProfileScope.of(context) != null)
                  PaperButton(
                    'Allow context',
                    subtle: true,
                    onPressed: () => unawaited(_enableContextConsent()),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    if (d.route == RouterRouteKind.localProposal && d.proposal != null) {
      final p = d.proposal!;
      final isDelete = p.requiresDeleteTap || p.action == 'delete';
      return Container(
        decoration: HoneyPot.groupedCard(context, radius: 14),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(
              isDelete ? 'Confirm deletion' : 'Confirm change',
              style: HoneyPot.type(
                15,
                750,
                color: isDelete ? HoneyPot.brick : HoneyPot.ink(context),
              ),
            ),
            Text(d.message, style: HoneyPot.type(14, 500)),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PaperButton(
                  isDelete ? 'Delete' : 'Confirm',
                  highlighted: !isDelete,
                  subtle: false,
                  onPressed: () {
                    if (!_savingBatch) unawaited(_confirmProposal(p));
                  },
                ),
                PaperButton(
                  'Cancel',
                  subtle: true,
                  onPressed: () => setState(() => _pendingDecision = null),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (d.candidateIds.isNotEmpty) {
      return Container(
        decoration: HoneyPot.groupedCard(context, radius: 14),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final id in d.candidateIds)
              () {
                final t = widget.currentTasks.cast<PersonalTask?>().firstWhere(
                  (r) => r?.id == id,
                  orElse: () => null,
                );
                if (t == null) return const SizedBox.shrink();
                return PaperButton(
                  t.title,
                  subtle: true,
                  onPressed: () {
                    _focusAt = DateTime.now();
                    _focus = RouterFocus(
                      kind: RouterFocusKind.singleRow,
                      ageSeconds: 0,
                      conversation: 'ask1',
                      cardId: 'pick-${t.id}',
                      revision: 1,
                      taskId: t.id,
                    );
                    setState(() {
                      _proposalVersion = t.updatedAt;
                      _pendingDecision = RouterDecision(
                        route: RouterRouteKind.localProposal,
                        reason: 'PICKED_TARGET',
                        message: 'Mark "${t.title}" done?',
                        proposal: RouterProposal(
                          action: 'complete',
                          taskId: t.id,
                          set: const {'done': true},
                        ),
                      );
                    });
                  },
                );
              }(),
          ],
        ),
      );
    }

    if (d.reason == 'PENDING_AND_OVERDUE' || d.reason == 'FINISHED_TODAY') {
      return const SizedBox.shrink();
    }
    if (d.resultIds.isNotEmpty) {
      final today = CivilDate.parseStrict(calendarDay(DateTime.now()))!;
      return Container(
        decoration: HoneyPot.groupedCard(context, radius: 14),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            for (final id in d.resultIds.take(5))
              () {
                final t = widget.currentTasks.cast<PersonalTask?>().firstWhere(
                  (r) => r?.id == id,
                  orElse: () => null,
                );
                if (t == null) return const SizedBox.shrink();
                final meta = <String>[
                  if (t.day != null) prettyDayLabel(t.day!, today),
                  if (t.time != null) t.time!.format(context),
                  if (t.done) 'Done',
                ].join(' · ');
                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        meta.isEmpty ? t.title : '${t.title} ($meta)',
                        style: HoneyPot.type(14, 600),
                      ),
                    ),
                  ],
                );
              }(),
            if (d.resultIds.length > 5)
              Text(
                '+${d.resultIds.length - 5} more in Tasks',
                style: HoneyPot.type(
                  12,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildLocalDraftChips(BuildContext context) {
    final today = CivilDate.parseStrict(calendarDay(DateTime.now()))!;
    if (_localSuggestions.isEmpty &&
        _localDateOptions.isEmpty &&
        _localBlockers.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      decoration: HoneyPot.groupedCard(context, radius: 12),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (_localDateOptions.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final iso in _localDateOptions)
                  PaperButton(
                    prettyDayLabel(iso, today),
                    subtle: true,
                    horizontalPadding: 10,
                    fontSize: 13,
                    onPressed: () {
                      if (_drafts.isEmpty) return;
                      final next = _drafts.first.copyWith(dateExpression: iso);
                      setState(() {
                        _drafts = [next, ..._drafts.skip(1)];
                        _localDateOptions = const [];
                      });
                      _setDraftFocus(next);
                    },
                  ),
              ],
            ),
          if (_localSuggestions.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final s in _localSuggestions)
                  PaperButton(
                    '${prettyDayLabel(s.day, today)} ${prettyClockLabel(s.time)}'
                    '${_localChipConflicts.containsKey(s.time) ? ' · clashes' : ''}',
                    subtle: !_localChipConflicts.containsKey(s.time),
                    highlighted: false,
                    horizontalPadding: 10,
                    fontSize: 13,
                    onPressed: () => _applySuggestionChip(s),
                  ),
              ],
            ),
          if (_localBlockers.contains('ACK_EXACT'))
            Text(
              'Another task starts at this time.',
              style: HoneyPot.type(13, 600, color: HoneyPot.brick),
            ),
          if (_localBlockers.contains('QUIET_HOURS'))
            Text(
              'That time is inside quiet hours. Pick another time or switch reminder to None.',
              style: HoneyPot.type(13, 600, color: HoneyPot.brick),
            ),
          if (_localBlockers.contains('PAST_TIME'))
            Text(
              'That time has already passed today. Pick a new time or date.',
              style: HoneyPot.type(13, 600, color: HoneyPot.brick),
            ),
        ],
      ),
    );
  }

  Widget _buildTurnBubble(BuildContext context, _LiveTurn turn) {
    final linkColor = HoneyPot.isDark(context) ? HoneyPot.honey : HoneyPot.teal;
    return Align(
      alignment: turn.user ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: turn.user
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: turn.user
                  ? HoneyPot.honey.withValues(alpha: 0.35)
                  : HoneyPot.groupSurface(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.fromBorderSide(HoneyPot.outlineSoft(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                if (!turn.user && turn.badge != null)
                  Text(
                    turn.badge!,
                    style: HoneyPot.type(
                      11,
                      700,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                Text(
                  turn.text,
                  textDirection: writingDirection(turn.text),
                  style: HoneyPot.type(15, turn.user ? 650 : 500),
                ),
              ],
            ),
          ),
          if (!turn.user && turn.retryWithPicoText != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text(
                    "Didn't match your expected action?",
                    style: HoneyPot.type(
                      12,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Ask Pico instead',
                    child: InkWell(
                      onTap: _sending
                          ? null
                          : () => unawaited(
                              _forwardToPico(turn.retryWithPicoText!),
                            ),
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Center(
                            widthFactor: 1,
                            child: Text(
                              'Ask Pico instead',
                              style: HoneyPot.type(12, 700, color: linkColor)
                                  .copyWith(
                                    decoration: TextDecoration.underline,
                                    decorationColor: linkColor,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmDrafts() async {
    final store = widget.tasks;
    if (store == null || _drafts.isEmpty || _savingBatch || _sending) return;
    if (_hasUnresolvedDrafts) {
      setState(
        () => _error = 'Answer the highlighted questions before confirming.',
      );
      return;
    }
    final profile = ProfileScope.of(context);
    for (final d in _drafts) {
      final alert =
          d.reminderType == 'alarm' || d.reminderType == 'notification';
      final min = parseClockMinutes(d.time);
      if ((alert && min == null) ||
          (d.time == null &&
              (_localBlockers.contains('PAST_TIME') ||
                  _localBlockers.contains('NEED_TIME')))) {
        setState(
          () => _error = 'Pick a future time or date before confirming.',
        );
        return;
      }
      if (alert &&
          min != null &&
          profile != null &&
          profile.quietHoursEnabled &&
          isInQuietHours(
            min,
            RouterQuietHours(
              start: formatMinutes(profile.start),
              end: formatMinutes(profile.end),
            ),
          )) {
        setState(
          () => _error =
              'Pick a time outside quiet hours or set reminder to None.',
        );
        return;
      }
    }
    if (_drafts.any(
      (d) =>
          (d.dateExpression != null && _resolveDay(d.dateExpression) == null) ||
          (d.time != null && _resolveInstant(d.dateExpression, d.time) == null),
    )) {
      setState(() => _error = 'Check the date and time before saving.');
      return;
    }
    setState(() {
      _savingBatch = true;
      _error = null;
    });
    try {
      final batch = <TaskDraft>[];
      for (final d in _drafts) {
        final instant = _resolveInstant(d.dateExpression, d.time);
        final day = instant == null ? _resolveDay(d.dateExpression) : null;
        batch.add(
          TaskDraft(
            d.title.trim(),
            notes: d.notes?.trim().isEmpty == true ? null : d.notes?.trim(),
            date: day,
            instant: instant,
          ),
        );
      }
      final entries = <TaskEntry>[];
      for (final (i, draft) in batch.indexed) {
        final mode = _drafts[i].reminderType;
        final at = draft.instant;
        entries.add((
          draft: draft,
          reminder: at != null && (mode == 'alarm' || mode == 'notification')
              ? ReminderConfig(at: at, mode: ReminderAlertType.parse(mode))
              : null,
        ));
      }
      if (!await _allowSchedule(entries) || !mounted) return;
      final saved = await store.addReviewed(batch, CaptureSource.text);
      if (!mounted) return;
      final matches = matchReviewedRows(batch, saved);
      for (final (i, entry) in entries.indexed) {
        final row = matches[i];
        if (row != null && entry.reminder != null) {
          profile?.chooseConfig(row.id, entry.reminder);
        }
      }
      widget.onTasksSaved?.call(saved);
      setState(() {
        _savingBatch = false;
        _drafts = const [];
        _localSuggestions = const [];
        _localChipConflicts = const {};
        _localDateOptions = const [];
        _localBlockers = const [];
        _focus = null;
      });
      showKaamdownSnackBar(
        context,
        message: saved.length == 1
            ? '1 task saved.'
            : '${saved.length} tasks saved.',
        duration: _noticeDuration,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingBatch = false;
        _error = 'Save not confirmed. Your drafts are still here.';
      });
    }
  }

  String _prettyOption(String field, String opt) {
    final lower = opt.trim().toLowerCase();
    if (lower == 'today') return 'Today';
    if (lower == 'tomorrow') return 'Tomorrow';
    if (field == 'reminder_type' ||
        lower == 'none' ||
        lower == 'notification' ||
        lower == 'alarm') {
      if (lower == 'none') return 'No reminder';
      if (lower == 'notification') return 'Notification';
      if (lower == 'alarm') return 'Alarm';
    }
    final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(opt.trim());
    if (m != null) {
      final h = int.parse(m.group(1)!);
      final min = m.group(2)!;
      final period = h >= 12 ? 'PM' : 'AM';
      final h12 = h % 12 == 0 ? 12 : h % 12;
      return '$h12:$min $period';
    }
    return opt;
  }

  void _setDraftReminder(int index, String? mode) {
    final d = _drafts[index];
    final next = mode == null
        ? d.copyWith(clearReminderType: true)
        : d.copyWith(reminderType: mode);
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index) next else _drafts[i],
      ];
    });
  }

  Future<void> _pickDraftTime(int index) async {
    final d = _drafts[index];
    TimeOfDay initial = TimeOfDay.now();
    final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(d.time ?? '');
    if (m != null) {
      initial = TimeOfDay(
        hour: int.parse(m.group(1)!),
        minute: int.parse(m.group(2)!),
      );
    }
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    final next = d.copyWith(
      time: formatted,
      clarifications: d.clarifications.where((c) => c.field != 'time').toList(),
    );
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index) next else _drafts[i],
      ];
      _error = null;
    });
  }

  Future<void> _pickDraftDate(int index) async {
    final d = _drafts[index];
    final now = DateTime.now();
    final resolved = _resolveDay(d.dateExpression);
    final initial = resolved == null ? now : DateTime.parse(resolved);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    final next = d.copyWith(
      dateExpression: calendarDay(picked),
      clarifications: d.clarifications.where((c) => c.field != 'date').toList(),
    );
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index) next else _drafts[i],
      ];
      _error = null;
    });
  }

  void _clearDraftTime(int index) {
    final d = _drafts[index];
    final next = d.copyWith(
      clearTime: true,
      clearReminderType: true,
      clarifications: d.clarifications
          .where((c) => c.field != 'time' && c.field != 'reminder_type')
          .toList(),
    );
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index) next else _drafts[i],
      ];
      _error = null;
    });
  }

  Future<void> _editDraftTitle(int index) async {
    final d = _drafts[index];
    var title = d.title;
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Task title'),
        content: TextFormField(
          initialValue: d.title,
          onChanged: (value) => title = value,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Enter task title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, title),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (updated == null || updated.trim().isEmpty || !mounted) return;
    final next = d.copyWith(
      title: updated.trim(),
      clarifications: d.clarifications
          .where((c) => c.field != 'title')
          .toList(),
    );
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index) next else _drafts[i],
      ];
      _error = null;
    });
  }

  void _dismissClarification(int index, String field) {
    final d = _drafts[index];
    final next = d.copyWith(
      clarifications: d.clarifications.where((c) => c.field != field).toList(),
    );
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index) next else _drafts[i],
      ];
      _error = null;
    });
  }

  Widget _buildClarificationControls(int index, AiClarification c) {
    final isTime = c.field == 'time' || c.inputType == 'time_picker';
    final isDate = c.field == 'date' || c.inputType == 'date_picker';
    final isReminder = c.field == 'reminder_type';
    final isTitle = c.field == 'title';

    final options = c.options.isNotEmpty
        ? c.options
        : isDate
        ? const ['today', 'tomorrow']
        : isReminder
        ? const ['notification', 'alarm', 'none']
        : const <String>[];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final opt in options)
          PaperButton(
            _prettyOption(c.field, opt),
            subtle: true,
            horizontalPadding: 12,
            onPressed: () => _applyClarificationChoice(index, c.field, opt),
          ),
        if (isTime) ...[
          PaperButton(
            'Pick time',
            highlighted: options.isEmpty,
            subtle: options.isNotEmpty,
            horizontalPadding: 12,
            icon: const Icon(Icons.schedule_outlined, size: 17),
            onPressed: () => unawaited(_pickDraftTime(index)),
          ),
          PaperButton(
            'No time',
            subtle: true,
            horizontalPadding: 12,
            onPressed: () => _clearDraftTime(index),
          ),
        ],
        if (isDate)
          PaperButton(
            'Pick date',
            subtle: true,
            horizontalPadding: 12,
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            onPressed: () => unawaited(_pickDraftDate(index)),
          ),
        if (isTitle && options.isEmpty)
          PaperButton(
            'Edit title',
            highlighted: true,
            horizontalPadding: 12,
            icon: const Icon(Icons.edit_outlined, size: 16),
            onPressed: () => unawaited(_editDraftTitle(index)),
          ),
        if (!isTime && !isDate && !isReminder && !isTitle && options.isEmpty)
          PaperButton(
            'Skip',
            subtle: true,
            horizontalPadding: 12,
            onPressed: () => _dismissClarification(index, c.field),
          ),
      ],
    );
  }

  void _applyClarificationChoice(int index, String field, String choice) {
    final d = _drafts[index];
    final trimmed = choice.trim();
    final lower = trimmed.toLowerCase();
    final isTime = RegExp(r'^\d{2}:\d{2}$').hasMatch(trimmed);
    final isDate =
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed) ||
        lower == 'today' ||
        lower == 'tomorrow';
    final isReminder =
        field == 'reminder_type' ||
        lower == 'none' ||
        lower == 'notification' ||
        lower == 'alarm';

    final remaining = d.clarifications.where((c) => c.field != field).toList();

    final next = d.copyWith(
      time: isTime ? trimmed : d.time,
      dateExpression: isDate ? lower : d.dateExpression,
      reminderType: isReminder && lower != 'none' ? lower : d.reminderType,
      clearReminderType: isReminder && lower == 'none',
      clarifications: remaining,
    );
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index) next else _drafts[i],
      ];
      _error = null;
    });
  }

  Future<void> _saveMemory(AiMemorySuggestion suggestion) async {
    final client = widget.client;
    if (client == null) return;
    try {
      await client.saveMemory(suggestion.kind, suggestion.fact);
      if (!mounted) return;
      setState(() {
        _memorySuggestions = _memorySuggestions
            .where((m) => m != suggestion)
            .toList();
      });
      showKaamdownSnackBar(
        context,
        message: 'Saved to your personal memory.',
        duration: _noticeDuration,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save memory right now.');
      }
    }
  }

  @override
  void didUpdateWidget(AskPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoStartVoiceTrigger != widget.autoStartVoiceTrigger) {
      oldWidget.autoStartVoiceTrigger?.removeListener(_onVoiceTrigger);
      _lastVoiceTrigger = widget.autoStartVoiceTrigger?.value ?? 0;
      widget.autoStartVoiceTrigger?.addListener(_onVoiceTrigger);
    }
    if (oldWidget.isActive && !widget.isActive) {
      _highlightedNotice = false;
      _dismissAskNotice(resetHighlight: false, deferClose: true);
      unawaited(_tts.stop());
    }
  }

  @override
  void dispose() {
    widget.autoStartVoiceTrigger?.removeListener(_onVoiceTrigger);
    _dismissAskNotice(resetHighlight: false);
    _composer.dispose();
    _tts.dispose();
    super.dispose();
  }

  Widget _buildDraftCard(BuildContext context, int index, AiDraftTask d) {
    final dateLabel = d.dateExpression != null && d.dateExpression!.isNotEmpty
        ? _prettyOption('date', d.dateExpression!)
        : 'Add date';
    final timeLabel = d.time != null && d.time!.isNotEmpty
        ? _prettyOption('time', d.time!)
        : 'Add time';
    return Container(
      decoration: HoneyPot.groupedCard(context, radius: 14),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  d.title,
                  textDirection: writingDirection(d.title),
                  style: HoneyPot.type(16, 750),
                ),
              ),
              IconButton(
                tooltip: 'Remove draft',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() {
                  _drafts = [
                    for (var i = 0; i < _drafts.length; i++)
                      if (i != index) _drafts[i],
                  ];
                }),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              PaperButton(
                dateLabel,
                subtle: true,
                horizontalPadding: 10,
                fontSize: 13,
                icon: const Icon(Icons.calendar_today_outlined, size: 15),
                onPressed: () => unawaited(_pickDraftDate(index)),
              ),
              PaperButton(
                timeLabel,
                subtle: true,
                horizontalPadding: 10,
                fontSize: 13,
                icon: const Icon(Icons.schedule_outlined, size: 16),
                onPressed: () => unawaited(_pickDraftTime(index)),
              ),
            ],
          ),
          if (d.time != null &&
              d.time!.isNotEmpty &&
              !d.clarifications.any((c) => c.field == 'reminder_type'))
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Remind:',
                  style: HoneyPot.type(
                    13,
                    650,
                    color: HoneyPot.mutedInk(context),
                  ),
                ),
                for (final option in const [
                  (null, 'None'),
                  ('notification', 'Notify'),
                  ('alarm', 'Alarm'),
                ])
                  PaperButton(
                    option.$2,
                    subtle: d.reminderType != option.$1,
                    highlighted: d.reminderType == option.$1,
                    horizontalPadding: 10,
                    fontSize: 13,
                    onPressed: () => _setDraftReminder(index, option.$1),
                  ),
              ],
            ),
          for (final c in d.clarifications)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: HoneyPot.honey.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      const MascotWidget(
                        state: MascotState.confused,
                        size: 36,
                        interactive: false,
                      ),
                      Expanded(
                        child: Text(c.question, style: HoneyPot.type(14, 700)),
                      ),
                    ],
                  ),
                  _buildClarificationControls(index, c),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.heightOf(context) <= 580;
    final preview = widget.preview;
    final profile = ProfileScope.of(context);
    final spokenLocale = profile?.spokenLocale ?? 'en-IN';
    final spokenLabel = spokenLanguageFor(spokenLocale).displayShort;
    final speakReplies = profile?.speakReplies == true;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final inConversation = _turns.isNotEmpty || _drafts.isNotEmpty;

    final mascotState = preview != null
        ? (preview.errorMessage != null
              ? MascotState.offline
              : preview.loading
              ? MascotState.summarizing
              : preview.confirmedAction != null
              ? MascotState.celebrating
              : MascotState.idle)
        : (_error != null
              ? MascotState.offline
              : _sending || _savingBatch
              ? MascotState.summarizing
              : MascotState.idle);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: HoneyPot.teal,
          padding: EdgeInsets.fromLTRB(
            HoneyPot.gutter,
            short ? 12 : 16,
            HoneyPot.gutter,
            short ? 12 : 16,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Ask Kaamchor',
                        style: HoneyPot.type(
                          24,
                          800,
                          color: HoneyPot.vanilla,
                          height: 1.2,
                          spacing: -.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              WindUpMenu(
                compact: true,
                onHeader: true,
                nextTitle: widget.nextTitle,
                nextTime: widget.nextTime,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(
              HoneyPot.gutter,
              18,
              HoneyPot.gutter,
              16,
            ),
            children: [
              if (preview != null) ...[
                for (final msg in preview.messages) ...[
                  AskMessageBubble(message: msg),
                  const SizedBox(height: 12),
                ],
                if (preview.loading) ...[
                  const AskLoadingCard(),
                  const SizedBox(height: 12),
                ],
                if (preview.clarification != null) ...[
                  AskClarificationCard(
                    clarification: preview.clarification!,
                    onSelect: widget.onSelectClarification,
                  ),
                  const SizedBox(height: 12),
                ],
                if (preview.proposal != null) ...[
                  AskTaskChangePreviewCard(
                    proposal: preview.proposal!,
                    onConfirm: widget.onConfirmPreview,
                    onCancel: widget.onCancelPreview,
                  ),
                  const SizedBox(height: 12),
                ],
                if (preview.errorMessage != null) ...[
                  AskErrorCard(
                    message: preview.errorMessage!,
                    onRetry: widget.onRetryPreview,
                  ),
                  const SizedBox(height: 12),
                ],
                if (preview.confirmedAction != null)
                  Container(
                    decoration: HoneyPot.groupedCard(context, radius: 14),
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      preview.confirmedAction!,
                      style: HoneyPot.type(
                        15,
                        650,
                        color: HoneyPot.ink(context),
                      ),
                    ),
                  ),
              ] else if (!inConversation) ...[
                Center(
                  child: MascotWidget(
                    state: mascotState,
                    size: short ? 84 : 96,
                    semanticLabel: 'Play with Pico mascot',
                  ),
                ),
                const SizedBox(height: 10),
                Semantics(
                  header: true,
                  child: Text(
                    'What can I help you with?',
                    textAlign: TextAlign.center,
                    style: HoneyPot.type(
                      24,
                      800,
                      color: HoneyPot.ink(context),
                      height: 1.22,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AskSuggestionCard(
                  title: 'Plan my day',
                  icon: Icons.event_note_outlined,
                  badgeColor: HoneyPot.honey.withValues(alpha: 0.45),
                  onTap: () => _send('Plan my day', intent: 'plan'),
                ),
                const SizedBox(height: 10),
                AskSuggestionCard(
                  title: "What's overdue?",
                  icon: Icons.schedule_outlined,
                  badgeColor: HoneyPot.honey.withValues(alpha: 0.30),
                  onTap: () => _send("What's overdue?", intent: 'summary'),
                ),
                const SizedBox(height: 10),
                AskSuggestionCard(
                  title: 'Summarise today',
                  icon: Icons.summarize_outlined,
                  badgeColor: HoneyPot.ochre.withValues(alpha: 0.28),
                  onTap: () => _send('Summarise today', intent: 'summary'),
                ),
                if (widget.client != null &&
                    profile != null &&
                    !profile.aiContextConsent) ...[
                  const SizedBox(height: 16),
                  Container(
                    decoration: HoneyPot.groupedCard(context, radius: 14),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Row(
                          spacing: 10,
                          children: [
                            const Icon(
                              Icons.lock_open_outlined,
                              color: HoneyPot.ochre,
                            ),
                            Expanded(
                              child: Text(
                                'Let Pico see your personal tasks so it can answer overdue & daily questions.',
                                style: HoneyPot.type(14, 600),
                              ),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: PaperButton(
                            _enablingContext ? 'Allowing…' : 'Allow',
                            highlighted: true,
                            horizontalPadding: 14,
                            onPressed: () {
                              if (!_enablingContext) {
                                unawaited(_enableContextConsent());
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (widget.client == null) ...[
                  const SizedBox(height: 16),
                  AskComingSoonCard(
                    highlighted: _highlightedNotice,
                    onAddTask: widget.onAddTask,
                    onVoice: widget.onVoice,
                  ),
                ],
              ] else ...[
                for (final turn in _turns) ...[
                  _buildTurnBubble(context, turn),
                  const SizedBox(height: 10),
                ],
                if (_pendingDecision != null) ...[
                  _buildPendingCard(context, _pendingDecision!),
                  const SizedBox(height: 10),
                ],
                if (_sending) ...[
                  const AskLoadingCard(),
                  const SizedBox(height: 10),
                ],
                for (var i = 0; i < _drafts.length; i++) ...[
                  _buildDraftCard(context, i, _drafts[i]),
                  const SizedBox(height: 10),
                ],
                if (_drafts.isNotEmpty) ...[
                  _buildLocalDraftChips(context),
                  const SizedBox(height: 10),
                ],
                if (_drafts.isNotEmpty)
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      PaperButton(
                        _savingBatch
                            ? 'Saving…'
                            : _drafts.length == 1
                            ? 'Confirm 1 task'
                            : 'Confirm ${_drafts.length} tasks',
                        highlighted: true,
                        onPressed: () {
                          if (!_savingBatch) unawaited(_confirmDrafts());
                        },
                      ),
                      PaperButton(
                        'Cancel',
                        subtle: true,
                        onPressed: () => setState(() {
                          _drafts = const [];
                          _localSuggestions = const [];
                          _localChipConflicts = const {};
                          _localDateOptions = const [];
                          _localBlockers = const [];
                          _focus = null;
                        }),
                      ),
                    ],
                  ),
                for (final mem in _memorySuggestions) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: HoneyPot.groupedCard(context, radius: 12),
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        Text(
                          'Save to memory (${mem.kind})?',
                          style: HoneyPot.type(13, 750),
                        ),
                        Text(mem.fact, style: HoneyPot.type(15, 500)),
                        Wrap(
                          spacing: 8,
                          children: [
                            PaperButton(
                              'Save',
                              highlighted: true,
                              horizontalPadding: 12,
                              onPressed: () => _saveMemory(mem),
                            ),
                            PaperButton(
                              'Skip',
                              link: true,
                              onPressed: () => setState(() {
                                _memorySuggestions = _memorySuggestions
                                    .where((m) => m != mem)
                                    .toList();
                              }),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: HoneyPot.groupedCard(context, radius: 14),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _error!,
                                style: HoneyPot.type(14, 650),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Dismiss',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(() => _error = null),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            PaperButton(
                              'Add manually',
                              highlighted: true,
                              onPressed: () {
                                final text = (_lastSentText ?? _composer.text)
                                    .trim();
                                setState(() => _error = null);
                                if (text.contains('\n')) {
                                  _splitFallbackByLines(text);
                                } else if (text.isNotEmpty) {
                                  setState(() {
                                    _drafts = [
                                      AiDraftTask(
                                        draftId: 'raw-1',
                                        title: text,
                                      ),
                                    ];
                                    _composer.clear();
                                  });
                                } else {
                                  widget.onAddTask?.call();
                                }
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        // Speaking language chip + optional TTS toggle above bottom composer.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            HoneyPot.gutter,
            4,
            HoneyPot.gutter,
            4,
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              PaperButton(
                'Speaking $spokenLabel',
                key: const ValueKey('ask_spoken_language_chip'),
                subtle: true,
                horizontalPadding: 10,
                trailing: true,
                fontSize: 13,
                icon: const Icon(Icons.keyboard_arrow_down, size: 17),
                onPressed: _pickLanguage,
              ),
              IconButton(
                tooltip: speakReplies
                    ? 'Spoken replies on (offline)'
                    : 'Spoken replies off',
                icon: Icon(
                  speakReplies
                      ? Icons.volume_up_outlined
                      : Icons.volume_off_outlined,
                ),
                onPressed: profile == null
                    ? null
                    : () => profile.change(
                        () => profile.speakReplies = !profile.speakReplies,
                      ),
              ),
            ],
          ),
        ),
        // Persistent bottom composer (keyboard + local mic + send).
        Padding(
          padding: EdgeInsets.fromLTRB(
            HoneyPot.gutter,
            4,
            HoneyPot.gutter,
            12 + keyboardInset,
          ),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: _composer,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (v) => _send(v),
                  decoration: InputDecoration(
                    hintText: 'Ask anything…',
                    filled: true,
                    fillColor: HoneyPot.groupSurface(context),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: HoneyPot.outlineSoft(context),
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Speak in $spokenLabel',
                child: Material(
                  color: HoneyPot.honey,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const ValueKey('ask_mic_button'),
                    customBorder: const CircleBorder(),
                    onTap: _startLocalVoice,
                    child: const SizedBox.square(
                      dimension: 48,
                      child: Icon(Icons.mic_rounded, color: HoneyPot.teal),
                    ),
                  ),
                ),
              ),
              IconButton.filled(
                key: const ValueKey('ask_send_button'),
                tooltip: 'Send',
                style: IconButton.styleFrom(
                  backgroundColor: HoneyPot.teal,
                  foregroundColor: HoneyPot.vanilla,
                  minimumSize: const Size.square(48),
                ),
                icon: const Icon(Icons.send_rounded),
                onPressed: _sending ? null : () => _send(_composer.text),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
