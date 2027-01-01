import 'package:material_ui/material_ui.dart';

/// Displays a single non-persistent floating Honey-Pot SnackBar with optional
/// action button (e.g. Undo). Replaces only [previous] when provided so
/// unrelated notices remain untouched.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showKaamdownSnackBar(
  BuildContext context, {
  required String message,
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? previous,
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  if (previous != null) {
    try {
      previous.close();
    } catch (_) {
      // Messenger may already be detached.
    }
  }
  final effectiveDuration =
      duration ?? Duration(seconds: actionLabel != null ? 5 : 3);
  return messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: effectiveDuration,
      persist: false,
      showCloseIcon: true,
      behavior: SnackBarBehavior.floating,
      action: actionLabel == null || onAction == null
          ? null
          : SnackBarAction(label: actionLabel, onPressed: onAction),
    ),
  );
}

void closeKaamdownSnackBar(
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? controller, {
  bool defer = false,
}) {
  if (controller == null) return;
  void close() {
    try {
      controller.close();
    } catch (_) {
      // Messenger may already be detached during teardown.
    }
  }

  if (defer) {
    WidgetsBinding.instance.addPostFrameCallback((_) => close());
  } else {
    close();
  }
}
