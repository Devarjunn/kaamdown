import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/planner_art.dart';
import '../../shared/writing_direction.dart';
import '../mascot/mascot_boot_screen.dart';
import '../today/widgets/task_cards.dart';
import 'ask_models.dart';

/// Suggested prompt row for the Ask V3 preview landing state.
class AskSuggestionCard extends StatelessWidget {
  const AskSuggestionCard({
    required this.title,
    required this.icon,
    required this.badgeColor,
    required this.onTap,
    super.key,
  });

  final String title;
  final IconData icon;
  final Color badgeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: title,
    child: Material(
      color: HoneyPot.groupSurface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: HoneyPot.outlineSoft(context),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              spacing: 12,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 20, color: HoneyPot.teal),
                ),
                Expanded(
                  child: Text(
                    title,
                    style: HoneyPot.type(16, 650, color: HoneyPot.ink(context)),
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: HoneyPot.mutedInk(context),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Conversation bubble component for user & assistant turns (V3 modular foundation).
class AskMessageBubble extends StatelessWidget {
  const AskMessageBubble({required this.message, super.key});
  final AskMessage message;

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == AskRole.user;
    final bg = isUser ? HoneyPot.teal : HoneyPot.groupSurface(context);
    final fg = isUser ? HoneyPot.vanilla : HoneyPot.ink(context);
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: isUser
                ? null
                : Border.fromBorderSide(HoneyPot.outlineSoft(context)),
          ),
          child: Text(
            message.text,
            textDirection: writingDirection(message.text),
            style: HoneyPot.type(15, 550, color: fg),
          ),
        ),
      ),
    );
  }
}

/// Task-change preview card requiring explicit user confirmation before edits.
class AskTaskChangePreviewCard extends StatelessWidget {
  const AskTaskChangePreviewCard({
    required this.proposal,
    this.onConfirm,
    this.onCancel,
    super.key,
  });

  final AskTaskProposal proposal;
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Container(
        decoration: HoneyPot.paper(context, HoneyPot.cardRadius),
        padding: const EdgeInsets.fromLTRB(16, 14, 24, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: HoneyPot.honey,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    proposal.actionLabel,
                    style: HoneyPot.type(12, 800, color: HoneyPot.teal),
                  ),
                ),
                Text(
                  proposal.scheduleLabel,
                  style: HoneyPot.type(
                    13,
                    650,
                    color: HoneyPot.mutedInk(context),
                  ),
                ),
              ],
            ),
            Text(
              proposal.taskTitle,
              textDirection: writingDirection(proposal.taskTitle),
              style: HoneyPot.type(17, 750, color: HoneyPot.ink(context)),
            ),
            if (proposal.notes != null)
              Text(
                proposal.notes!,
                textDirection: writingDirection(proposal.notes!),
                style: HoneyPot.type(
                  14,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
            const SizedBox(height: 2),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                PaperButton(
                  'Confirm change',
                  highlighted: true,
                  horizontalPadding: 14,
                  onPressed: onConfirm ?? () {},
                ),
                PaperButton(
                  'Cancel',
                  subtle: true,
                  horizontalPadding: 14,
                  onPressed: onCancel ?? () {},
                ),
              ],
            ),
          ],
        ),
      ),
      const Positioned(
        right: 1,
        top: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.only(topRight: Radius.circular(15)),
          child: CustomPaint(size: Size.square(26), painter: PaperFold()),
        ),
      ),
    ],
  );
}

/// Clarification card prompting explicit user disambiguation inside Ask.
class AskClarificationCard extends StatelessWidget {
  const AskClarificationCard({
    required this.clarification,
    this.onSelect,
    super.key,
  });

  final AskClarification clarification;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) => Container(
    decoration: HoneyPot.paper(
      context,
      14,
    ).copyWith(color: HoneyPot.honey.withValues(alpha: 0.22)),
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text(
          clarification.prompt,
          style: HoneyPot.type(16, 750, color: HoneyPot.ink(context)),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in clarification.options)
              PaperButton(
                option,
                highlighted: clarification.selectedOption == option,
                horizontalPadding: 14,
                onPressed: () => onSelect?.call(option),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Honest loading state component using the mascot hovering summarization rig.
class AskLoadingCard extends StatelessWidget {
  const AskLoadingCard({this.message = 'Organising your options…', super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    decoration: HoneyPot.groupedCard(context, radius: 16),
    padding: const EdgeInsets.all(14),
    child: MascotSummarizingBanner(message: message, showProgress: true),
  );
}

/// Recoverable error + retry card component for Ask.
class AskErrorCard extends StatelessWidget {
  const AskErrorCard({required this.message, this.onRetry, super.key});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Container(
    decoration: HoneyPot.groupedCard(context, radius: 14),
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text(
          message,
          style: HoneyPot.type(
            15,
            600,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: PaperButton(
            'Retry',
            subtle: true,
            horizontalPadding: 14,
            icon: const Icon(Icons.refresh, size: 18),
            onPressed: onRetry ?? () {},
          ),
        ),
      ],
    ),
  );
}

/// Calm notice explaining V3 timeline while providing an honest working capture CTA.
class AskComingSoonCard extends StatelessWidget {
  const AskComingSoonCard({
    this.highlighted = false,
    this.onAddTask,
    this.onVoice,
    super.key,
  });

  final bool highlighted;
  final VoidCallback? onAddTask;
  final VoidCallback? onVoice;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Container(
        decoration: HoneyPot.paper(context, HoneyPot.cardRadius).copyWith(
          color: highlighted
              ? HoneyPot.honey.withValues(alpha: 0.24)
              : HoneyPot.surface(context),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 28, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 20,
                  color: HoneyPot.ink(context),
                ),
                Expanded(
                  child: Text(
                    'Sign in to use AI assistance.',
                    style: HoneyPot.type(17, 750, color: HoneyPot.ink(context)),
                  ),
                ),
              ],
            ),
            Text(
              'You can add tasks by voice or typing right now — nothing will be sent or altered automatically.',
              style: HoneyPot.type(14, 500, color: HoneyPot.mutedInk(context)),
            ),
            const SizedBox(height: 2),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                PaperButton(
                  'Add a task instead',
                  highlighted: true,
                  horizontalPadding: 14,
                  icon: const Icon(Icons.add_task, size: 18),
                  onPressed:
                      onAddTask ?? () => showUnavailable(context, 'Add a task'),
                ),
                if (onVoice != null)
                  PaperButton(
                    'Tap to talk',
                    subtle: true,
                    horizontalPadding: 14,
                    icon: const PlannerIcon('Mic', size: 18),
                    onPressed: onVoice!,
                  ),
              ],
            ),
          ],
        ),
      ),
      const Positioned(
        right: 1,
        top: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.only(topRight: Radius.circular(15)),
          child: CustomPaint(size: Size.square(28), painter: PaperFold()),
        ),
      ),
    ],
  );
}
