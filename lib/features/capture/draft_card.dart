import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/paper_page.dart';
import '../../shared/writing_direction.dart';
import '../mascot/mascot_widget.dart';
import '../settings/device_profile.dart';
import '../settings/reminder_control.dart';
import '../tasks/personal_tasks.dart';
import '../tasks/task_deadline.dart';
import 'review_note.dart';

class DraftCard extends StatelessWidget {
  const DraftCard({
    required this.draft,
    required this.editing,
    required this.onEdit,
    required this.onChange,
    required this.onRemove,
    super.key,
  });
  final ReviewDraft draft;
  final bool editing;
  final ValueChanged<bool> onEdit;
  final ValueChanged<ReviewDraft> onChange;
  final VoidCallback onRemove;

  Future<void> _pickDate(BuildContext context) async {
    final day = await pickDay(context, draft.day);
    if (day != null && context.mounted) onChange(draft.answer(date: day));
  }

  Future<void> _pickTime(BuildContext context) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: draft.hourUnclear!, minute: 0),
    );
    if (time != null && context.mounted) onChange(draft.answer(clock: time));
  }

  Widget _question(
    BuildContext context,
    String question,
    List<Widget> options,
  ) => Container(
    decoration: HoneyPot.paper(
      context,
      12,
    ).copyWith(color: HoneyPot.honey.withValues(alpha: .22)),
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 10,
          children: [
            const MascotWidget(
              state: MascotState.confused,
              size: 40,
              interactive: false,
            ),
            Expanded(child: Text(question, style: HoneyPot.type(18, 800))),
          ],
        ),
        Wrap(spacing: 8, runSpacing: 8, children: options),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final yesterday = calendarDay(DateTime(now.year, now.month, now.day - 1));
    final next = tomorrow(calendarDay(now));
    final hour = draft.hourUnclear;
    final schedule = [
      if (draft.day != null)
        dayLabel(draft.day!)
      else if (draft.needsDay)
        'Day not set'
      else
        'No date or time',
      if (draft.time != null) draft.time!.format(context),
    ].join(' · ');
    return Container(
      decoration: HoneyPot.paper(context, 14),
      padding: const EdgeInsets.all(14),
      child: editing
          ? _DraftEditor(
              draft,
              onApply: onChange,
              onCancel: () => onEdit(false),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(
                  draft.title,
                  textDirection: writingDirection(draft.title),
                  style: HoneyPot.type(19, 750),
                ),
                if (draft.notes != null)
                  Text(
                    draft.notes!,
                    textDirection: writingDirection(draft.notes!),
                    style: HoneyPot.type(
                      15,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                Semantics(
                  button: true,
                  label: 'Edit date and time: $schedule',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onEdit(true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        spacing: 6,
                        children: [
                          Icon(
                            Icons.event_outlined,
                            size: 17,
                            color: HoneyPot.mutedInk(context),
                          ),
                          Expanded(
                            child: Text(
                              schedule,
                              style: HoneyPot.type(15, 650),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ReminderControl(
                  day: draft.day,
                  time: draft.time,
                  selected: draft.remind ? draft.time : null,
                  config: draft.reminderConfig,
                  onConfigChange: (cfg) => onChange(
                    draft.answer(
                      reminder: cfg != null,
                      config: cfg,
                      clearConfig: cfg == null,
                    ),
                  ),
                  onChange: (time) =>
                      onChange(draft.answer(reminder: time != null)),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PaperButton(
                      'Edit',
                      subtle: true,
                      onPressed: () => onEdit(true),
                    ),
                    PaperButton('Remove', link: true, onPressed: onRemove),
                  ],
                ),
                if (draft.needsDay)
                  _question(context, 'Which day did you mean?', [
                    PaperButton(
                      'Yesterday · ${dayLabel(yesterday)}',
                      onPressed: () => onChange(draft.answer(date: yesterday)),
                    ),
                    PaperButton(
                      'Tomorrow · ${dayLabel(next)}',
                      onPressed: () => onChange(draft.answer(date: next)),
                    ),
                    PaperButton(
                      'Pick date',
                      onPressed: () => _pickDate(context),
                    ),
                  ])
                else if (draft.needsTime && hour != null)
                  _question(context, 'Morning or evening?', [
                    for (final offset in [0, 12])
                      PaperButton(
                        '$hour ${offset == 0 ? 'AM' : 'PM'}',
                        onPressed: () => onChange(
                          draft.answer(
                            clock: TimeOfDay(
                              hour: hour % 12 + offset,
                              minute: 0,
                            ),
                          ),
                        ),
                      ),
                    PaperButton('Other', onPressed: () => _pickTime(context)),
                  ]),
              ],
            ),
    );
  }
}

class _DraftEditor extends StatefulWidget {
  const _DraftEditor(
    this.draft, {
    required this.onApply,
    required this.onCancel,
  });
  final ReviewDraft draft;
  final ValueChanged<ReviewDraft> onApply;
  final VoidCallback onCancel;

  @override
  State<_DraftEditor> createState() => _DraftEditorState();
}

class _DraftEditorState extends State<_DraftEditor>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late final _title = TextEditingController(text: widget.draft.title);
  late final _notes = TextEditingController(text: widget.draft.notes);
  late String? _day = widget.draft.day;
  late TimeOfDay? _time = widget.draft.time;
  late bool _remind = widget.draft.remind;
  late ReminderConfig? _config = widget.draft.reminderConfig;
  late bool _askDay = widget.draft.needsDay;
  late int? _askHour = widget.draft.needsTime ? widget.draft.hourUnclear : null;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _changeDeadline(String? day, TimeOfDay? time, {bool clear = false}) {
    setState(() {
      _day = day;
      _time = time;
      if (day == null || time == null) _remind = false;
      if (clear || day != null) _askDay = false;
      if (clear || time != null) _askHour = null;
      _error = null;
    });
  }

  void _apply() {
    final notes = _notes.text.trim();
    final value = ReviewDraft(
      _title.text.trim(),
      notes: notes.isEmpty ? null : notes,
      day: _day,
      time: _time,
      dayUnclear: _askDay,
      hourUnclear: _askHour,
      remind: _remind && _day != null && _time != null,
      reminderConfig: _remind && _day != null && _time != null ? _config : null,
    );
    if (value.title.isEmpty || (_day == null && _time != null)) {
      setState(() => _error = value.problem);
      return;
    }
    widget.onApply(value);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Text('Edit task', style: HoneyPot.type(19, 800)),
        PaperField('Task', _title, enabled: true, autoDirection: true),
        TaskDeadline(
          day: _day,
          time: _time,
          reschedule: false,
          onChange: _changeDeadline,
          onClearSuggestion: _askDay || _askHour != null
              ? (day) => _changeDeadline(day, null, clear: true)
              : null,
        ),
        ReminderControl(
          day: _day,
          time: _time,
          selected: _remind && _day != null && _time != null ? _time : null,
          config: _config,
          onConfigChange: (cfg) => setState(() {
            _config = cfg;
            _remind = cfg != null;
          }),
          onChange: (time) => setState(() => _remind = time != null),
        ),
        PaperField(
          'Notes',
          _notes,
          enabled: true,
          lines: 3,
          autoDirection: true,
        ),
        if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            PaperButton('Cancel', onPressed: widget.onCancel),
            PaperButton('Apply edit', highlighted: true, onPressed: _apply),
          ],
        ),
      ],
    );
  }
}
