import 'package:flutter_test/flutter_test.dart';

/// Advances finite animation frames so routes, transitions, and dialogs finish
/// while ambient mascot animations continue repeating.
Future<void> settleFrames(
  WidgetTester tester, {
  Duration total = const Duration(milliseconds: 600),
  Duration step = const Duration(milliseconds: 40),
}) async {
  await tester.pump();
  for (var elapsed = Duration.zero; elapsed < total; elapsed += step) {
    await tester.pump(step);
  }
}
