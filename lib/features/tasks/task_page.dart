import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/paper_page.dart';
import '../../shared/writing_direction.dart';
import '../settings/device_profile.dart';
import '../settings/reminder_control.dart';
import 'personal_tasks.dart';
import 'task_change.dart';
import 'task_deadline.dart';
import 'task_review.dart';

/// Opens a native bottom sheet for ordinary task details, or a full page
/// when notes are long, text scaling is large, or screen height is compact.
Future<void> showTaskDetails(
  BuildContext context,
  PersonalTask task, {
  VoidCallback? onEdit,
  VoidCallback? onReschedule,
  VoidCallback? onToggle,
  Future<void> Function()? onDelete,
}) {
  final notesLength = task.notes?.length ?? 0;
  final large = HoneyPot.largeText(context);
  final short = MediaQuery.heightOf(context) < 620;
  if (large || short || notesLength > 260) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TaskDetails(
          task,
          onEdit: onEdit,
          onReschedule: onReschedule,
          onToggle: onToggle,
          onDelete: onDelete,
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          20 + MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: _TaskDetailsContent(
          task: task,
          onEdit: onEdit == null
              ? null
              : () {
                  Navigator.pop(sheetContext);
                  onEdit();
                },
          onReschedule: onReschedule == null
              ? null
              : () {
                  Navigator.pop(sheetContext);
                  onReschedule();
                },
          onToggle: onToggle == null
              ? null
              : () {
                  Navigator.pop(sheetContext);
                  onToggle();
                },
          onDelete: onDelete == null
              ? null
              : () async {
                  Navigator.pop(sheetContext);
                  await onDelete();
                },
        ),
      ),
    ),
  );
}

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    this.checks,
    required this.tasks,
    required this.initialDay,
    this.task,
    this.initialReminder,
    this.initialConfig,
    this.reschedule = false,
    super.key,
  });
  final PersonalTasks tasks;
  final TaskReview? checks;
  final PersonalTask? task;
  final DateTime? initialReminder;
  final ReminderConfig? initialConfig;
  final String? initialDay;
  final bool reschedule;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  late final _title = TextEditingController(text: widget.task?.title);
  late final _notes = TextEditingController(text: widget.task?.notes);
  late String? _day = widget.initialDay;
  late TimeOfDay? _time = widget.task?.time;
  late TimeOfDay? _reminder = widget.initialReminder == null
      ? null
      : TimeOfDay.fromDateTime(widget.initialReminder!.toLocal());
  late ReminderConfig? _reminderConfig = widget.initialConfig;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Delete this task?'),
        content: Text(
          '“${widget.task!.title}” will be permanently removed from your list.',
        ),
        actions: [
          PaperButton(
            'Keep task',
            onPressed: () => Navigator.pop(context, false),
          ),
          PaperButton('Delete', onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (mounted && confirmed == true) await _write(null);
  }

  void _save() {
    if (_saving) return;
    final title = _title.text.trim();
    final notes = _notes.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Give this task a title.');
      return;
    }
    DateTime? instant;
    final time = _time;
    final day = _day;
    if (time != null) {
      if (day == null) {
        setState(() => _error = 'Choose a date for this time.');
        return;
      }
      // Preserve the exact instant on a notes-only edit, even during a clock change.
      if (widget.task?.day == day && widget.task?.time == time) {
        instant = widget.task!.draft.instant;
      } else {
        final date = DateTime.parse(day);
        instant = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
        if (calendarDay(instant) != day ||
            TimeOfDay.fromDateTime(instant) != time) {
          setState(
            () => _error =
                'This local time does not exist. Choose a different time.',
          );
          return;
        }
      }
    }
    DateTime? reminder;
    if (instant != null && _reminder != null) {
      final previous = widget.initialReminder?.toLocal();
      if (previous != null &&
          calendarDay(previous) == day &&
          TimeOfDay.fromDateTime(previous) == _reminder) {
        reminder = previous;
      } else {
        reminder = _reminder == time ? instant : onTaskDay(day!, _reminder!);
      }
      if (reminder == null ||
          (!reminder.isAfter(DateTime.now()) &&
              reminder.millisecondsSinceEpoch !=
                  widget.initialReminder?.millisecondsSinceEpoch)) {
        setState(
          () => _error = 'Choose a future reminder time or turn off Remind me.',
        );
        return;
      }
    }
    _write(
      TaskDraft(
        title,
        notes: notes.isEmpty ? null : notes,
        date: instant == null ? day : null,
        instant: instant,
      ),
      reminder: reminder,
    );
  }

  Future<void> _write(TaskDraft? draft, {DateTime? reminder}) async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    final before = widget.task;
    try {
      final finalConfig = reminder == null
          ? null
          : (_reminderConfig ?? ReminderConfig(at: reminder)).copyWith(
              at: reminder,
            );
      final checks = widget.checks;
      if (draft != null &&
          checks != null &&
          !await checks.approve(context, [
            (draft: draft, reminder: finalConfig),
          ], excludeId: before?.id)) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      if (!mounted) return;
      PersonalTask? saved;
      if (draft == null) {
        await widget.tasks.delete(before!);
      } else if (before == null) {
        saved = await widget.tasks.add(draft);
      } else {
        saved = await widget.tasks.edit(before, draft);
      }
      if (mounted) {
        Navigator.pop(
          context,
          TaskChange(
            before,
            saved,
            previousReminder: widget.initialReminder,
            reminder: reminder,
            previousConfig: widget.initialConfig,
            reminderConfig: finalConfig,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is UncertainSave
            ? UncertainSave.message
            : draft == null
            ? 'Deletion not confirmed. Check your list before trying again.'
            : 'Save not confirmed. Your draft is here. Check your connection and whether the task changed before retrying.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.task != null;
    return PopScope<TaskChange>(
      canPop: !_saving,
      child: PaperPage(
        editing ? 'Edit task' : 'Add task',
        'Private · Only you',
        children: [
          PaperField('Task', _title, enabled: !_saving, autoDirection: true),
          IgnorePointer(
            ignoring: _saving,
            child: TaskDeadline(
              day: _day,
              time: _time,
              reschedule: widget.reschedule,
              onChange: (day, time) => setState(() {
                if (day == null || time == null) {
                  _reminder = null;
                  _reminderConfig = null;
                } else if (_reminder != null && _time != time) {
                  _reminder = time;
                }
                _day = day;
                _time = time;
                _error = null;
              }),
            ),
          ),
          if (ProfileScope.of(context) != null)
            IgnorePointer(
              ignoring: _saving,
              child: ReminderControl(
                day: _day,
                time: _time,
                custom: true,
                selected: _reminder,
                config: _reminderConfig,
                onConfigChange: (cfg) => setState(() {
                  _reminderConfig = cfg;
                  _reminder = cfg == null
                      ? null
                      : TimeOfDay.fromDateTime(cfg.at);
                  _error = null;
                }),
                onChange: (clock) => setState(() {
                  _reminder = clock;
                  _error = null;
                }),
              ),
            ),
          PaperField(
            'Notes',
            _notes,
            lines: 3,
            enabled: !_saving,
            autoDirection: true,
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: HoneyPot.type(
                  16,
                  700,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          if (_saving)
            const LinearProgressIndicator()
          else ...[
            PaperButton(
              editing ? 'Save changes' : 'Save task',
              mic: true,
              onPressed: _save,
            ),
            PaperButton('Cancel', onPressed: () => Navigator.pop(context)),
            if (editing)
              PaperButton('Delete task', link: true, onPressed: _delete),
          ],
        ],
      ),
    );
  }
}

class TaskDetails extends StatelessWidget {
  const TaskDetails(
    this.task, {
    this.onEdit,
    this.onReschedule,
    this.onToggle,
    this.onDelete,
    super.key,
  });
  final PersonalTask task;
  final VoidCallback? onEdit, onReschedule, onToggle;
  final Future<void> Function()? onDelete;

  @override
  Widget build(BuildContext context) => PaperPage(
    'Task details',
    'Private · Only you',
    compactHeader: true,
    headerAction: IconButton(
      tooltip: 'Back',
      color: HoneyPot.vanilla,
      onPressed: () => Navigator.pop(context),
      icon: const Icon(Icons.close),
    ),
    children: [
      _TaskDetailsContent(
        task: task,
        onEdit: onEdit == null
            ? null
            : () {
                Navigator.pop(context);
                onEdit!();
              },
        onReschedule: onReschedule == null
            ? null
            : () {
                Navigator.pop(context);
                onReschedule!();
              },
        onToggle: onToggle == null
            ? null
            : () {
                Navigator.pop(context);
                onToggle!();
              },
        onDelete: onDelete == null
            ? null
            : () async {
                Navigator.pop(context);
                await onDelete!();
              },
      ),
      PaperButton(
        'Back',
        subtle: true,
        onPressed: () => Navigator.pop(context),
      ),
    ],
  );
}

class _TaskDetailsContent extends StatelessWidget {
  const _TaskDetailsContent({
    required this.task,
    this.onEdit,
    this.onReschedule,
    this.onToggle,
    this.onDelete,
  });
  final PersonalTask task;
  final VoidCallback? onEdit, onReschedule, onToggle;
  final Future<void> Function()? onDelete;

  @override
  Widget build(BuildContext context) {
    final profile = ProfileScope.of(context);
    final reminder = profile?.reminderFor(task.id);
    final when = [
      task.day == null ? 'No date set' : dayLabel(task.day!),
      if (task.time != null) task.time!.format(context),
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: task.done
                    ? HoneyPot.honey
                    : HoneyPot.softSurface(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                task.done ? 'Done' : 'Open',
                style: HoneyPot.type(
                  12,
                  750,
                  color: task.done ? HoneyPot.teal : HoneyPot.ink(context),
                ),
              ),
            ),
            Text(
              'Private · Only you',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
          ],
        ),
        Text(
          task.title,
          textDirection: task.direction,
          style: HoneyPot.type(22, 750, height: 1.25),
        ),
        Row(
          spacing: 8,
          children: [
            Icon(
              Icons.event_outlined,
              size: 18,
              color: HoneyPot.mutedInk(context),
            ),
            Expanded(
              child: Text(
                when,
                style: HoneyPot.type(
                  15,
                  600,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            ),
          ],
        ),
        if (reminder != null)
          Row(
            spacing: 8,
            children: [
              Icon(
                Icons.notifications_outlined,
                size: 18,
                color: HoneyPot.mutedInk(context),
              ),
              Expanded(
                child: Text(
                  'Reminder · ${TimeOfDay.fromDateTime(reminder.toLocal()).format(context)}',
                  style: HoneyPot.type(
                    14,
                    600,
                    color: HoneyPot.mutedInk(context),
                  ),
                ),
              ),
            ],
          ),
        if (task.notes != null && task.notes!.trim().isNotEmpty) ...[
          Divider(height: 1, color: HoneyPot.dividerColor(context)),
          Text(
            'Notes',
            style: HoneyPot.type(14, 700, color: HoneyPot.mutedInk(context)),
          ),
          Text(
            task.notes!,
            textDirection: writingDirection(task.notes!),
            style: HoneyPot.type(16, 500),
          ),
        ],
        if (onToggle != null || onEdit != null || onReschedule != null) ...[
          Divider(height: 1, color: HoneyPot.dividerColor(context)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onToggle != null)
                PaperButton(
                  task.done ? 'Reopen' : 'Mark done',
                  highlighted: !task.done,
                  horizontalPadding: 14,
                  onPressed: onToggle!,
                ),
              if (onEdit != null)
                PaperButton(
                  'Edit',
                  subtle: true,
                  horizontalPadding: 14,
                  onPressed: onEdit!,
                ),
              if (onReschedule != null && !task.done)
                PaperButton(
                  'Reschedule',
                  subtle: true,
                  horizontalPadding: 14,
                  onPressed: onReschedule!,
                ),
              if (onDelete != null)
                PaperButton('Delete', link: true, onPressed: () => onDelete!()),
            ],
          ),
        ],
      ],
    );
  }
}
