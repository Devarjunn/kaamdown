import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/paper_page.dart';
import '../../shared/writing_direction.dart';
import '../speech/spoken_language_sheet.dart';
import '../speech/spoken_languages.dart';
import 'device_profile.dart';
import 'language_examples.dart';

enum SettingsSection { planner, voice, ai, notifications, privacy, appearance }

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialSection, super.key});
  final SettingsSection? initialSection;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!mounted) return;
        final profile = ProfileScope.of(context);
        if (profile != null && profile.ready) {
          profile.sync();
        } else {
          profile?.open();
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  SettingsSection? get initialSection => widget.initialSection;

  Widget _permissionRow(
    BuildContext context, {
    required String label,
    required bool granted,
    required String summary,
    required String actionLabel,
    required VoidCallback onAction,
  }) => Container(
    decoration: BoxDecoration(
      color: HoneyPot.surface(context),
      borderRadius: BorderRadius.circular(12),
      border: Border.fromBorderSide(HoneyPot.outlineSoft(context)),
    ),
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 8,
          children: [
            Icon(
              granted
                  ? Icons.check_circle_outline
                  : Icons.warning_amber_rounded,
              size: 18,
              color: granted
                  ? HoneyPot.ink(context)
                  : Theme.of(context).colorScheme.error,
            ),
            Expanded(child: Text(label, style: HoneyPot.type(15, 700))),
            Text(
              granted ? 'Allowed' : 'Off',
              style: HoneyPot.type(
                13,
                750,
                color: granted
                    ? HoneyPot.ink(context)
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ),
        Text(
          summary,
          style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: PaperButton(
            actionLabel,
            highlighted: !granted,
            subtle: granted,
            horizontalPadding: 12,
            onPressed: onAction,
          ),
        ),
      ],
    ),
  );

  Future<void> _pick(
    BuildContext context,
    DeviceProfile profile,
    bool from,
  ) async {
    final value = await showTimePicker(
      context: context,
      initialTime: clockTime(from ? profile.start : profile.end),
    );
    if (!context.mounted || value == null) return;
    profile.change(() {
      if (from) {
        profile.start = minuteOfDay(value);
      } else {
        profile.end = minuteOfDay(value);
      }
    });
  }

  Widget _section(
    BuildContext context,
    String title,
    IconData icon,
    List<Widget> children, {
    bool open = false,
  }) => Material(
    color: HoneyPot.groupSurface(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(HoneyPot.cardRadius),
      side: HoneyPot.outlineSoft(context),
    ),
    clipBehavior: Clip.antiAlias,
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: open,
        leading: Icon(icon),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        title: Text(title, style: HoneyPot.type(17, 750)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: children,
          ),
        ],
      ),
    ),
  );

  Widget _toggle(
    BuildContext context,
    String title,
    bool value,
    ValueChanged<bool>? change,
  ) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(
      title,
      style: HoneyPot.type(
        16,
        650,
        color: change == null
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : null,
      ),
    ),
    value: value,
    onChanged: change,
  );

  @override
  Widget build(BuildContext context) {
    final profile = ProfileScope.of(context)!;
    final now = DateTime.now();
    final currentMode = profile.followDevice
        ? ThemeMode.system
        : profile.dark
        ? ThemeMode.dark
        : ThemeMode.light;
    final effectiveDark = Theme.of(context).brightness == Brightness.dark;

    return PaperPage(
      'Settings',
      'Private · On this device',
      compactHeader: true,
      headerAction: IconButton(
        tooltip: 'Back',
        color: HoneyPot.vanilla,
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
      children: [
        if (profile.warning != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              profile.warning!,
              style: HoneyPot.type(
                14,
                650,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
          PaperButton(
            'Retry',
            subtle: true,
            onPressed: profile.ready ? profile.sync : profile.open,
          ),
        ],
        if (!profile.ready && profile.warning == null)
          const LinearProgressIndicator(),
        if (profile.ready) ...[
          _section(
            context,
            'Planner',
            Icons.translate,
            [
              Text(
                'Phone time zone · ${now.timeZoneName}',
                style: HoneyPot.type(
                  14,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              Text(
                'Interface language · English',
                style: HoneyPot.type(
                  14,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              Text('Preferred task language', style: HoneyPot.type(15, 650)),
              DropdownButtonFormField<String>(
                initialValue: profile.language,
                isExpanded: true,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: HoneyPot.surface(context),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: HoneyPot.outlineSoft(context),
                  ),
                ),
                items: [
                  for (final language in taskLanguages.keys)
                    DropdownMenuItem(value: language, child: Text(language)),
                ],
                onChanged: (value) {
                  if (value != null) {
                    profile.change(() => profile.language = value);
                  }
                },
              ),
              Text(
                kDebugMode
                    ? 'Saved on this phone. Only prepared examples have sample translations; other drafts keep your exact words.'
                    : 'Saved on this phone. Interface text is currently English; drafts always keep your original wording.',
                style: HoneyPot.type(
                  13,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            ],
            open:
                initialSection == null ||
                initialSection == SettingsSection.planner,
          ),

          _section(context, 'Voice & speech', Icons.mic_none_rounded, [
            Text(
              'Spoken language sets your offline speech recognition model only. App language and preferred task language stay separate.',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
            PaperButton(
              'Spoken language · ${spokenLanguageFor(profile.spokenLocale).fullLabel}',
              key: const ValueKey('settings_spoken_language_button'),
              subtle: true,
              trailing: true,
              icon: const Icon(Icons.keyboard_arrow_down, size: 18),
              onPressed: () async {
                final picked = await showSpokenLanguageSheet(
                  context,
                  selectedLocale: profile.spokenLocale,
                );
                if (picked != null) {
                  profile.change(() => profile.spokenLocale = picked);
                }
              },
            ),
            _toggle(
              context,
              'Speak replies aloud (offline)',
              profile.speakReplies,
              (v) => profile.change(() => profile.speakReplies = v),
            ),
            Text(
              'Off by default. Uses your device’s installed text-to-speech voice; no audio leaves your phone.',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
          ], open: initialSection == SettingsSection.voice),

          _section(context, 'AI & privacy', Icons.auto_awesome_outlined, [
            _toggle(
              context,
              'Share personal context for Ask',
              profile.aiContextConsent,
              (v) => profile.change(() => profile.aiContextConsent = v),
            ),
            Text(
              'Off by default. When enabled, Ask may send up to 20 relevant personal tasks (never Shared groups or contacts) to help plan or reschedule.',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
            _toggle(
              context,
              'Allow Cloudflare fallback if Groq is busy',
              profile.aiFallbackConsent,
              (v) => profile.change(() => profile.aiFallbackConsent = v),
            ),
            Text(
              'Off by default. Primary processor is Groq; Cloudflare Workers AI is used only when Groq is temporarily unavailable and you allow it here.',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
            _toggle(
              context,
              'Optional 30-day summaries',
              profile.aiSummaryConsent,
              (v) => profile.change(() => profile.aiSummaryConsent = v),
            ),
            Text(
              'Off by default. Turning off clears saved summaries. No raw conversations are kept.',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
            _toggle(
              context,
              'Optional evening check-in',
              profile.eveningCheckIn,
              (v) => profile.change(() => profile.eveningCheckIn = v),
            ),
          ], open: initialSection == SettingsSection.ai),

          _section(context, 'Notifications', Icons.notifications_outlined, [
            _toggle(
              context,
              'Reminders',
              profile.enabled,
              (v) => profile.change(() => profile.enabled = v),
            ),
            if (profile.enabled) ...[
              Text(
                'Choose Remind me on a timed task. Android may delay alerts to save battery. Signing out pauses reminders.',
                style: HoneyPot.type(
                  13,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              Divider(height: 1, color: HoneyPot.dividerColor(context)),
              Text('Alarm permissions', style: HoneyPot.type(15, 750)),
              Text(
                'Status refreshes automatically when you return from Android settings.',
                style: HoneyPot.type(
                  13,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              _permissionRow(
                context,
                label: 'Notifications',
                granted: profile.allowed && profile.alarmChannelAllowed,
                summary: profile.allowed && profile.alarmChannelAllowed
                    ? 'Task reminder and alarm notifications can appear.'
                    : 'Allow notifications and keep the Task alarms channel turned on.',
                actionLabel: profile.allowed && profile.alarmChannelAllowed
                    ? 'Open notification settings'
                    : 'Allow notifications',
                onAction: profile.allowed
                    ? profile.settings
                    : profile.permission,
              ),
              _permissionRow(
                context,
                label: 'Exact alarms',
                granted: profile.exactAllowed,
                summary: profile.exactAllowed
                    ? 'Alarms can ring at the exact scheduled minute.'
                    : 'Required for ringing alarms to fire on time instead of falling back to a standard notification.',
                actionLabel: 'Exact alarm settings',
                onAction: profile.exactAlarmSettings,
              ),
              _permissionRow(
                context,
                label: 'Full-screen alarm access',
                granted: profile.fullScreenAllowed,
                summary: profile.fullScreenAllowed
                    ? 'Alarms can wake the screen and show Snooze and Dismiss above the lock screen.'
                    : 'Without this on Android 14+, locked alarms appear only as a notification with Snooze and Dismiss.',
                actionLabel: 'Full-screen alarm settings',
                onAction: profile.fullScreenAlarmSettings,
              ),
              Divider(height: 1, color: HoneyPot.dividerColor(context)),
              _toggle(
                context,
                'Quiet hours',
                profile.quietHoursEnabled,
                (v) => profile.change(() => profile.setQuietHoursEnabled(v)),
              ),
              if (profile.quietHoursEnabled) ...[
                PaperButton(
                  'Quiet from · ${clockTime(profile.start).format(context)}',
                  subtle: true,
                  onPressed: () => _pick(context, profile, true),
                ),
                PaperButton(
                  'Until · ${clockTime(profile.end).format(context)}',
                  subtle: true,
                  onPressed: () => _pick(context, profile, false),
                ),
                Text(
                  'Alerts wait until quiet hours end.',
                  style: HoneyPot.type(
                    13,
                    500,
                    color: HoneyPot.mutedInk(context),
                  ),
                ),
              ],
            ],
          ], open: initialSection == SettingsSection.notifications),

          _section(context, 'Appearance', Icons.contrast, [
            Text('Theme', style: HoneyPot.type(15, 650)),
            Semantics(
              container: true,
              label: 'Theme preference',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    (mode: ThemeMode.light, label: 'Light'),
                    (mode: ThemeMode.dark, label: 'Dark'),
                    (mode: ThemeMode.system, label: 'System'),
                  ])
                    Semantics(
                      selected: currentMode == option.mode,
                      child: PaperButton(
                        option.label,
                        highlighted: currentMode == option.mode,
                        subtle: currentMode != option.mode,
                        horizontalPadding: 14,
                        onPressed: () => profile.change(() {
                          if (option.mode == ThemeMode.system) {
                            profile.followDevice = true;
                          } else {
                            profile.followDevice = false;
                            profile.dark = option.mode == ThemeMode.dark;
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
            if (profile.followDevice)
              Text(
                'Following Android (${effectiveDark ? "dark" : "light"} mode).',
                style: HoneyPot.type(
                  13,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            Divider(height: 1, color: HoneyPot.dividerColor(context)),
            _toggle(
              context,
              'Reduced motion',
              profile.reduced,
              (v) => profile.change(() => profile.reduced = v),
            ),
            _toggle(
              context,
              '200% text',
              profile.large,
              (v) => profile.change(() => profile.large = v),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'Text & scripts preview',
                style: HoneyPot.type(15, 650),
              ),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (kDebugMode) ...[
                  Text(
                    'Try this example in Type instead:',
                    style: HoneyPot.type(
                      13,
                      500,
                      color: HoneyPot.mutedInk(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(exampleNotes.last),
                  const SizedBox(height: 10),
                ],
                for (final sample in const [
                  'कल सुबह पुस्तकालय की किताबें वापस करनी हैं',
                  'কাল সাতটায় মাকে ফোন করতে হবে।',
                  'அம்மாவை அழைக்கவும்',
                  'امی کو فون کرنا ہے',
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      sample,
                      textDirection: writingDirection(sample),
                      style: HoneyPot.type(17, 600),
                    ),
                  ),
              ],
            ),
          ], open: initialSection == SettingsSection.appearance),

          _section(context, 'Privacy', Icons.shield_outlined, [
            _toggle(
              context,
              'Discreet notification text',
              profile.discreet,
              (v) => profile.change(() => profile.discreet = v),
            ),
            Text(
              profile.discreet
                  ? 'Task titles stay hidden, even when an alarm rings on an unlocked phone.'
                  : 'Only the unlocked ringing screen shows task titles. Notifications and locked screens hide titles. Notes stay private.',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
            Divider(height: 1, color: HoneyPot.dividerColor(context)),
            Text('Voice privacy', style: HoneyPot.type(15, 650)),
            Text(
              'Speech recognition runs on supported Android devices. Kaamdown keeps no audio. Original words stay in memory for review and Undo.',
              style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
            ),
          ], open: initialSection == SettingsSection.privacy),
        ],
      ],
    );
  }
}
