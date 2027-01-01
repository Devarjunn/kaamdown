import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import '../features/auth/welcome.dart';
import '../features/settings/device_profile.dart';
import '../features/settings/profile_media.dart';
import '../features/tasks/personal_planner.dart';
import '../features/tasks/personal_tasks.dart';
import '../features/workspaces/workspace_repository.dart';
import '../features/workspaces/workspace_scope.dart';
import 'kaamdown_app.dart';

class LoopbackClient extends http.BaseClient {
  /// Android reaches the development computer through adb reverse.
  LoopbackClient(this._inner) : _origin = 'http://127.0.0.1:54321';

  /// Keep disposable integration writes on a separate local stack.
  @visibleForTesting
  LoopbackClient.forReview(this._inner) : _origin = 'http://127.0.0.1:56321';

  final http.Client _inner;
  final String _origin;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.origin != _origin || request.url.userInfo.isNotEmpty) {
      throw http.ClientException('Local Supabase only.');
    }
    request.followRedirects = false;
    return _inner.send(request).timeout(const Duration(seconds: 12));
  }

  @override
  void close() => _inner.close();
}

SupabaseClient openLocalSupabase(String key, LoopbackClient transport) {
  if (!key.startsWith('sb_publishable_')) {
    throw StateError('Expected a local publishable key.');
  }
  return SupabaseClient(
    transport._origin,
    key,
    httpClient: transport,
    // Local password signup returns a session directly. No redirect handler.
    authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit),
    postgrestOptions: const PostgrestClientOptions(
      retryEnabled: false,
      requestTimeout: Duration(seconds: 12),
    ),
  );
}

class LocalPlanner extends StatefulWidget {
  const LocalPlanner(this.publishableKey, {super.key});
  final String publishableKey;

  @override
  State<LocalPlanner> createState() => _LocalPlannerState();
}

class _LocalPlannerState extends State<LocalPlanner> {
  late final _transport = LoopbackClient(http.Client());
  late final _client = openLocalSupabase(widget.publishableKey, _transport);
  late final StreamSubscription<AuthState> _subscription;
  User? _owner;
  DeviceProfile? _profile;
  SupabaseWorkspaceRepository? _workspaces;
  ValueNotifier<int>? _sharedBadge;

  @override
  void initState() {
    super.initState();
    _subscription = _client.auth.onAuthStateChange.listen(
      (_) => _syncOwner(),
      onError: (Object _) => _syncOwner(),
    );
  }

  void _syncOwner() {
    final user = _client.auth.currentUser;
    if (!mounted || user?.id == _owner?.id) return;
    final old = _profile;
    if (old != null) {
      unawaited(old.signOut());
      old.dispose();
    }
    _sharedBadge?.dispose();
    setState(() {
      _owner = user;
      if (user == null) {
        _profile = null;
        _workspaces = null;
        _sharedBadge = null;
      } else {
        final profile = DeviceProfile(
          user.id,
          email: user.email,
          name: user.userMetadata?['name'] is String
              ? user.userMetadata!['name'] as String
              : null,
          avatarPicker: const AndroidAvatarPicker(),
        );
        _profile = profile;
        _workspaces = SupabaseWorkspaceRepository(
          _client,
          user.id,
          () => mounted && _profile == profile,
        );
        _sharedBadge = ValueNotifier<int>(0);
      }
    });
  }

  Future<void> _signOut() async {
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // The SDK clears the in-memory session before contacting the server.
      _syncOwner();
    }
  }

  @override
  void dispose() {
    _profile?.dispose();
    _sharedBadge?.dispose();
    unawaited(_subscription.cancel());
    unawaited(_client.dispose());
    _transport.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final owner = _owner;
    // Replace the navigator too, so a previous user's open route cannot survive.
    final app = KaamdownApp(
      key: ValueKey(owner?.id),
      home: owner == null
          ? Welcome(auth: _client.auth)
          : PersonalPlanner(
              tasks: SupabaseTasks(_client, owner.id),
              profile: _profile,
              name: _profile?.name,
              onSignOut: _signOut,
            ),
    );
    if (owner == null) return app;
    return ProfileScope(
      profile: _profile!,
      onSignOut: _signOut,
      child: _workspaces == null
          ? app
          : WorkspaceScope(
              repository: _workspaces!,
              sharedBadge: _sharedBadge,
              child: app,
            ),
    );
  }
}
