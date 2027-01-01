import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/writing_direction.dart';
import '../settings/device_profile.dart';
import '../settings/reminder_control.dart';
import 'personal_tasks.dart';
import 'task_change.dart';
import 'task_deadline.dart';
import 'task_review.dart';

/// Opens the compact native quick-entry bottom sheet (UI-05).
/// Returns a [TaskChange] when a task was saved, or null if dismissed.
/// Call [onOpenMultiline] to hand off multiline typed-note entry to batch review.
Future<TaskChange?> showQuickCreateSheet(
  BuildContext context, {
  required PersonalTasks tasks,
  TaskReview? checks,
  required String? initialDay,
  TimeOfDay? initialTime,
  VoidCallback? onOpenMultiline,
  VoidCallback? onOpenFullEditor,
}) => showModalBottomSheet<TaskChange>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  enableDrag: true,
  builder: (_) => _QuickCreateSheet(
    checks: checks,
    tasks: tasks,
    initialDay: initialDay,
    initialTime: initialTime,
    onOpenMultiline: onOpenMultiline,
    onOpenFullEditor: onOpenFullEditor,
  ),
);

class _QuickCreateSheet extends StatefulWidget {
  const _QuickCreateSheet({
    this.checks,
    required this.tasks,
    required this.initialDay,
    this.initialTime,
    this.onOpenMultiline,
    this.onOpenFullEditor,
  });

  final PersonalTasks tasks;
  final TaskReview? checks;
  final String? initialDay;
  final TimeOfDay? initialTime;
  final VoidCallback? onOpenMultiline, onOpenFullEditor;

  @override
  State<_QuickCreateSheet> createState() => _QuickCreateSheetState();
}

class _QuickCreateSheetState extends State<_QuickCreateSheet> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  late String? _day = widget.initialDay;
  late TimeOfDay? _time = widget.initialTime;
  TimeOfDay? _reminder;
  ReminderConfig? _reminderConfig;
  late bool _showTime = widget.initialTime != null;
  bool _showNotes = false;
  bool _saving = false;
  String? _error;

  bool get _isDirty =>
      _title.text.trim().isNotEmpty || _notes.text.trim().isNotEmpty;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final chosen = await pickDay(context, _day);
    if (!mounted || chosen == null) return;
    setState(() {
      _day = chosen;
      _error = null;
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _time = picked;
      _day ??= calendarDay(DateTime.now());
      _showTime = true;
      if (_reminder != null) {
        _reminder = picked;
        final base = DateTime.parse(_day!);
        final nextAt = DateTime(
          base.year,
          base.month,
          base.day,
          picked.hour,
          picked.minute,
        );
        _reminderConfig = (_reminderConfig ?? ReminderConfig(at: nextAt))
            .copyWith(at: nextAt);
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _title.text.trim();
    final notes = _notes.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Give this task a title.');
      return;
    }
    if (title.contains('\n')) {
      setState(
        () => _error = 'Use “Write multiple tasks” below to review multi-line notes safely.',
      );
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
    DateTime? reminder;
    if (instant != null && _reminder != null) {
      reminder = _reminder == time ? instant : onTaskDay(day!, _reminder!);
      if (reminder == null || !reminder.isAfter(DateTime.now())) {
        setState(
          () => _error = 'Choose a future reminder time or turn off Remind me.',
        );
        return;
      }
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final draft = TaskDraft(
        title,
        notes: notes.isEmpty ? null : notes,
        date: instant == null ? day : null,
        instant: instant,
      );
      final savedConfig = reminder == null
          ? null
          : (_reminderConfig ?? ReminderConfig(at: reminder)).copyWith(
              at: reminder,
            );
      final checks = widget.checks;
      if (checks != null &&
          !await checks.approve(context, [
            (draft: draft, reminder: savedConfig),
          ])) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      if (!mounted) return;
      final saved = await widget.tasks.add(draft);
      if (!mounted) return;
      Navigator.pop(
        context,
        TaskChange(
          null,
          saved,
          reminder: reminder,
          reminderConfig: savedConfig,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is UncertainSave ? UncertainSave.message : 'Save not confirmed. Your draft is still here. Check your list before retrying.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final todayStr = calendarDay(DateTime.now());
    final tomorrowStr = tomorrow(todayStr);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    Widget chip(String label, bool selected, VoidCallback onTap) => Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? HoneyPot.honey : HoneyPot.softSurface(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: selected
              ? const BorderSide(color: HoneyPot.teal, width: 1.25)
              : HoneyPot.outlineSoft(context),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _saving ? null : onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: HoneyPot.type(
                    14,
                    selected ? 750 : 600,
                    color: selected ? HoneyPot.teal : HoneyPot.ink(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final isCustomDate =
        _day != null && _day != todayStr && _day != tomorrowStr;

    return PopScope<TaskChange>(
      canPop: !_saving && !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('Discard this draft?'),
            content: const Text('Your task hasn’t been saved yet.'),
            actions: [
              PaperButton(
                'Keep editing',
                onPressed: () => Navigator.pop(ctx, false),
              ),
              PaperButton('Discard', onPressed: () => Navigator.pop(ctx, true)),
            ],
          ),
        );
        if (discard == true && context.mounted) Navigator.pop(context);
      },
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _title,
                builder: (_, value, _) => TextField(
                  key: const ValueKey('quick_create_title'),
                  controller: _title,
                  autofocus: true,
                  enabled: !_saving,
                  textDirection: writingDirection(value.text),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  style: HoneyPot.type(18, 650),
                  decoration: InputDecoration(
                    hintText: 'What needs doing?',
                    hintStyle: HoneyPot.type(
                      18,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                    border: InputBorder.none,
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: HoneyPot.dividerColor(context),
                      ),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: HoneyPot.ink(context),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),

              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  chip(
                    'Today',
                    _day == todayStr,
                    () => setState(() => _day = todayStr),
                  ),
                  chip(
                    'Tomorrow',
                    _day == tomorrowStr,
                    () => setState(() => _day = tomorrowStr),
                  ),
                  chip(
                    isCustomDate ? dayLabel(_day!).split(' · ').first : 'Date',
                    isCustomDate,
                    _pickDate,
                  ),
                  chip(
                    'No date',
                    _day == null,
                    () => setState(() {
                      _day = null;
                      _time = null;
                      _reminder = null;
                    }),
                  ),
                ],
              ),

              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: _saving ? null : _pickTime,
                    icon: const Icon(Icons.schedule, size: 18),
                    label: Text(
                      _time == null
                          ? 'Add time'
                          : 'Time · ${_time!.format(context)}',
                    ),
                  ),
                  if (_time != null)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                              _time = null;
                              _reminder = null;
                              _reminderConfig = null;
                              _showTime = false;
                            }),
                      child: const Text('Clear time'),
                    ),
                  TextButton.icon(
                    onPressed: _saving
                        ? null
                        : () => setState(() => _showNotes = !_showNotes),
                    icon: const Icon(Icons.notes, size: 18),
                    label: Text(_showNotes ? 'Hide notes' : 'Add notes'),
                  ),
                ],
              ),

              if ((_showTime || _time != null) &&
                  _day != null &&
                  _time != null &&
                  ProfileScope.of(context) != null)
                ReminderControl(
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
                  }),
                  onChange: (clock) => setState(() => _reminder = clock),
                ),

              if (_showNotes)
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _notes,
                  builder: (_, value, _) => TextField(
                    controller: _notes,
                    enabled: !_saving,
                    minLines: 2,
                    maxLines: 4,
                    textDirection: writingDirection(value.text),
                    style: HoneyPot.type(15, 500),
                    decoration: InputDecoration(
                      labelText: 'Notes',
                      filled: true,
                      fillColor: HoneyPot.groupSurface(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: HoneyPot.outlineSoft(context),
                      ),
                    ),
                  ),
                ),

              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: HoneyPot.type(
                      14,
                      650,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),

              if (_saving)
                const LinearProgressIndicator()
              else ...[
                Divider(height: 1, color: HoneyPot.dividerColor(context)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        'Private · Only you',
                        style: HoneyPot.type(
                          13,
                          500,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    ),
                    PaperButton(
                      'Save',
                      key: const ValueKey('quick_create_save'),
                      highlighted: true,
                      horizontalPadding: 22,
                      onPressed: _save,
                    ),
                  ],
                ),
                if (widget.onOpenMultiline != null ||
                    widget.onOpenFullEditor != null)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    children: [
                      if (widget.onOpenMultiline != null)
                        PaperButton(
                          'Write multiple tasks',
                          link: true,
                          fontSize: 14,
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onOpenMultiline!();
                          },
                        ),
                      if (widget.onOpenFullEditor != null)
                        PaperButton(
                          'Full editor',
                          link: true,
                          fontSize: 14,
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onOpenFullEditor!();
                          },
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
