import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../mascot/mascot_widget.dart';
import 'personal_tasks.dart';

String dayLabel(String day) {
  final date = DateTime.parse(day);
  final label = const DefaultMaterialLocalizations().formatMediumDate(date);
  return '$label · ${date.year}';
}

Future<String?> pickDay(BuildContext context, String? initial) async {
  final date = await showDatePicker(
    context: context,
    initialDate: initial == null ? DateTime.now() : DateTime.parse(initial),
    firstDate: DateTime(1),
    lastDate: DateTime(9999, 12, 31),
  );
  return date == null ? null : calendarDay(date);
}

class TaskDeadline extends StatefulWidget {
  const TaskDeadline({
    required this.day,
    required this.time,
    required this.onChange,
    required this.reschedule,
    this.onClearSuggestion,
    super.key,
  });
  final String? day;
  final TimeOfDay? time;
  final void Function(String?, TimeOfDay?) onChange;
  // An unresolved suggestion can be dismissed even before a value is picked.
  // The argument is the day to keep, or null to discard the whole deadline.
  final ValueChanged<String?>? onClearSuggestion;
  final bool reschedule;

  @override
  State<TaskDeadline> createState() => _TaskDeadlineState();
}

class _TaskDeadlineState extends State<TaskDeadline> {
  late bool _shortcuts = widget.reschedule;

  void _clear(String? keepDay) {
    final clearSuggestion = widget.onClearSuggestion;
    if (clearSuggestion != null) {
      clearSuggestion(keepDay);
    } else {
      widget.onChange(keepDay, null);
    }
  }

  Future<void> _date() async {
    final date = await pickDay(context, widget.day);
    if (mounted && date != null) widget.onChange(date, widget.time);
  }

  Future<void> _time() async {
    final time = await showTimePicker(
      context: context,
      initialTime: widget.time ?? TimeOfDay.now(),
    );
    if (mounted && time != null) widget.onChange(widget.day, time);
  }

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final time = widget.time;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        PaperButton(
          day == null ? 'Choose date' : 'Date · ${dayLabel(day)}',
          onPressed: _date,
        ),
        PaperButton(
          time == null ? 'Choose time' : 'Time · ${time.format(context)}',
          onPressed: _time,
        ),
        if (day == null && time != null)
          Text(
            'Choose a date to go with this time, or clear both.',
            style: HoneyPot.type(
              15,
              700,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            Semantics(
              expanded: _shortcuts,
              child: PaperButton(
                'Reschedule',
                onPressed: () => setState(() => _shortcuts = !_shortcuts),
              ),
            ),
            if (day != null &&
                (time != null || widget.onClearSuggestion != null))
              PaperButton(
                'Clear time',
                link: true,
                onPressed: () => _clear(day),
              ),
            if (day != null || time != null || widget.onClearSuggestion != null)
              PaperButton(
                'Clear date & time',
                link: true,
                onPressed: () => _clear(null),
              ),
          ],
        ),
        if (_shortcuts)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 10,
            children: [
              const MascotWidget(
                state: MascotState.reschedule,
                size: 46,
                interactive: false,
              ),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PaperButton(
                      'Today',
                      onPressed: () =>
                          widget.onChange(calendarDay(DateTime.now()), time),
                    ),
                    PaperButton(
                      'Tomorrow',
                      onPressed: () => widget.onChange(
                        tomorrow(calendarDay(DateTime.now())),
                        time,
                      ),
                    ),
                    PaperButton('Change time', onPressed: _time),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}
