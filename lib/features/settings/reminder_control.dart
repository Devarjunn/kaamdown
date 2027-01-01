import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import 'device_profile.dart';
import 'settings_page.dart';

/// Unified reminder & alarm selector across Personal tasks, Capture drafts,
/// and accepted Shared tasks (V2.5-06).
class ReminderControl extends StatelessWidget {
  const ReminderControl({
    required this.day,
    required this.time,
    required this.selected,
    required this.onChange,
    this.config,
    this.onConfigChange,
    this.custom = false,
    super.key,
  });

  final String? day;
  final TimeOfDay? time, selected;
  final ValueChanged<TimeOfDay?> onChange;
  final ReminderConfig? config;
  final ValueChanged<ReminderConfig?>? onConfigChange;
  final bool custom;

  ReminderConfig _effectiveConfig(DateTime at) {
    final c = config;
    if (c == null) return ReminderConfig(at: at);
    return c.copyWith(at: at);
  }

  void _emit(DateTime? nextAt, {ReminderConfig? nextConfig}) {
    if (nextAt == null) {
      onConfigChange?.call(null);
      onChange(null);
      return;
    }
    final resolved = nextConfig ?? _effectiveConfig(nextAt);
    onConfigChange?.call(resolved);
    onChange(TimeOfDay.fromDateTime(nextAt));
  }

  Future<void> _pickSound(
    BuildContext context,
    DeviceProfile profile,
    ReminderConfig current,
  ) async {
    final sounds = await profile.listAlarmSounds();
    if (!context.mounted) return;
    final picked = await showDialog<AlarmSoundOption>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Alarm sound'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            for (final option in sounds)
              Material(
                color: current.soundUri == option.uri
                    ? HoneyPot.honey.withValues(alpha: 0.35)
                    : HoneyPot.groupSurface(dialogContext),
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pop(dialogContext, option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            option.title,
                            style: HoneyPot.type(15, 650),
                          ),
                        ),
                        if (current.soundUri == option.uri)
                          Icon(Icons.check, color: HoneyPot.ink(dialogContext)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        actions: [
          PaperButton('Cancel', onPressed: () => Navigator.pop(dialogContext)),
        ],
      ),
    );
    if (picked != null && context.mounted) {
      _emit(
        current.at,
        nextConfig: current.copyWith(
          soundUri: picked.uri,
          soundLabel: picked.title,
        ),
      );
    }
  }

  Future<void> _pickSnooze(BuildContext context, ReminderConfig current) async {
    const choices = [5, 10, 15];
    final picked = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Snooze duration'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            for (final mins in choices)
              Material(
                color: current.snoozeMinutes == mins
                    ? HoneyPot.honey.withValues(alpha: 0.35)
                    : HoneyPot.groupSurface(dialogContext),
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pop(dialogContext, mins),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$mins minutes',
                            style: HoneyPot.type(15, 650),
                          ),
                        ),
                        if (current.snoozeMinutes == mins)
                          Icon(Icons.check, color: HoneyPot.ink(dialogContext)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        actions: [
          PaperButton('Cancel', onPressed: () => Navigator.pop(dialogContext)),
        ],
      ),
    );
    if (picked != null && context.mounted) {
      _emit(current.at, nextConfig: current.copyWith(snoozeMinutes: picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ProfileScope.of(context);
    if (profile == null) return const SizedBox.shrink();
    if (!profile.ready) return const Text('Reminder settings unavailable.');
    if (day == null || time == null) {
      return const Text('Set a date and time to add a reminder.');
    }

    final clock = selected;
    final at = clock == null ? null : onTaskDay(day!, clock);
    final activeConfig = at == null ? config : _effectiveConfig(at);

    return Container(
      decoration: HoneyPot.groupedCard(context, radius: 14),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Material(
            color: HoneyPot.groupSurface(context),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                clock == null
                    ? 'Remind me'
                    : 'Remind me at ${clock.format(context)}',
                style: HoneyPot.type(16, 750),
              ),
              value: clock != null,
              onChanged: (value) {
                if (!value) {
                  _emit(null);
                  return;
                }
                final defaultAt = onTaskDay(day!, time!) ?? DateTime.now();
                _emit(defaultAt);
              },
            ),
          ),
          if (clock != null) ...[
            if (custom)
              _SettingTapRow(
                label: 'Reminder time',
                value: clock.format(context),
                icon: Icons.schedule_outlined,
                onTap: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: clock,
                  );
                  if (picked != null && context.mounted) {
                    final nextAt = onTaskDay(day!, picked);
                    if (nextAt != null) {
                      _emit(
                        nextAt,
                        nextConfig: activeConfig?.copyWith(at: nextAt),
                      );
                    } else {
                      onChange(picked);
                    }
                  }
                },
              ),
            if (activeConfig != null) ...[
              Text(
                'Alert type',
                style: HoneyPot.type(
                  13,
                  700,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              for (final kind in ReminderAlertType.values)
                Semantics(
                  selected: activeConfig.mode == kind,
                  button: true,
                  child: Material(
                    color: activeConfig.mode == kind
                        ? HoneyPot.honey.withValues(alpha: 0.28)
                        : HoneyPot.surface(context),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: activeConfig.mode == kind
                            ? HoneyPot.teal
                            : HoneyPot.outlineSoft(context).color,
                        width: activeConfig.mode == kind ? 1.5 : 1.0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _emit(
                        activeConfig.at,
                        nextConfig: activeConfig.copyWith(mode: kind),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          spacing: 10,
                          children: [
                            Icon(
                              activeConfig.mode == kind
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              size: 20,
                              color: HoneyPot.ink(context),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 2,
                                children: [
                                  Text(
                                    kind.label,
                                    style: HoneyPot.type(15, 750),
                                  ),
                                  Text(
                                    kind.description,
                                    style: HoneyPot.type(
                                      13,
                                      500,
                                      color: HoneyPot.mutedInk(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (activeConfig.mode == ReminderAlertType.alarm) ...[
                _SettingTapRow(
                  label: 'Alarm sound',
                  value: activeConfig.soundLabel,
                  icon: Icons.music_note_outlined,
                  onTap: () => _pickSound(context, profile, activeConfig),
                ),
                Material(
                  color: HoneyPot.groupSurface(context),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Vibration', style: HoneyPot.type(15, 650)),
                    value: activeConfig.vibrate,
                    onChanged: (value) => _emit(
                      activeConfig.at,
                      nextConfig: activeConfig.copyWith(vibrate: value),
                    ),
                  ),
                ),
                _SettingTapRow(
                  label: 'Snooze duration',
                  value: '${activeConfig.snoozeMinutes} minutes',
                  icon: Icons.snooze_outlined,
                  onTap: () => _pickSnooze(context, activeConfig),
                ),
                if (!profile.exactAllowed) ...[
                  Text(
                    'Exact alarm access is off on Android. Without it, Android triggers a standard reminder instead of a ringing alarm.',
                    style: HoneyPot.type(
                      13,
                      600,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  PaperButton(
                    'Allow exact alarms',
                    link: true,
                    onPressed: profile.exactAlarmSettings,
                  ),
                ],
                if (!profile.fullScreenAllowed) ...[
                  Text(
                    'Full-screen alarm access is off. When locked, Android will show a notification with Snooze and Dismiss instead of waking the alarm screen.',
                    style: HoneyPot.type(
                      13,
                      550,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  PaperButton(
                    'Allow full-screen alarms',
                    link: true,
                    onPressed: profile.fullScreenAlarmSettings,
                  ),
                ],
              ],
            ],
            if (at == null || !at.isAfter(DateTime.now()))
              const Text(
                'Choose a future reminder time. Past times won’t alert you.',
              )
            else if (inQuietHours(
              minuteOfDay(clock),
              profile.start,
              profile.end,
            ))
              Builder(
                builder: (context) {
                  final deferred = afterQuietHours(
                    at,
                    profile.start,
                    profile.end,
                  );
                  final deferredClock = TimeOfDay.fromDateTime(deferred)
                      .format(context);
                  return Text(
                    'Quiet hours. Alerts wait until $deferredClock (${clockTime(profile.start).format(context)}–${clockTime(profile.end).format(context)}).',
                    style: HoneyPot.type(
                      13,
                      550,
                      color: HoneyPot.mutedInk(context),
                    ),
                  );
                },
              ),
            if (!profile.enabled || !profile.allowed) ...[
              Text(
                !profile.enabled ? 'Reminders are paused in Settings.' : 'Notifications are off. You can save the task and enable alerts later in Settings.',
              ),
              PaperButton(
                'Settings',
                link: true,
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsPage()),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SettingTapRow extends StatelessWidget {
  const _SettingTapRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label, value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$label, $value',
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            spacing: 10,
            children: [
              Icon(icon, size: 19, color: HoneyPot.mutedInk(context)),
              Expanded(child: Text(label, style: HoneyPot.type(15, 650))),
              Text(
                value,
                style: HoneyPot.type(
                  14,
                  600,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: HoneyPot.mutedInk(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
