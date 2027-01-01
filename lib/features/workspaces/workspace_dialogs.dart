import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import 'workspace_models.dart';

/// Standardized confirmation dialogs for sensitive workspace operations (V2.5-03 / V2.5-05).
/// Cancel is always the safe default; destructive styling appears only for genuinely
/// destructive actions (leaving, removing, revoking, deleting).
Future<bool> confirmWorkspaceAction(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  bool destructive = false,
  String cancelLabel = 'Cancel',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final errColor = Theme.of(dialogContext).colorScheme.error;
      return AlertDialog(
        scrollable: true,
        actionsAlignment: MainAxisAlignment.center,
        title: Text(title),
        content: Text(body, style: HoneyPot.type(15, 500)),
        actions: [
          PaperButton(
            cancelLabel,
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          if (destructive)
            PaperButton(
              confirmLabel,
              link: true,
              foregroundColor: errColor,
              onPressed: () => Navigator.pop(dialogContext, true),
            )
          else
            PaperButton(
              confirmLabel,
              highlighted: true,
              onPressed: () => Navigator.pop(dialogContext, true),
            ),
        ],
      );
    },
  );
  return result == true;
}

/// Shows exact server-computed departure consequences before leaving or removing a member.
Future<bool> confirmDepartureConsequences(
  BuildContext context, {
  required Workspace workspace,
  required WorkspaceMember target,
  required DepartureConsequencePreview preview,
  required bool isSelfLeaving,
}) async {
  final subject = isSelfLeaving
      ? 'Leave ${workspace.name}?'
      : 'Remove ${target.displayName} from ${workspace.name}?';
  final lead = isSelfLeaving
      ? 'You will lose access to this ${workspace.kind == WorkspaceKind.family ? 'family group' : 'team'}.'
      : '${target.displayName} will lose access to this ${workspace.kind == WorkspaceKind.family ? 'family group' : 'team'}.';

  final bullets = <String>[
    '${preview.unassignedTasksCount} unfinished ${preview.unassignedTasksCount == 1 ? 'task' : 'tasks'} will return to unassigned group work.',
    '${preview.releasedClaimsCount} checklist ${preview.releasedClaimsCount == 1 ? 'claim' : 'claims'} will be released.',
    '${preview.closedRequestsCount} pending ${preview.closedRequestsCount == 1 ? 'request' : 'requests'} will be closed.',
    if (preview.removedAliasesCount > 0)
      '${preview.removedAliasesCount} private ${preview.removedAliasesCount == 1 ? 'alias' : 'aliases'} will be removed.',
    if (isSelfLeaving)
      'Your shared reminders for this group will be cancelled.',
  ];

  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final errColor = Theme.of(dialogContext).colorScheme.error;
      return AlertDialog(
        scrollable: true,
        actionsAlignment: MainAxisAlignment.center,
        title: Text(subject),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(lead, style: HoneyPot.type(15, 650)),
            for (final line in bullets)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text('•', style: HoneyPot.type(15, 800)),
                  Expanded(child: Text(line, style: HoneyPot.type(14, 500))),
                ],
              ),
            const SizedBox(height: 2),
            Text(
              isSelfLeaving
                  ? 'Your personal tasks will remain untouched.'
                  : 'Personal tasks of remaining members stay untouched.',
              style: HoneyPot.type(
                13,
                600,
                color: HoneyPot.mutedInk(dialogContext),
              ),
            ),
          ],
        ),
        actions: [
          PaperButton(
            'Cancel',
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          PaperButton(
            isSelfLeaving ? 'Leave group' : 'Remove member',
            link: true,
            foregroundColor: errColor,
            onPressed: () => Navigator.pop(dialogContext, true),
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Shows exact group deletion consequences affecting everyone before owner deletes group.
Future<bool> confirmDeletionConsequences(
  BuildContext context, {
  required Workspace workspace,
  required WorkspaceDeletionPreview preview,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final errColor = Theme.of(dialogContext).colorScheme.error;
      return AlertDialog(
        scrollable: true,
        actionsAlignment: MainAxisAlignment.center,
        title: Text('Permanently delete ${workspace.name}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              'This affects every member and cannot be undone:',
              style: HoneyPot.type(15, 700, color: errColor),
            ),
            Text(
              '• ${preview.memberCount} ${preview.memberCount == 1 ? 'member' : 'members'} will lose access.',
              style: HoneyPot.type(14, 500),
            ),
            Text(
              '• ${preview.sharedTasksCount} shared ${preview.sharedTasksCount == 1 ? 'task' : 'tasks'} and ${preview.checklistsCount} ${preview.checklistsCount == 1 ? 'checklist' : 'checklists'} will be erased.',
              style: HoneyPot.type(14, 500),
            ),
            Text(
              '• ${preview.activeInvitesCount} active ${preview.activeInvitesCount == 1 ? 'invite' : 'invites'}${preview.hasLogo ? ' and the group logo' : ''} will be deleted.',
              style: HoneyPot.type(14, 500),
            ),
            const SizedBox(height: 2),
            Text(
              'Your personal tasks and unrelated groups remain untouched.',
              style: HoneyPot.type(
                13,
                600,
                color: HoneyPot.mutedInk(dialogContext),
              ),
            ),
          ],
        ),
        actions: [
          PaperButton(
            'Cancel',
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          PaperButton(
            'Delete permanently',
            link: true,
            foregroundColor: errColor,
            onPressed: () => Navigator.pop(dialogContext, true),
          ),
        ],
      );
    },
  );
  return result == true;
}
