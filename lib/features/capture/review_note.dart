import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';

import '../settings/device_profile.dart';
import '../settings/language_examples.dart';
import '../tasks/personal_tasks.dart';

class ReviewNote {
  const ReviewNote(this.source, this.words, this.drafts);
  final CaptureSource source;
  final String words;
  final List<ReviewDraft> drafts;
}

class ReviewedSave {
  const ReviewedSave(this.review, this.saved);
  final ReviewNote review;
  final List<PersonalTask> saved;

  // The server may return the inserted rows in a different order.
  Iterable<PersonalTask> get reminders sync* {
    for (final entry in reminderConfigs) {
      yield entry.task;
    }
  }

  Iterable<({PersonalTask task, ReminderConfig config})>
  get reminderConfigs sync* {
    // Consume unreminded twins too. The deadline may pass during the write,
    // so match the confirmed values without re-running form validation.
    final rows = matchReviewedRows([
      for (final d in review.drafts)
        TaskDraft(
          d.title.trim(),
          notes: d.notes,
          date: d.time == null ? d.day : null,
          instant: d._instant,
        ),
    ], saved);
    for (final (i, draft) in review.drafts.indexed) {
      final expected = draft._instant;
      final matched = rows[i];
      if (draft.remind && expected != null && matched != null) {
        final cfg =
            draft.reminderConfig?.copyWith(at: expected) ??
            ReminderConfig(at: expected);
        yield (task: matched, config: cfg);
      }
    }
  }
}

/// An incomplete draft may have a clock time without a day. A saved task cannot.
class ReviewDraft {
  const ReviewDraft(
    this.title, {
    this.notes,
    this.day,
    this.time,
    this.dayUnclear = false,
    this.hourUnclear,
    this.remind = false,
    this.reminderConfig,
  });
  final String title;
  final String? notes, day;
  final TimeOfDay? time;
  final bool dayUnclear;
  final int? hourUnclear;
  final bool remind;
  final ReminderConfig? reminderConfig;

  bool get needsDay =>
      day == null && (dayUnclear || time != null || hourUnclear != null);
  bool get needsTime => hourUnclear != null && time == null;

  ReviewDraft answer({
    String? date,
    TimeOfDay? clock,
    bool? reminder,
    ReminderConfig? config,
    bool clearConfig = false,
  }) {
    final nextDay = date ?? day;
    final nextTime = clock ?? time;
    final nextRemind = reminder ?? remind;
    ReminderConfig? nextConfig = clearConfig
        ? null
        : (config ?? reminderConfig);
    if (!nextRemind) {
      nextConfig = null;
    } else if (nextDay != null && nextTime != null) {
      final d = DateTime.parse(nextDay);
      final nextAt = DateTime(
        d.year,
        d.month,
        d.day,
        nextTime.hour,
        nextTime.minute,
      );
      nextConfig = (nextConfig ?? ReminderConfig(at: nextAt)).copyWith(
        at: nextAt,
      );
    }
    return ReviewDraft(
      title,
      notes: notes,
      day: nextDay,
      time: nextTime,
      dayUnclear: dayUnclear,
      hourUnclear: hourUnclear,
      remind: nextRemind,
      reminderConfig: nextConfig,
    );
  }

  DateTime? get _instant {
    if (day == null || time == null) return null;
    final d = DateTime.parse(day!);
    return DateTime(d.year, d.month, d.day, time!.hour, time!.minute);
  }

  String? get problem {
    if (title.trim().isEmpty) return 'Give this task a title.';
    if (needsDay) return 'Choose a day for $title first.';
    if (needsTime) return 'Choose a time for $title first.';
    final at = _instant;
    if (at != null &&
        (calendarDay(at) != day || TimeOfDay.fromDateTime(at) != time)) {
      return 'Choose a valid local time for $title.';
    }
    if (remind && (at == null || !at.isAfter(DateTime.now()))) {
      return 'Choose a future time for $title or turn off Remind me.';
    }
    return null;
  }

  TaskDraft toTask() {
    if (problem != null) throw StateError('Unresolved draft');
    return TaskDraft(
      title.trim(),
      notes: notes,
      date: time == null ? day : null,
      instant: _instant,
    );
  }
}

final _hasWords = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _unclearDay = RegExp(r'\bkal\b|कल|کل|কাল', caseSensitive: false);
final _day = RegExp(r'\b(today|tomorrow)\b', caseSensitive: false);
final _clock = RegExp(
  r'\bat\s+([01]?\d|2[0-3])(?::([0-5]\d))?\s*(am|pm)?\b(?!:)',
  caseSensitive: false,
);
final _baje = RegExp(
  r'\b(1[0-2]|[1-9])\s*(?:baje\b|बजे|بجے)',
  caseSensitive: false,
);

/// Deliberately narrow, local development rules. Preserve unknown words.
List<ReviewDraft> previewDrafts(
  String words,
  String today, {
  String language = 'English',
}) {
  if (!kDebugMode) throw UnsupportedError('Development preview only');
  final example = taskLanguages[language];
  if (example != null && exampleNotes.contains(words.trim())) {
    final unclear = _unclearDay.hasMatch(words);
    return [
      ReviewDraft(
        example.$1,
        day: unclear ? null : tomorrow(today),
        dayUnclear: unclear,
        hourUnclear: 7,
      ),
      ReviewDraft(example.$2, notes: example.$3),
    ];
  }
  final drafts = <ReviewDraft>[];
  for (final part in words.split(
    RegExp(r'\n|,\s*and\s+|।', caseSensitive: false),
  )) {
    final line = part.trim();
    if (!_hasWords.hasMatch(line)) continue;
    var title = line;
    final uncertain = _unclearDay.hasMatch(line);
    final dayWord = _day.firstMatch(line);
    String? date;
    if (!uncertain && dayWord != null) {
      date = dayWord[1]!.toLowerCase() == 'today' ? today : tomorrow(today);
      title = title.replaceFirst(_day, '');
    }
    final clock = _clock.firstMatch(line);
    final hour = clock ?? _baje.firstMatch(line);
    int? question = line.contains('সাতটা') ? 7 : null;
    TimeOfDay? time;
    if (hour != null) {
      final value = int.parse(hour[1]!);
      final minute = clock?[2];
      final period = clock?[3]?.toLowerCase();
      if (period == null && minute == null && value >= 1 && value <= 12) {
        question = value;
        if (clock != null) title = title.replaceFirst(_clock, '');
      } else if (period == null || (value >= 1 && value <= 12)) {
        final h = period == null
            ? value
            : value % 12 + (period == 'pm' ? 12 : 0);
        time = TimeOfDay(hour: h, minute: int.parse(minute ?? '0'));
        title = title.replaceFirst(_clock, '');
      }
    }
    title = title
        .replaceFirst(RegExp(r'[.]$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    drafts.add(
      ReviewDraft(
        _hasWords.hasMatch(title) ? title : line,
        day: date,
        time: time,
        dayUnclear: uncertain,
        hourUnclear: question,
      ),
    );
  }
  return drafts;
}
