import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/honey_pot.dart';
import '../../../shared/widgets/paper_button.dart';
import '../../mascot/mascot_widget.dart';
import '../../settings/device_profile.dart';
import '../../speech/spoken_language_sheet.dart';
import '../../speech/spoken_languages.dart';

/// Voice-first centerpiece for Today (V2.5-01):
/// The golden monkey physically holds and hands over the large circular Honey
/// microphone control, compressing on touch-down and extending forward on launch.
class VoiceHandoverHero extends StatefulWidget {
  const VoiceHandoverHero({
    required this.short,
    required this.onVoice,
    required this.onType,
    this.micButtonKey,
    this.tripSignal,
    super.key,
  });

  final bool short;
  final VoidCallback? onVoice;
  final VoidCallback? onType;
  final Key? micButtonKey;
  final ValueNotifier<int>? tripSignal;

  @override
  State<VoiceHandoverHero> createState() => _VoiceHandoverHeroState();
}

class _VoiceHandoverHeroState extends State<VoiceHandoverHero>
    with SingleTickerProviderStateMixin {
  // -1..0 compresses/anticipates on touch down; 0..1 extends toward user.
  late final AnimationController _handover = AnimationController(
    vsync: this,
    lowerBound: -1.0,
    upperBound: 1.0,
    value: 0.35,
  );
  bool _launching = false;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _handover.value = 0.0;
    } else if (_handover.value == 0.35 && !_handover.isAnimating) {
      unawaited(
        _handover.animateTo(
          0.0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  void dispose() {
    _handover.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    if (_launching || _reduced) return;
    unawaited(
      _handover.animateTo(
        -0.65,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
      ),
    );
  }

  void _onTapCancel() {
    if (_launching || _reduced) return;
    unawaited(
      _handover.animateTo(
        0.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      ),
    );
  }

  void _launchVoice() {
    final open = widget.onVoice;
    if (open == null) {
      showUnavailable(context, 'Tap to talk');
      return;
    }
    if (_launching) return;
    _launching = true;
    unawaited(HapticFeedback.mediumImpact());
    if (!_reduced) {
      unawaited(
        _handover.animateTo(
          1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutBack,
        ),
      );
    }
    // Never delay speech recognition for decorative handover motion.
    open();
    // Reset smoothly after navigation settles or if route returned immediately.
    Future<void>.delayed(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      _launching = false;
      if (!_reduced) {
        unawaited(
          _handover.animateTo(
            0.0,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut,
          ),
        );
      } else {
        _handover.value = 0.0;
      }
    });
  }

  void _launchType() {
    final open = widget.onType;
    if (open == null) {
      showUnavailable(context, 'Type a task');
      return;
    }
    open();
  }

  @override
  Widget build(BuildContext context) {
    final large = HoneyPot.largeText(context);
    final profile = ProfileScope.of(context);
    final spokenLocale = profile?.spokenLocale ?? 'en-IN';
    final spokenLabel = spokenLanguageFor(spokenLocale).displayShort;
    final micSize = widget.short ? 88.0 : 96.0;
    final mascotSize = widget.short ? 112.0 : 124.0;
    final stageW = widget.short ? 212.0 : 228.0;
    final stageH = widget.short ? 122.0 : 134.0;

    return Container(
      decoration: HoneyPot.groupedCard(context, radius: 20),
      padding: EdgeInsets.fromLTRB(
        16,
        widget.short ? 10 : 14,
        16,
        widget.short ? 10 : 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: widget.short ? 6 : 8,
        children: [
          AnimatedBuilder(
            animation: _handover,
            builder: (context, child) {
              final v = _reduced ? 0.0 : _handover.value;
              final scale = v < 0 ? 1.0 + v * 0.08 : 1.0 + v * 0.05;
              final dx = v > 0 ? v * 7.0 : v * 2.0;
              final dy = v > 0 ? -v * 2.0 : -v * 2.5;
              // Coupled geometry: right paw sits on upper-left rim of Honey mic circle.
              final micLeft = (widget.short ? 88.0 : 94.0) + dx;
              final micTop = (widget.short ? 20.0 : 22.0) + dy;
              return SizedBox(
                width: stageW,
                height: stageH,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: widget.short ? 4 : 6,
                      top: widget.short ? 4 : 6,
                      child: MascotWidget(
                        state: MascotState.handover,
                        size: mascotSize,
                        handover: _handover,
                        tripSignal: widget.tripSignal,
                        interactive: false,
                      ),
                    ),
                    Positioned(
                      left: micLeft,
                      top: micTop,
                      child: Transform.scale(scale: scale, child: child),
                    ),
                  ],
                ),
              );
            },
            child: Semantics(
              button: true,
              label: 'Tap to talk',
              excludeSemantics: true,
              child: GestureDetector(
                onTapDown: _onTapDown,
                onTapCancel: _onTapCancel,
                child: Material(
                  key: widget.micButtonKey,
                  color: HoneyPot.honey,
                  shape: const CircleBorder(
                    side: BorderSide(color: HoneyPot.teal, width: 2.0),
                  ),
                  elevation: 3,
                  shadowColor: HoneyPot.teal.withValues(alpha: 0.25),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _launchVoice,
                    child: SizedBox.square(
                      dimension: micSize,
                      child: Center(
                        child: Icon(
                          Icons.mic_rounded,
                          size: widget.short ? 38 : 42,
                          color: HoneyPot.teal,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Text(
            'What’s on your mind?',
            textAlign: TextAlign.center,
            style: HoneyPot.type(
              large ? 20 : 18,
              750,
              color: HoneyPot.ink(context),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              PaperButton(
                spokenLabel,
                key: const ValueKey('today_spoken_language_chip'),
                subtle: true,
                horizontalPadding: 10,
                trailing: true,
                fontSize: 13,
                icon: const Icon(Icons.keyboard_arrow_down, size: 17),
                onPressed: () async {
                  final picked = await showSpokenLanguageSheet(
                    context,
                    selectedLocale: spokenLocale,
                  );
                  if (picked != null && profile != null) {
                    profile.change(() => profile.spokenLocale = picked);
                  }
                },
              ),
              PaperButton(
                'Type instead',
                link: true,
                horizontalPadding: 12,
                icon: const Icon(Icons.keyboard_alt_outlined, size: 18),
                onPressed: _launchType,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
