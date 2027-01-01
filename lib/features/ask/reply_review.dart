import 'dart:convert';

import 'ask_client.dart';
import 'router/intent_guard.dart';
import 'router/router_calendar.dart';
import 'router/router_normalize.dart';

const _review = {
  'English': 'Please review the suggestions before confirming.',
  'Hindi': 'पुष्टि से पहले सुझाव जाँच लें। अभी कोई बदलाव नहीं हुआ है।',
  'Bengali': 'নিশ্চিত করার আগে খসড়াগুলি দেখে নিন। এখনও কিছু বদলায়নি।',
  'Tamil': 'உறுதிப்படுத்தும் முன் பரிந்துரைகளைப் பாருங்கள். இன்னும் மாற்றம் செய்யப்படவில்லை.',
  'Urdu': 'تصدیق سے پہلے تجاویز دیکھیں۔ ابھی کوئی تبدیلی نہیں ہوئی۔',
  'Marathi': 'पुष्टी करण्यापूर्वी सूचना तपासा.',
  'Gujarati': 'પુષ્ટિ કરતાં પહેલાં સૂચનો તપાસો.',
  'Kannada': 'ದೃಢೀಕರಿಸುವ ಮೊದಲು ಸಲಹೆಗಳನ್ನು ಪರಿಶೀಲಿಸಿ.',
  'Malayalam': 'സ്ഥിരീകരിക്കുന്നതിന് മുമ്പ് നിർദേശങ്ങൾ പരിശോധിക്കുക.',
  'Telugu': 'నిర్ధారించే ముందు సూచనలను తనిఖీ చేయండి.',
  'Punjabi': 'ਪੁਸ਼ਟੀ ਕਰਨ ਤੋਂ ਪਹਿਲਾਂ ਸੁਝਾਅ ਵੇਖੋ।',
  'Odia': 'ନିଶ୍ଚିତ କରିବା ପୂର୍ବରୁ ପ୍ରସ୍ତାବଗୁଡ଼ିକୁ ଯାଞ୍ଚ କରନ୍ତୁ।',
  'Assamese': 'নিশ্চিত কৰাৰ আগতে পৰামৰ্শবোৰ চাওক।',
};

String reviewMessage(String language) =>
    _review[language] ?? _review['English']!;

List<AiDraftTask> distinctDrafts(
  List<AiDraftTask> tasks,
  String text,
  String? localDate,
) {
  if (RegExp(
    r'\b(?:twice|separate copies|two copies|duplicate|two identical|repeat it)\b',
    caseSensitive: false,
  ).hasMatch(text)) {
    return tasks;
  }
  final seen = <String>{};
  final today = CivilDate.parseStrict(localDate ?? '');
  return tasks.where((d) {
    final day = switch (d.dateExpression) {
      'today' => localDate,
      'tomorrow' => today?.addDays(1).toIso() ?? 'tomorrow',
      _ => d.dateExpression,
    };
    final questions = [
      for (final q in d.clarifications)
        jsonEncode([
          q.field,
          q.question.trim(),
          q.inputType,
          q.options.toList()..sort(),
        ]),
    ]..sort();
    return seen.add(
      jsonEncode([
        d.title.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase(),
        d.notes?.trim() ?? '',
        day,
        d.time,
        d.reminderType ?? 'none',
        questions,
      ]),
    );
  }).toList();
}

// Recheck single-card intent after removing repeated model output. A cached or
// older gateway can still have guessed a time or offered expired choices.
AiDraftTask? _reviewSingle(AiDraftTask draft, String text, String? localTime) {
  if (negativeReminder.hasMatch(text)) {
    draft = draft.copyWith(
      clearReminderType: true,
      clarifications: draft.clarifications
          .where((q) => q.field != 'reminder_type')
          .toList(),
    );
    text = text
        .replaceAll(negativeReminder, '')
        .replaceFirst(RegExp(r'[.,\s]+$'), '');
  }
  final s = text.trim().toLowerCase();
  final match = RegExp(r'\bat (1[0-2]|[1-9])(?: (today|tomorrow))?[.!?]?$')
      .firstMatch(s);
  if (match == null ||
      RegExp(r'\bat \d').allMatches(s).length != 1 ||
      RegExp(
        r'\b(?:morning|afternoon|evening|night|tonight|noon|midnight|subah|shaam|raat)\b|\d\s*[ap]\.?m\b',
      ).hasMatch(s)) {
    return draft;
  }
  final hour = int.parse(match[1]!) % 12;
  final explicitDay = RegExp(r'\b(today|tomorrow)\b').firstMatch(s)?[1];
  final day = explicitDay ?? draft.dateExpression;
  final now = day == 'today' ? parseClockMinutes(localTime) : null;
  final options = [
    for (final h in [hour, hour + 12])
      if (now == null || h * 60 > now) formatMinutes(h * 60),
  ];
  if (options.isEmpty) return null;
  final fixed = options.length == 1 && explicitDay == 'today';
  return draft.copyWith(
    dateExpression: day,
    time: fixed ? options.first : null,
    clearTime: !fixed,
    clarifications: [
      for (final q in draft.clarifications)
        if (q.field != 'time' && (explicitDay == null || q.field != 'date')) q,
      if (!fixed)
        AiClarification(
          field: 'time',
          inputType: 'single_choice',
          question: 'Which time did you mean?',
          options: options,
        ),
      if (day == null && !draft.clarifications.any((q) => q.field == 'date'))
        const AiClarification(
          field: 'date',
          inputType: 'single_choice',
          question: 'Which day did you mean?',
          options: ['today', 'tomorrow'],
        ),
    ],
  );
}

// Do not give the model authority to report that a draft was committed.
AiReply reviewAssistantReply(
  AiReply reply, {
  required String text,
  required String intent,
  required String language,
  String? localDate,
  String? localTime,
}) {
  if (requestsTaskRemoval(text)) {
    return AiReply(message: manualRemovalMessage(language));
  }
  final readOnly = intent == 'summary' || asksForInformation(text);
  var tasks = readOnly || intent == 'edit' || isMoveCommand(text)
      ? const <AiDraftTask>[]
      : distinctDrafts(reply.tasks, text, localDate);
  final proposals = readOnly || intent == 'extract' || isMoveCommand(text)
      ? const <AiProposal>[]
      : reply.proposals;
  if (tasks.length == 1 && proposals.isEmpty) {
    final card = _reviewSingle(tasks.single, text, localTime);
    if (card == null) {
      return const AiReply(
        message:
            'Both times have passed. Which future date and time should I use?',
      );
    }
    tasks = [card];
  }
  final hasChanges = tasks.isNotEmpty || proposals.isNotEmpty;
  var message = reply.message
      .replaceAll(RegExp(r'\s*[\[(]t\d{1,2}[\])]'), '')
      .replaceAll(RegExp(r'\bt(?:[1-9]|1\d|20)\b'), '')
      .trim();
  final claimsSave = RegExp(
    r'\b(?:created|saved|updated|rescheduled|deleted|added|completed|moved)\b|तैयार कर दिया|बना दि|बनाए गए|बनाया गया|सेव कर|जोड़ दि|তৈরি করা হলো|তৈরি করেছি|যোগ করা হয়েছে|சேமித்த|உருவாக்கப்பட்ட|محفوظ کر',
    caseSensitive: false,
  );
  final mismatch = switch (language) {
    'Hindi' || 'Marathi' => !RegExp(r'[\u0900-\u097f]').hasMatch(message),
    'Bengali' || 'Assamese' => !RegExp(r'[\u0980-\u09ff]').hasMatch(message),
    'Gujarati' => !RegExp(r'[\u0a80-\u0aff]').hasMatch(message),
    'Punjabi' => !RegExp(r'[\u0a00-\u0a7f]').hasMatch(message),
    'Odia' => !RegExp(r'[\u0b00-\u0b7f]').hasMatch(message),
    'Telugu' => !RegExp(r'[\u0c00-\u0c7f]').hasMatch(message),
    'Kannada' => !RegExp(r'[\u0c80-\u0cff]').hasMatch(message),
    'Malayalam' => !RegExp(r'[\u0d00-\u0d7f]').hasMatch(message),
    'Tamil' => !RegExp(r'[\u0b80-\u0bff]').hasMatch(message),
    'Urdu' => !RegExp(r'[\u0600-\u06ff]').hasMatch(message),
    _ => false,
  };
  if (hasChanges &&
      (claimsSave.hasMatch(message) ||
          mismatch ||
          message.isEmpty ||
          tasks.length < reply.tasks.length)) {
    message = reviewMessage(language);
  } else if (!hasChanges &&
      ((readOnly && (reply.proposals.isNotEmpty || reply.tasks.isNotEmpty)) ||
          RegExp(
            r'\b(?:i have|i.ve|i just|successfully|already)\s+(?:saved|added|changed|deleted|moved|created|completed)\b',
            caseSensitive: false,
          ).hasMatch(message))) {
    message = 'No changes were made. Please ask again with the task name.';
  }
  return AiReply(
    message: message,
    tasks: tasks,
    proposals: proposals,
    memorySuggestions: reply.memorySuggestions,
  );
}

// Resolve a selected clock option in a pending batch without regenerating
// unrelated drafts. Never infer a target when several cards match.
List<AiDraftTask>? resolveTimeAnswer(List<AiDraftTask> drafts, String text) {
  final s = normalizeShadow(text).toLowerCase();
  if (drafts.isEmpty ||
      requestsTaskRemoval(s) ||
      asksForInformation(s) ||
      RegExp(
        r"\b(?:today|tomorrow|kal|cancel|not|nahi|change the day|don't|instead of|and|also|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b|আগামীকাল|আজ|\?",
      ).hasMatch(s)) {
    return null;
  }
  final match = RegExp(
    r'(?:(morning|evening|sondhye|sondhay|sondha|sokale|subah|shaam|সন্ধ্যায়|সকালে)\s+)?\b(1[0-2]|[1-9])(?::([0-5]\d))?\s*(am|pm|tay|baje|টায়|টায়|টা)?',
  ).allMatches(s).toList();
  if (match.length != 1) return null;
  final m = match.single;
  if (m[1] != null && (m[4] == 'am' || m[4] == 'pm')) return null;
  final period = m[1] ?? m[4];
  if (period == null || ['tay', 'baje', 'টায়', 'টায়', 'টা'].contains(period)) {
    return null;
  }
  final pm = [
    'evening',
    'sondhye',
    'sondhay',
    'sondha',
    'shaam',
    'সন্ধ্যায়',
    'pm',
  ].contains(period);
  final time = formatMinutes(
    (int.parse(m[2]!) % 12 + (pm ? 12 : 0)) * 60 + int.parse(m[3] ?? '0'),
  );
  final target = s.substring(0, m.start).trim();
  final choices = drafts.where((d) {
    if (!d.clarifications.any(
      (c) => c.field == 'time' && c.options.contains(time),
    )) {
      return false;
    }
    if (target.isEmpty ||
        ['at', 'make it', 'change it to', 'move it to'].contains(target)) {
      return true;
    }
    final title = d.title.toLowerCase();
    final words = target
        .split(RegExp(r'\s+'))
        .where(
          (w) =>
              w.length >= 3 &&
              !const {
                'the',
                'change',
                'move',
                'make',
                'for',
                'please',
                'task',
                'call',
              }.contains(w),
        );
    return words.any(
      (w) =>
          title.contains(w) ||
          (w == 'doctor' && title.contains('ডাক্তার')) ||
          (w == 'book' && title.contains('বই')),
    );
  }).toList();
  if (choices.length != 1) return null;
  return [
    for (final d in drafts)
      if (d == choices.single)
        d.copyWith(
          time: time,
          clarifications: d.clarifications
              .where((c) => c.field != 'time')
              .toList(),
        )
      else
        d,
  ];
}
