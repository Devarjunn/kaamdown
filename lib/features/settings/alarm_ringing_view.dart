import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/writing_direction.dart';
import '../mascot/mascot_widget.dart';
import '../today/widgets/task_cards.dart';

/// Calm high-contrast alarm ringing surface matching Kaamdown's Night palette,
/// Stitch Variant 1 ("Centered Night Sanctuary"), and the owner-provided
/// mascot_alarm_ringing_sprites.svg artwork (V2.5-06 / FEATURE-01).
class AlarmRingingView extends StatelessWidget {
  const AlarmRingingView({
    required this.timeLabel,
    required this.taskTitle,
    this.discreet = false,
    this.snoozeMinutes = 5,
    this.onSnooze,
    this.onDismiss,
    super.key,
  });

  final String timeLabel;
  final String taskTitle;
  final bool discreet;
  final int snoozeMinutes;
  final VoidCallback? onSnooze;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final visibleTitle = discreet || taskTitle.trim().isEmpty
        ? 'Alarm reminder from Kaamdown'
        : taskTitle;
    return Scaffold(
      backgroundColor: HoneyPot.night,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'KAAMDOWN',
                        textAlign: TextAlign.center,
                        style: HoneyPot.type(
                          13,
                          800,
                          color: HoneyPot.honey,
                          spacing: 2.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        timeLabel,
                        textAlign: TextAlign.center,
                        style: HoneyPot.type(
                          52,
                          800,
                          color: HoneyPot.vanilla,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: Container(
                          width: 176,
                          height: 176,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                HoneyPot.honey.withValues(alpha: 0.24),
                                HoneyPot.todayTeal.withValues(alpha: 0.08),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.55, 1.0],
                            ),
                          ),
                          alignment: Alignment.center,
                          child: const MascotWidget(
                            state: MascotState.alarmRinging,
                            size: 160,
                            interactive: false,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Stack(
                        children: [
                          Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: HoneyPot.vanilla,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: HoneyPot.ochre,
                                width: 1.5,
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(20, 18, 30, 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 6,
                              children: [
                                Text(
                                  'TASK REMINDER',
                                  style: HoneyPot.type(
                                    12,
                                    800,
                                    color: HoneyPot.ochre,
                                    spacing: 0.8,
                                  ),
                                ),
                                Text(
                                  visibleTitle,
                                  textDirection: writingDirection(visibleTitle),
                                  style: HoneyPot.type(
                                    22,
                                    800,
                                    color: HoneyPot.teal,
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Positioned(
                            right: 1,
                            top: 1,
                            child: ClipRRect(
                              borderRadius: BorderRadius.only(
                                topRight: Radius.circular(15),
                              ),
                              child: CustomPaint(
                                size: Size.square(26),
                                painter: PaperFold(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      const SizedBox(height: 24),
                      PaperButton(
                        'Snooze $snoozeMinutes minutes',
                        mic: true,
                        icon: const Icon(Icons.snooze_rounded, size: 22),
                        onPressed: onSnooze ?? () {},
                      ),
                      const SizedBox(height: 12),
                      PaperButton(
                        'Dismiss',
                        inverse: true,
                        onPressed: onDismiss ?? () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
