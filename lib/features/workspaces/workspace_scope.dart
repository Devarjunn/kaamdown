import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'workspace_repository.dart';

/// Supplies the active signed-in user's shared-workspace repository and
/// confirmed actionable-request badge count to the shell, tabs and menu.
class WorkspaceScope extends InheritedWidget {
  const WorkspaceScope({
    required this.repository,
    this.sharedBadge,
    required super.child,
    super.key,
  });

  final WorkspaceRepository repository;
  final ValueListenable<int>? sharedBadge;

  static WorkspaceRepository? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<WorkspaceScope>()?.repository;

  static ValueListenable<int>? badgeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<WorkspaceScope>()?.sharedBadge;

  @override
  bool updateShouldNotify(WorkspaceScope oldWidget) =>
      oldWidget.repository != repository ||
      oldWidget.sharedBadge != sharedBadge;
}
