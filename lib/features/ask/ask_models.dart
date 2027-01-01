import 'package:flutter/foundation.dart';

/// Synthetic / modular V3-ready Ask UI state models.
/// Used in V2.5 only for component structure, design verification and widget tests;
/// production V2.5 screens clearly present the V3 notice without simulated AI.
enum AskRole { user, assistant }

@immutable
class AskMessage {
  const AskMessage({required this.id, required this.role, required this.text});

  final String id;
  final AskRole role;
  final String text;
}

@immutable
class AskTaskProposal {
  const AskTaskProposal({
    required this.id,
    required this.actionLabel,
    required this.taskTitle,
    required this.scheduleLabel,
    this.notes,
  });

  final String id;
  final String actionLabel;
  final String taskTitle;
  final String scheduleLabel;
  final String? notes;
}

@immutable
class AskClarification {
  const AskClarification({
    required this.prompt,
    required this.options,
    this.selectedOption,
  });

  final String prompt;
  final List<String> options;
  final String? selectedOption;
}

@immutable
class AskPreviewState {
  const AskPreviewState({
    this.messages = const [],
    this.proposal,
    this.clarification,
    this.loading = false,
    this.errorMessage,
    this.confirmedAction,
  });

  final List<AskMessage> messages;
  final AskTaskProposal? proposal;
  final AskClarification? clarification;
  final bool loading;
  final String? errorMessage;
  final String? confirmedAction;
}
