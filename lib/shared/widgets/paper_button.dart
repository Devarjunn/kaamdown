import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';

/// A paper key with a visible press, including keyboard and focus feedback.
class PaperButton extends StatelessWidget {
  const PaperButton(
    this.label, {
    required this.onPressed,
    this.icon,
    this.mic = false,
    this.highlighted = false,
    this.subtle = false,
    this.link = false,
    this.inverse = false,
    this.trailing = false,
    this.autofocus = false,
    this.horizontalPadding = 16,
    this.backgroundColor,
    this.foregroundColor,
    this.fontSize,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;
  final Widget? icon;
  final bool mic, link, inverse, trailing, autofocus, highlighted, subtle;
  final double horizontalPadding;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    final ink =
        foregroundColor ??
        (inverse
            ? HoneyPot.vanilla
            : mic || highlighted || backgroundColor != null
            ? HoneyPot.teal
            : HoneyPot.ink(context));
    final large = HoneyPot.largeText(context);
    final vertical = large && (mic || (link && !trailing));
    final text = Text(
      label,
      textAlign: TextAlign.center,
      style:
          HoneyPot.type(
            fontSize ?? (mic ? 20 : 16),
            mic ? 800 : 750,
            color: ink,
            height: 1.3,
          ).copyWith(
            decoration: link ? TextDecoration.underline : null,
            decorationColor: ink,
          ),
    );
    final keys = [
      if (icon != null && !trailing) icon!,
      if (vertical) text else Flexible(child: text),
      if (icon != null && trailing) icon!,
    ];
    return TextButton(
      onPressed: onPressed,
      autofocus: autofocus,
      clipBehavior: Clip.none,
      style:
          TextButton.styleFrom(
            minimumSize: Size(
              48,
              large
                  ? 60
                  : mic
                  ? 58
                  : 48,
            ),
            padding: EdgeInsets.symmetric(
              horizontal: link
                  ? 0
                  : inverse
                  ? 14
                  : horizontalPadding,
              vertical: link ? 6 : 10,
            ),
            foregroundColor: ink,
            backgroundColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                link
                    ? 4
                    : mic
                    ? 15
                    : 12,
              ),
            ),
            splashFactory: NoSplash.splashFactory,
          ).copyWith(
            backgroundBuilder: (context, states, child) {
              final pressed = states.contains(WidgetState.pressed);
              final focused = states.contains(WidgetState.focused);
              final surface = AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 90),
                transform: Matrix4.translationValues(
                  0,
                  pressed ? (mic ? 2 : 1) : 0,
                  0,
                ),
                decoration: link
                    ? null
                    : BoxDecoration(
                        color:
                            backgroundColor ??
                            (mic || highlighted
                                ? HoneyPot.honey
                                : subtle
                                ? HoneyPot.softSurface(context)
                                : null),
                        borderRadius: BorderRadius.circular(mic ? 15 : 12),
                        border: Border.fromBorderSide(
                          subtle
                              ? HoneyPot.outlineSoft(context)
                              : HoneyPot.edge.copyWith(color: ink),
                        ),
                        boxShadow: [
                          if (mic)
                            BoxShadow(
                              color: HoneyPot.teal,
                              offset: Offset(0, pressed ? 1 : 3),
                            ),
                        ],
                      ),
                child: child,
              );
              return inverse && focused ? _FocusRing(child: surface) : surface;
            },
          ),
      child: Flex(
        direction: vertical ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: mic
            ? 10
            : inverse || (link && !trailing)
            ? 6
            : 8,
        children: keys,
      ),
    );
  }
}

/// Back keeps focus when a user switches between touch and a keyboard.
/// Listen only while focused so the ring follows that switch immediately.
class _FocusRing extends StatefulWidget {
  const _FocusRing({required this.child});

  final Widget child;

  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing> {
  final _manager = FocusManager.instance;
  late FocusHighlightMode _mode;

  @override
  void initState() {
    super.initState();
    _mode = _manager.highlightMode;
    _manager.addHighlightModeListener(_updateMode);
  }

  void _updateMode(FocusHighlightMode mode) {
    setState(() => _mode = mode);
  }

  @override
  void dispose() {
    _manager.removeHighlightModeListener(_updateMode);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      boxShadow: _mode == FocusHighlightMode.traditional
          ? const [
              BoxShadow(color: HoneyPot.honey, spreadRadius: 6),
              BoxShadow(color: HoneyPot.teal, spreadRadius: 3),
            ]
          : null,
    ),
    child: widget.child,
  );
}

/// Keep future routes discoverable without implying any recording or write.
void showUnavailable(BuildContext context, String feature) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(feature),
      content: Text(
        feature == 'Tap to talk'
            ? 'Voice capture is not available yet. Your microphone is off.'
            : 'This feature is not available in this preview yet.',
      ),
      actions: [PaperButton('Back', onPressed: () => Navigator.pop(context))],
    ),
  );
}
