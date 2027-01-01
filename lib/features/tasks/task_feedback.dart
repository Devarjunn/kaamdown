import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/planner_art.dart';
import '../mascot/mascot_widget.dart';

class TaskFeedback extends StatelessWidget {
  const TaskFeedback({
    required this.message,
    required this.onDismiss,
    this.onUndo,
    this.destination,
    this.onLocate,
    this.links = const [],
    this.failed = false,
    this.celebrate = false,
    super.key,
  });
  final String message;
  final List<Widget> links;
  final bool failed;
  final bool celebrate;
  final String? destination;
  final VoidCallback onDismiss;
  final VoidCallback? onUndo, onLocate;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
    decoration: HoneyPot.paper(context, 14).copyWith(
      color: failed ? HoneyPot.surface(context) : HoneyPot.accentPanel(context),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Semantics(
              liveRegion: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!failed && celebrate) ...[
                    const MascotWidget(
                      state: MascotState.celebrating,
                      size: 46,
                      interactive: false,
                    ),
                    const SizedBox(width: 6),
                  ] else if (!failed) ...[
                    const PlannerIcon('Check', size: 19),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      message,
                      style: HoneyPot.type(
                        16,
                        800,
                        color: failed
                            ? Theme.of(context).colorScheme.error
                            : HoneyPot.ink(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (onUndo != null)
              PaperButton('Undo', onPressed: onUndo!, horizontalPadding: 12),
            IconButton(
              tooltip: 'Dismiss',
              onPressed: onDismiss,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        ...links,
        if (onLocate != null)
          Align(
            alignment: Alignment.centerLeft,
            child: PaperButton(
              'Tasks · $destination',
              link: true,
              onPressed: onLocate!,
            ),
          ),
      ],
    ),
  );
}
