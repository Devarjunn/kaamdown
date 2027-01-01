import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import '../features/ask/ask_client.dart';
import '../features/auth/google_auth_service.dart';
import '../features/auth/hosted_auth.dart';
import '../features/mascot/mascot_boot_screen.dart';
import '../features/settings/device_profile.dart';
import '../features/settings/profile_media.dart';
import '../features/settings/supabase_avatar_storage.dart';
import '../features/tasks/hosted_tasks.dart';
import '../features/tasks/local_task_store.dart';
import '../features/tasks/personal_planner.dart';
import '../features/workspaces/workspace_repository.dart';
import '../features/workspaces/workspace_scope.dart';
import 'feature_flags.dart';
import 'hosted_session.dart';
import 'kaamdown_app.dart';

const hostedOrigin = 'https://egjzqcrcmldgcfmzgkuv.supabase.co';

bool validHostedSettings(String url, String key) =>
    url == hostedOrigin &&
    RegExp(r'^sb_publishable_[a-zA-Z0-9_-]+$').hasMatch(key);

/// Only send credentials to the selected hosted project, even on redirects.
class HostedTransport extends http.BaseClient {
  HostedTransport(this._inner);
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.origin != hostedOrigin || request.url.userInfo.isNotEmpty) {
      throw http.ClientException('Unexpected hosted origin.');
    }
    request.followRedirects = false;
    return _inner.send(request).timeout(const Duration(seconds: 20));
  }

  @override
  void close() => _inner.close();
}

/// The PKCE verifier is separate from the encrypted sign-in credential.
class AndroidVerifier implements GotrueAsyncStorage {
  const AndroidVerifier();
  static const _channel = MethodChannel('kaamdown/auth/verifier');

  @override
  Future<String?> getItem({required String key}) =>
      _channel.invokeMethod<String>('read');

  @override
  Future<void> setItem({required String key, required String value}) =>
      _channel.invokeMethod<void>('save', value);

  @override
  Future<void> removeItem({required String key}) =>
      _channel.invokeMethod<void>('clear');
}

class HostedApp extends StatefulWidget {
  const HostedApp(this.publishableKey, {super.key});
  final String publishableKey;

  @override
  State<HostedApp> createState() => _HostedAppState();
}

class _HostedAppState extends State<HostedApp> {
  static const _links = EventChannel('kaamdown/auth/links');
  late final _codes = _links.receiveBroadcastStream().cast<String>();
  late final _transport = HostedTransport(http.Client());
  late final _client = SupabaseClient(
    hostedOrigin,
    widget.publishableKey,
    httpClient: _transport,
    authOptions: const AuthClientOptions(
      authFlowType: AuthFlowType.pkce,
      pkceAsyncStorage: AndroidVerifier(),
    ),
    postgrestOptions: const PostgrestClientOptions(
      retryEnabled: false,
      requestTimeout: Duration(seconds: 20),
    ),
  );

  late final _googleAuth = NativeGoogleAuthService(
    webClientId: googleWebClientIdFromEnv,
  );
  late final _session = HostedSession(
    _client.auth,
    const AndroidSessionStore(),
    onClearExternalAuth: _googleAuth.clearAccountSelection,
  );
  bool _recover = false;
  bool _guestMode = false;
  DeviceProfile? _profile;
  LocalFirstTasks? _tasks;
  final _localStore = const SqliteLocalTaskStore();
  bool _checkedGuestImport = false;
  AskClient? _askClient;
  SupabaseWorkspaceRepository? _workspaces;
  ValueNotifier<int>? _sharedBadge;

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    unawaited(_session.restore());
  }

  void _changed() {
    final owner = _session.owner;
    // Revalidating the same account must preserve the navigator, open editor
    // and pending local writes. Other owners always receive a fresh scope.
    if (owner != null &&
        !_guestMode &&
        _profile != null &&
        _tasks?.ownerKey == 'hosted:$hostedOrigin:${owner.id}') {
      setState(() {});
      if (!_session.isOffline) unawaited(_profile!.loadRemoteAvatar());
      return;
    }
    _profile?.dispose();
    _askClient?.close();
    _sharedBadge?.dispose();
    _profile = null;
    _tasks = null;
    _askClient = null;
    _workspaces = null;
    _sharedBadge = null;
    if (owner != null) {
      _recover = false;
      _guestMode = false;
      _checkedGuestImport = false;
      final name =
          owner.userMetadata?['name'] ?? owner.userMetadata?['full_name'];
      late final DeviceProfile profile;
      final ownerKey = 'hosted:$hostedOrigin:${owner.id}';
      profile = DeviceProfile(
        ownerKey,
        email: owner.email,
        name: name is String ? name : null,
        avatarPicker: const AndroidAvatarPicker(),
        avatarStorage: SupabaseAvatarStorage(
          _client,
          owner.id,
          () => mounted && _profile == profile,
        ),
      );
      _profile = profile;
      final hostedRemote = HostedTasks(
        _client,
        owner.id,
        () => mounted && _profile == profile && !_session.isOffline,
      );
      _tasks = LocalFirstTasks(
        ownerKey: ownerKey,
        store: _localStore,
        remote: hostedRemote,
      );
      _askClient = AskClient(
        publishableKey: widget.publishableKey,
        accessToken: () {
          final session = _client.auth.currentSession;
          if (!mounted ||
              _session.isOffline ||
              _profile != profile ||
              session?.user.id != owner.id) {
            return null;
          }
          return session?.accessToken;
        },
      );
      final assistant = _askClient!;
      (bool, bool, bool, bool)? previous;
      profile.addListener(() {
        if (!profile.ready || _profile != profile) return;
        final next = (
          profile.aiContextConsent,
          profile.aiSummaryConsent,
          profile.aiFallbackConsent,
          profile.eveningCheckIn,
        );
        final changed = previous != null && previous != next;
        previous = next;
        if (changed) {
          // A failed sync is retried before any subsequent cloud turn.
          unawaited(
            assistant
                .syncPreferences(next.$1, next.$2, next.$3, next.$4)
                .catchError((Object _) {}),
          );
        }
      });
      if (enableShared) {
        _workspaces = SupabaseWorkspaceRepository(
          _client,
          owner.id,
          () => mounted && _profile == profile,
        );
        _sharedBadge = ValueNotifier<int>(0);
      }
      if (!_session.isOffline) unawaited(profile.loadRemoteAvatar());
      unawaited(_maybePromptGuestImport(ownerKey));
    }
    setState(() {});
  }

  void _enterGuestMode() {
    _profile?.dispose();
    _askClient?.close();
    _sharedBadge?.dispose();
    _askClient = null;
    _workspaces = null;
    _sharedBadge = null;
    final profile = DeviceProfile(guestOwnerKey, name: 'Guest');
    final tasks = LocalFirstTasks(ownerKey: guestOwnerKey, store: _localStore);
    setState(() {
      _guestMode = true;
      _profile = profile;
      _tasks = tasks;
    });
  }

  void _exitGuestMode() {
    _profile?.dispose();
    setState(() {
      _guestMode = false;
      _profile = null;
      _tasks = null;
    });
  }

  Future<void> _maybePromptGuestImport(String accountOwnerKey) async {
    if (_checkedGuestImport) return;
    _checkedGuestImport = true;
    try {
      final guestSnap = await _localStore.loadAll(guestOwnerKey);
      if (guestSnap.tasks.isEmpty ||
          !mounted ||
          _tasks?.ownerKey != accountOwnerKey) {
        return;
      }
      final target = _tasks!;
      final guestTasks = [for (final r in guestSnap.tasks) r.task];
      final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import offline tasks?'),
          content: Text(
            'Found ${guestTasks.length} task${guestTasks.length == 1 ? '' : 's'} saved offline on this device. Move them into your signed-in account?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep separate'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Import'),
            ),
          ],
        ),
      );
      if (approved == true && mounted && _tasks == target) {
        await importGuestTasksToAccount(
          store: _localStore,
          target: target,
          selected: guestTasks,
        );
      }
    } catch (_) {
      // Never block sign-in if guest DB check fails.
    }
  }

  void _signOut() => unawaited(_session.signOut());

  @override
  void dispose() {
    _session.dispose();
    _profile?.dispose();
    _askClient?.close();
    _sharedBadge?.dispose();
    unawaited(_client.dispose());
    _transport.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final owner = _session.owner;
    final profile = _profile;
    if ((owner != null || _guestMode) && profile != null && _tasks != null) {
      final isHosted = owner != null;
      final exitAction = isHosted ? _signOut : _exitGuestMode;
      // Replacing the navigator also removes pushed routes and unfinished drafts.
      final planner = KaamdownApp(
        home: PersonalPlanner(
          name: profile.displayName,
          tasks: _tasks!,
          profile: profile,
          askClient: isHosted ? _askClient : null,
          onSignOut: exitAction,
          hosted: isHosted,
          reconnect: isHosted && _session.isOffline
              ? _session.refreshSessionIfOffline
              : null,
        ),
      );
      return ProfileScope(
        key: ObjectKey(profile),
        profile: profile,
        onSignOut: exitAction,
        onRecover: isHosted
            ? () {
                _recover = true;
                _signOut();
              }
            : null,
        child: _workspaces == null
            ? planner
            : WorkspaceScope(
                repository: _workspaces!,
                sharedBadge: _sharedBadge,
                child: planner,
              ),
      );
    }
    final phase = _session.phase;
    return KaamdownApp(
      key: ValueKey(phase),
      restoring: phase != SessionPhase.login,
      home: phase == SessionPhase.login
          ? HostedAuth(
              auth: _client.auth,
              googleAuth: _googleAuth,
              startRecovery: _recover,
              codes: _codes,
              onAuthenticated: _session.admit,
              onContinueOffline: _enterGuestMode,
              notice: _session.notice,
            )
          : phase == SessionPhase.retry
          ? MascotBootScreen(
              title: 'Kaamdown',
              subtitle: 'Private · Only you',
              message:
                  'Could not restore sign-in. Check your connection and retry.',
              showProgress: false,
              retryLabel: 'Try again',
              onRetry: _session.restore,
              onSignOut: _signOut,
            )
          : phase == SessionPhase.storageError
          ? MascotBootScreen(
              title: 'Kaamdown',
              subtitle: 'Private · Only you',
              message: 'Secure storage is unavailable. Clear the saved sign-in before continuing.',
              showProgress: false,
              signOutLabel: 'Clear saved sign-in',
              onSignOut: _signOut,
            )
          : MascotBootScreen(
              title: 'Kaamdown',
              subtitle: 'Private · Only you',
              message: phase == SessionPhase.closing
                  ? 'Signing out…'
                  : 'Checking sign-in…',
            ),
    );
  }
}
