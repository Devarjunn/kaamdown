import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

const String _defaultEdgeBase =
    'https://egjzqcrcmldgcfmzgkuv.supabase.co/functions/v1/kaamdown-v3';

/// Service availability and server-side privacy flags (no per-user daily credits).
class AiAvailability {
  const AiAvailability({
    required this.available,
    required this.timeZone,
    this.aiContextConsent = false,
    this.aiSummaryConsent = false,
    this.aiFallbackConsent = false,
    this.eveningCheckIn = false,
    this.killSwitch = false,
    this.groqReady = false,
    this.cloudflareFallbackReady = false,
  });

  final bool available;
  final String timeZone;
  final bool aiContextConsent;
  final bool aiSummaryConsent;
  final bool aiFallbackConsent;
  final bool eveningCheckIn;
  final bool killSwitch;
  final bool groqReady;
  final bool cloudflareFallbackReady;

  factory AiAvailability.fromJson(Map<String, dynamic> json) => AiAvailability(
    available:
        json['kill_switch'] != true &&
        (json['available'] == true ||
            (json['available'] == null && json['kill_switch'] == false)),
    timeZone: (json['time_zone'] as String?) ?? 'Asia/Kolkata',
    aiContextConsent: json['ai_context_consent'] == true,
    aiSummaryConsent: json['ai_summary_consent'] == true,
    aiFallbackConsent: json['ai_fallback_consent'] == true,
    eveningCheckIn: json['evening_check_in'] == true,
    killSwitch: json['kill_switch'] == true,
    groqReady: json['groq_ready'] == true,
    cloudflareFallbackReady: json['cloudflare_fallback_ready'] == true,
  );
}

class AiClarification {
  const AiClarification({
    required this.field,
    required this.question,
    required this.inputType,
    this.options = const [],
  });

  final String field;
  final String question;
  final String inputType;
  final List<String> options;

  factory AiClarification.fromJson(Map<String, dynamic> json) =>
      AiClarification(
        field: (json['field'] as String?) ?? 'time',
        question: (json['question'] as String?) ?? '',
        inputType: (json['input_type'] as String?) ?? 'text',
        options: [
          for (final item in (json['options'] as List? ?? const []))
            if (item is String) item,
        ],
      );
}

class AiDraftTask {
  const AiDraftTask({
    required this.draftId,
    required this.title,
    this.notes,
    this.dateExpression,
    this.time,
    this.reminderType,
    this.clarifications = const [],
  });

  final String draftId;
  final String title;
  final String? notes;
  final String? dateExpression;
  final String? time;
  final String? reminderType;
  final List<AiClarification> clarifications;

  AiDraftTask copyWith({
    String? title,
    String? notes,
    String? dateExpression,
    String? time,
    String? reminderType,
    bool clearTime = false,
    bool clearReminderType = false,
    List<AiClarification>? clarifications,
  }) => AiDraftTask(
    draftId: draftId,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    dateExpression: dateExpression ?? this.dateExpression,
    time: clearTime ? null : (time ?? this.time),
    reminderType: clearReminderType
        ? null
        : (reminderType ?? this.reminderType),
    clarifications: clarifications ?? this.clarifications,
  );

  factory AiDraftTask.fromJson(Map<String, dynamic> json) => AiDraftTask(
    draftId: (json['draft_id'] as String?) ?? '',
    title: (json['title'] as String?) ?? '',
    notes: json['notes'] as String?,
    dateExpression: json['date_expression'] as String?,
    time: json['time'] as String?,
    reminderType: json['reminder_type'] as String?,
    clarifications: [
      for (final c in (json['clarifications'] as List? ?? const []))
        if (c is Map<String, dynamic>) AiClarification.fromJson(c),
    ],
  );
}

class AiProposal {
  const AiProposal({
    required this.taskRef,
    required this.action,
    this.title,
    this.dateExpression,
    this.time,
    this.reminderType,
  });

  final String taskRef;
  final String action;
  final String? title;
  final String? dateExpression;
  final String? time;
  final String? reminderType;

  factory AiProposal.fromJson(Map<String, dynamic> json) {
    final change = (json['change'] as Map<String, dynamic>?) ?? const {};
    return AiProposal(
      taskRef: (json['task_ref'] as String?) ?? '',
      action: (change['action'] as String?) ?? '',
      title: change['title'] as String?,
      dateExpression: change['date_expression'] as String?,
      time: change['time'] as String?,
      reminderType: change['reminder_type'] as String?,
    );
  }
}

class AiMemorySuggestion {
  const AiMemorySuggestion({required this.kind, required this.fact});
  final String kind;
  final String fact;

  factory AiMemorySuggestion.fromJson(Map<String, dynamic> json) =>
      AiMemorySuggestion(
        kind: (json['kind'] as String?) ?? 'preference',
        fact: (json['fact'] as String?) ?? '',
      );
}

class AiReply {
  const AiReply({
    required this.message,
    this.tasks = const [],
    this.proposals = const [],
    this.memorySuggestions = const [],
  });

  final String message;
  final List<AiDraftTask> tasks;
  final List<AiProposal> proposals;
  final List<AiMemorySuggestion> memorySuggestions;

  factory AiReply.fromJson(Map<String, dynamic> json) => AiReply(
    message: (json['message'] as String?) ?? '',
    tasks: [
      for (final t in (json['tasks'] as List? ?? const []))
        if (t is Map<String, dynamic>) AiDraftTask.fromJson(t),
    ],
    proposals: [
      for (final p in (json['proposals'] as List? ?? const []))
        if (p is Map<String, dynamic>) AiProposal.fromJson(p),
    ],
    memorySuggestions: [
      for (final m in (json['memory_suggestions'] as List? ?? const []))
        if (m is Map<String, dynamic>) AiMemorySuggestion.fromJson(m),
    ],
  );
}

class AiApiException implements Exception {
  const AiApiException(this.status, this.message, {this.code});
  final int status;
  final String message;
  final String? code;
  @override
  String toString() => message;
}

String newIdempotencyKey() {
  final rng = Random.secure();
  final bytes = List<int>.generate(12, (_) => rng.nextInt(256));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'kd-${DateTime.now().millisecondsSinceEpoch}-$hex';
}

/// Authenticated client for the Kaamdown V3 Supabase Edge Function.
/// Sends only approved text and optional bounded personal task references.
/// Never sends audio or Shared workspace records.
class AskClient {
  AskClient({
    required this.accessToken,
    required this.publishableKey,
    this.baseUrl = _defaultEdgeBase,
    http.Client? client,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final String? Function() accessToken;
  final String publishableKey;
  final String baseUrl;
  final http.Client _client;
  final bool _ownsClient;

  // Serialize preference changes so an older response cannot undo a revocation.
  Future<void> _preferenceTail = Future.value();
  (bool, bool, bool, bool)? _applied;

  Future<void> syncPreferences(
    bool context,
    bool summaries,
    bool fallback,
    bool evening,
  ) {
    final wanted = (context, summaries, fallback, evening);
    final operation = _preferenceTail.then((_) async {
      if (wanted == _applied) return;
      await updateConsent(
        aiContextConsent: context,
        aiSummaryConsent: summaries,
        aiFallbackConsent: fallback,
        eveningCheckIn: evening,
      );
      _applied = wanted;
    });
    _preferenceTail = operation.catchError((Object _) {
      _applied = null;
    });
    return operation;
  }

  // The contract measures UTF-16 units. Keep a trailing emoji intact.
  String _bounded(String text, int limit) {
    if (text.length <= limit) return text;
    final last = text.codeUnitAt(limit - 1);
    return text.substring(
      0,
      last >= 0xd800 && last <= 0xdbff ? limit - 1 : limit,
    );
  }

  Map<String, String> _headers() {
    final token = accessToken();
    if (token == null || token.isEmpty) {
      throw const AiApiException(
        401,
        'AI is unavailable right now. You can still add tasks manually.',
        code: 'unauthenticated',
      );
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
      'apikey': publishableKey,
    };
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers.addAll(_headers());
    if (body != null) request.body = jsonEncode(body);
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 45));
      Map<String, dynamic> decoded = const {};
      if (response.body.isNotEmpty) {
        try {
          final raw = jsonDecode(utf8.decode(response.bodyBytes));
          if (raw is Map<String, dynamic>) decoded = raw;
        } on FormatException {
          if (response.statusCode >= 200 && response.statusCode < 300) rethrow;
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AiApiException(
          response.statusCode,
          'AI is unavailable right now. You can still add tasks manually.',
          code: decoded['code'] is String ? decoded['code'] as String : null,
        );
      }
      return decoded;
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw const AiApiException(
        408,
        'AI is unavailable right now. You can still add tasks manually.',
        code: 'timeout',
      );
    } catch (_) {
      throw const AiApiException(
        503,
        'AI is unavailable right now. You can still add tasks manually.',
        code: 'offline',
      );
    }
  }

  Future<AiAvailability> fetchAvailability() async {
    try {
      final status = AiAvailability.fromJson(
        await _send('GET', '/v1/availability'),
      );
      _applied ??= (
        status.aiContextConsent,
        status.aiSummaryConsent,
        status.aiFallbackConsent,
        status.eveningCheckIn,
      );
      return status;
    } on AiApiException catch (err) {
      if (err.status == 404) {
        // Older v4 server compatibility fallback.
        return AiAvailability.fromJson(await _send('GET', '/v1/usage'));
      }
      rethrow;
    }
  }

  Future<
    ({
      AiReply reply,
      AiAvailability availability,
      String provider,
      bool fallbackUsed,
    })
  >
  ask({
    required String text,
    required String idempotencyKey,
    required String localDate,
    required String localTime,
    required String timeZone,
    required String outputLanguage,
    required String spokenLocale,
    String intent = 'assistant',
    List<Map<String, dynamic>> tasks = const [],
    List<Map<String, String>> recentTurns = const [],
  }) async {
    final path = intent == 'extract' ? '/v1/extract' : '/v1/assistant';
    final payload = <String, dynamic>{
      'text': text,
      'idempotency_key': idempotencyKey,
      'local_date': localDate,
      'local_time': localTime,
      'time_zone': timeZone,
      'output_language': outputLanguage,
      'spoken_locale': spokenLocale,
      if (intent != 'extract') ...{
        'intent': intent,
        'tasks': [
          for (final task in tasks.take(20))
            {
              'ref': task['ref'],
              'title': _bounded(task['title'] as String, 160),
              'due_date': task['due_date'],
              'due_time': task['due_time'],
              'done': task['done'] == true,
            },
        ],
        'recent_turns': [
          for (final turn in recentTurns.skip(max(0, recentTurns.length - 6)))
            if ((turn['text'] ?? '').trim().isNotEmpty)
              {'role': turn['role'], 'text': _bounded(turn['text']!, 400)},
        ],
      },
    };
    final res = await _send('POST', path, body: payload);
    if (res['reply'] is! Map<String, dynamic> ||
        (res['reply'] as Map)['message'] is! String) {
      throw const AiApiException(
        502,
        'AI is unavailable right now. You can still add tasks manually.',
        code: 'invalid_reply',
      );
    }
    return (
      reply: AiReply.fromJson(
        (res['reply'] as Map<String, dynamic>?) ?? const {},
      ),
      availability: AiAvailability.fromJson(
        (res['availability'] as Map<String, dynamic>?) ??
            (res['usage'] as Map<String, dynamic>?) ??
            const {},
      ),
      provider: (res['provider'] as String?) ?? 'groq',
      fallbackUsed: res['fallback_used'] == true,
    );
  }

  Future<void> saveMemory(String kind, String fact) async {
    await _send('POST', '/v1/memory', body: {'kind': kind, 'fact': fact});
  }

  Future<void> updateConsent({
    bool? aiContextConsent,
    bool? aiSummaryConsent,
    bool? aiFallbackConsent,
    bool? eveningCheckIn,
    String? timeZone,
  }) async {
    await _send(
      'POST',
      '/v1/consent',
      body: {
        'ai_context_consent': ?aiContextConsent,
        'ai_summary_consent': ?aiSummaryConsent,
        'ai_fallback_consent': ?aiFallbackConsent,
        'evening_check_in': ?eveningCheckIn,
        'time_zone': ?timeZone,
      },
    );
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
