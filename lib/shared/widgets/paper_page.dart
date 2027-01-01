import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../writing_direction.dart';
import 'planner_art.dart';

class PaperPage extends StatelessWidget {
  const PaperPage(
    this.title,
    this.subtitle, {
    required this.children,
    this.compactHeader = false,
    this.headerAction,
    super.key,
  });
  final String title, subtitle;
  final List<Widget> children;
  final bool compactHeader;
  final Widget? headerAction;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: HoneyPot.teal,
    body: SafeArea(
      child: ColoredBox(
        color: HoneyPot.surface(context),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Container(
              color: HoneyPot.teal,
              padding: EdgeInsets.fromLTRB(
                20,
                compactHeader ? 14 : 18,
                20,
                compactHeader ? 20 : 32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: compactHeader ? 6 : 8,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    spacing: 8,
                    children: [
                      const Expanded(
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [Wordmark(), Sparrow(size: 36)],
                        ),
                      ),
                      ?headerAction,
                    ],
                  ),
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: HoneyPot.type(
                        compactHeader ? 24 : 28,
                        800,
                        color: HoneyPot.vanilla,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: HoneyPot.type(
                        14,
                        600,
                        color: HoneyPot.vanilla.withValues(alpha: 0.92),
                      ),
                    ),
                ],
              ),
            ),
            if (compactHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: children,
                ),
              )
            else
              Transform.translate(
                offset: const Offset(0, -14),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  padding: const EdgeInsets.all(18),
                  decoration: HoneyPot.paper(context, HoneyPot.cardRadius),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 14,
                    children: children,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class PaperField extends StatefulWidget {
  const PaperField(
    this.label,
    this.controller, {
    required this.enabled,
    this.password = false,
    this.email = false,
    this.autoDirection = false,
    this.autofocus = false,
    this.hintText,
    this.lines = 1,
    this.focusNode,
    this.onObscuredChanged,
    super.key,
  });
  final String label;
  final String? hintText;
  final TextEditingController controller;
  final bool enabled, password, email, autoDirection, autofocus;
  final int lines;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onObscuredChanged;

  @override
  State<PaperField> createState() => _PaperFieldState();
}

class _PaperFieldState extends State<PaperField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    if (!widget.autoDirection) return _field(context, null);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (_, value, _) => _field(context, writingDirection(value.text)),
    );
  }

  Widget _field(BuildContext context, TextDirection? direction) {
    final obscure = widget.password && _obscured;
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      textDirection: direction,
      enabled: widget.enabled,
      obscureText: obscure,
      autocorrect: !widget.password && !widget.email,
      enableSuggestions: !widget.password && !widget.email,
      keyboardType: widget.email ? TextInputType.emailAddress : null,
      textInputAction: widget.lines > 1
          ? TextInputAction.newline
          : widget.password
          ? TextInputAction.done
          : TextInputAction.next,
      minLines: widget.lines,
      maxLines: widget.lines == 1 ? 1 : null,
      style: HoneyPot.type(16, 600),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hintText,
        filled: true,
        fillColor: HoneyPot.groupSurface(context),
        suffixIcon: widget.password
            ? IconButton(
                tooltip: _obscured ? 'Show password' : 'Hide password',
                onPressed: widget.enabled
                    ? () {
                        final next = !_obscured;
                        setState(() => _obscured = next);
                        widget.onObscuredChanged?.call(next);
                      }
                    : null,
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              )
            : null,
        enabledBorder: OutlineInputBorder(
          borderSide: HoneyPot.outlineSoft(context),
          borderRadius: BorderRadius.circular(HoneyPot.controlRadius),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: HoneyPot.ink(context), width: 1.5),
          borderRadius: BorderRadius.circular(HoneyPot.controlRadius),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HoneyPot.controlRadius),
        ),
      ),
    );
  }
}
