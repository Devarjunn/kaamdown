import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../settings/device_profile.dart';
import 'personal_tasks.dart';

typedef TaskEntry = ({TaskDraft draft, ReminderConfig? reminder});

// Compare what the owner would save, including the device-only alert settings.
Object taskDetailsKey(TaskEntry entry) {
  final d = entry.draft;
  final r = entry.reminder;
  return (
    d.title.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase(),
    (d.notes ?? '').trim(),
    d.date,
    d.instant?.millisecondsSinceEpoch,
    r?.at.millisecondsSinceEpoch,
    r?.mode,
    r?.soundUri,
    r?.vibrate,
    r?.snoozeMinutes,
  );
}

class TaskReview {
  const TaskReview(this.current, this.profile);

  final List<PersonalTask> Function() current;
  final DeviceProfile? profile;

  Future<bool> approve(
    BuildContext context,
    List<TaskEntry> entries, {
    String? excludeId,
    bool checkSchedule = false,
  }) async {
    final before = _warnings(context, entries, excludeId, checkSchedule);
    if (before.isEmpty) return true;
    final duplicate = before.any((w) => w.copy);
    final keep = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(duplicate ? 'Save another copy?' : 'Schedule conflict'),
        content: Text(before.map((w) => w.message).join('\n\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              duplicate
                  ? 'Save another'
                  : before.length == 1
                  ? 'Keep both'
                  : 'Keep all',
            ),
          ),
        ],
      ),
    );
    // A refresh while the dialog was open invalidates the earlier choice.
    return context.mounted &&
        keep == true &&
        listEquals(
          before,
          _warnings(context, entries, excludeId, checkSchedule),
        );
  }

  List<({bool copy, String message, String match})> _warnings(
    BuildContext context,
    List<TaskEntry> entries,
    String? excludeId,
    bool checkSchedule,
  ) {
    final seen = <Object, String>{};
    final slots = <int, List<String>>{};
    final warnings = <({bool copy, String message, String match})>[];
    void include(TaskEntry entry, String id, bool pending) {
      final draft = entry.draft;
      final key = taskDetailsKey(entry);
      final previous = seen[key];
      final at = draft.instant?.millisecondsSinceEpoch;
      final others = checkSchedule && at != null
          ? slots.putIfAbsent(at, () => [])
          : null;
      if (pending && previous != null) {
        warnings.add((
          copy: true,
          message:
              '“${draft.title}” already has the same details. Saving will keep both copies.',
          match: previous,
        ));
      } else if (pending && others != null && others.isNotEmpty) {
        warnings.add((
          copy: false,
          message:
              '${draft.day} · ${draft.time!.format(context)}\n${draft.title} overlaps with ${others.join(', ')}',
          match: others.join('|'),
        ));
      }
      seen[key] = id;
      others?.add(draft.title);
    }

    for (final row in current()) {
      if (row.done || row.id == excludeId) continue;
      include(
        (draft: row.draft, reminder: profile?.configFor(row.id)),
        '${row.id}:${row.updatedAt}',
        false,
      );
    }
    for (final (i, entry) in entries.indexed) {
      include(entry, 'draft-$i', true);
    }
    return warnings;
  }
}
