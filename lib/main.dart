import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app/hosted_supabase.dart';
import 'app/kaamdown_app.dart';
import 'app/local_planner.dart';

void main() {
  const mode = String.fromEnvironment('KAAMDOWN_ENV');
  const url = String.fromEnvironment('HOSTED_SUPABASE_URL');
  const hostedKey = String.fromEnvironment('HOSTED_SUPABASE_PUBLISHABLE_KEY');
  const key = String.fromEnvironment('LOCAL_SUPABASE_PUBLISHABLE_KEY');
  if (mode.isNotEmpty || url.isNotEmpty || hostedKey.isNotEmpty) {
    if (mode == 'hosted' &&
        key.isEmpty &&
        validHostedSettings(url, hostedKey) &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      runApp(const HostedApp(hostedKey));
    } else {
      runApp(
        const KaamdownApp(
          home: Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Hosted setup is incomplete. Use the Android beta with '
                    'KAAMDOWN_ENV=hosted, the selected project URL and its '
                    'publishable key. Remove any local key.',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
  } else if (!kDebugMode || key.isEmpty) {
    runApp(const KaamdownApp());
  } else if (!key.startsWith('sb_publishable_')) {
    runApp(
      const KaamdownApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Text('Use the publishable key from local Supabase.'),
            ),
          ),
        ),
      ),
    );
  } else {
    runApp(const LocalPlanner(key));
  }
}
