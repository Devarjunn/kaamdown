import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase/supabase.dart';

/// Non-secret cached identity used solely to keep a previously verified user's
/// local-first SQLite tasks available when temporarily offline.
class CachedOwner {
  const CachedOwner({required this.id, this.email, this.name});

  final String id;
  final String? email;
  final String? name;

  User toOfflineUser() => User(
    id: id,
    appMetadata: const {},
    userMetadata: {if (name != null && name!.isNotEmpty) 'name': name},
    aud: 'authenticated',
    email: email,
    createdAt: '',
  );

  String encode() => jsonEncode({'id': id, 'email': email, 'name': name});

  static CachedOwner? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final id = map['id'];
      if (id is! String || id.trim().isEmpty) return null;
      final email = map['email'];
      final name = map['name'];
      return CachedOwner(
        id: id,
        email: email is String && email.isNotEmpty ? email : null,
        name: name is String && name.isNotEmpty ? name : null,
      );
    } catch (_) {
      return null;
    }
  }
}

abstract interface class SessionStore {
  Future<String?> read();
  Future<void> save(String token);
  Future<void> clear();
}

abstract interface class OwnerCacheStore implements SessionStore {
  Future<CachedOwner?> readOwner();
  Future<void> saveOwner(CachedOwner owner);
}

class AndroidSessionStore implements OwnerCacheStore {
  const AndroidSessionStore();
  static const _channel = MethodChannel('kaamdown/auth/session');

  @override
  Future<String?> read() => _channel.invokeMethod<String>('read');

  @override
  Future<void> save(String token) => _channel.invokeMethod<void>('save', token);

  @override
  Future<CachedOwner?> readOwner() async =>
      CachedOwner.decode(await _channel.invokeMethod<String>('readOwner'));

  @override
  Future<void> saveOwner(CachedOwner owner) =>
      _channel.invokeMethod<void>('saveOwner', owner.encode());

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}

enum SessionPhase { restoring, retry, login, active, closing, storageError }

/// A recovery session is deliberately never admitted by SDK events alone.
/// Temporary offline launches admit the previously verified cached owner into
/// local-only mode without erasing local SQLite data or forcing logout.
class HostedSession extends ChangeNotifier {
  HostedSession(this._auth, this._store, {this.onClearExternalAuth}) {
    _events = _auth.onAuthStateChange.listen(
      _onAuth,
      onError: (Object _) {
        // Network errors leave the session available for the SDK's next refresh.
        if (_auth.currentSession == null && owner != null && !isOffline) {
          unawaited(signOut());
        }
      },
    );
  }

  final GoTrueClient _auth;
  final SessionStore _store;

  /// Optional callback to clear external provider selection (e.g. Google SDK `signOut`).
  final Future<void> Function()? onClearExternalAuth;

  late final StreamSubscription<AuthState> _events;
  SessionPhase phase = SessionPhase.restoring;
  User? owner;
  bool isOffline = false;
  String? notice;
  bool _disposed = false;
  bool _refreshing = false;
  int _revision = 0;

  bool _current(int revision) => !_disposed && revision == _revision;

  void _set(SessionPhase next, [String? message, bool offline = false]) {
    if (_disposed) return;
    phase = next;
    notice = message;
    isOffline = offline;
    notifyListeners();
  }

  bool _isTransient(Object error) {
    if (error is AuthRetryableFetchException) return true;
    if (error is AuthException) {
      final code = int.tryParse(error.statusCode ?? '') ?? 0;
      return error.statusCode == '429' || code >= 500;
    }
    return error is TimeoutException || error is http.ClientException;
  }

  Future<CachedOwner?> _readCachedOwner() async {
    final store = _store;
    if (store is! OwnerCacheStore) return null;
    try {
      return await store.readOwner();
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveCachedOwner(User user) async {
    final store = _store;
    if (store is! OwnerCacheStore) return;
    final rawName =
        user.userMetadata?['name'] ?? user.userMetadata?['full_name'];
    try {
      await store.saveOwner(
        CachedOwner(
          id: user.id,
          email: user.email,
          name: rawName is String && rawName.trim().isNotEmpty
              ? rawName.trim()
              : null,
        ),
      );
    } catch (_) {
      // Optional offline cache failure must never break online sign-in.
    }
  }

  Future<void> restore() async {
    final revision = ++_revision;
    _set(SessionPhase.restoring);
    String? token;
    try {
      token = await _store.read();
    } catch (_) {
      if (_current(revision)) _set(SessionPhase.storageError);
      return;
    }
    if (!_current(revision)) return;
    if (token == null || token.isEmpty) {
      _set(SessionPhase.login);
      return;
    }
    try {
      // Validate online first; on temporary outage fall back to cached verified owner.
      await _auth.setSession(token);
    } catch (error) {
      if (!_current(revision)) return;
      if (_isTransient(error)) {
        final cached = await _readCachedOwner();
        if (!_current(revision)) return;
        if (cached != null) {
          owner = cached.toOfflineUser();
          _set(
            SessionPhase.active,
            'Offline mode — your local tasks are available.',
            true,
          );
          return;
        }
        _set(SessionPhase.retry);
      } else {
        await signOut(message: 'Your session expired. Please sign in again.');
      }
      return;
    }
    if (_current(revision)) await admit();
  }

  /// Retries server validation when a previously offline device regains connectivity.
  Future<void> refreshSessionIfOffline() async {
    if (_disposed || !isOffline || _refreshing || owner == null) return;
    _refreshing = true;
    final revision = _revision;
    final previousOwnerId = owner!.id;
    try {
      final token = await _store.read();
      if (!_current(revision)) return;
      if (token == null || token.isEmpty) {
        await signOut(message: 'Your session expired. Please sign in again.');
        return;
      }
      await _auth.setSession(token);
      if (!_current(revision)) return;
      final session = _auth.currentSession;
      if (session == null ||
          session.user.id != previousOwnerId ||
          (session.refreshToken ?? '').isEmpty) {
        await signOut(message: 'Your session expired. Please sign in again.');
        return;
      }
      await _store.save(session.refreshToken!);
      if (!_current(revision)) return;
      await _saveCachedOwner(session.user);
      if (!_current(revision)) return;
      owner = session.user;
      _set(SessionPhase.active);
    } catch (error) {
      if (!_current(revision)) return;
      if (!_isTransient(error)) {
        // Revoked/invalid session logs out cleanly WITHOUT erasing local SQLite data.
        await signOut(message: 'Your session expired. Please sign in again.');
      }
    } finally {
      _refreshing = false;
    }
  }

  /// Called after normal login, Google login, confirmed signup, successful reset or restore.
  Future<void> admit() async {
    final session = _auth.currentSession;
    final token = session?.refreshToken;
    if (session == null || token == null || token.isEmpty) {
      await signOut(
        message: 'Sign-in could not be verified. Please try again.',
      );
      return;
    }
    final revision = ++_revision;
    _set(SessionPhase.restoring);
    try {
      await _store.save(token);
    } catch (_) {
      if (_current(revision)) {
        await signOut(
          message: 'Could not securely save sign-in on this phone.',
        );
      }
      return;
    }
    if (!_current(revision)) return;
    if (_auth.currentUser?.id != session.user.id) {
      await signOut();
      return;
    }
    await _saveCachedOwner(session.user);
    if (!_current(revision)) return;
    owner = session.user;
    _set(SessionPhase.active);
  }

  void _onAuth(AuthState event) {
    if (_disposed || owner == null) return;
    final current = _auth.currentSession;
    if (current == null ||
        current.user.id != owner!.id ||
        event.event == AuthChangeEvent.passwordRecovery) {
      if (!isOffline) {
        unawaited(
          signOut(message: 'Your session ended. Please sign in again.'),
        );
      }
      return;
    }
    if (!isOffline &&
        event.event == AuthChangeEvent.tokenRefreshed &&
        event.session?.refreshToken == current.refreshToken) {
      unawaited(_rotate(current, _revision));
    }
  }

  Future<void> _rotate(Session session, int revision) async {
    try {
      // Android serializes saves and clears so a late write cannot undo logout.
      await _store.save(session.refreshToken!);
      if (_current(revision)) await _saveCachedOwner(session.user);
    } catch (_) {
      if (_current(revision)) {
        await signOut(
          message: 'Could not securely update sign-in. Please sign in again.',
        );
      }
    }
  }

  Future<void> _clearProvider() async {
    try {
      await onClearExternalAuth?.call();
    } catch (_) {
      // A provider outage must not keep the local session open.
    }
  }

  Future<void> signOut({String? message}) async {
    if (_disposed || phase == SessionPhase.closing) return;
    final revision = ++_revision;
    owner = null;
    isOffline = false;
    _set(SessionPhase.closing);
    // Clear external account selection (Google SDK) without revoking authorization.
    unawaited(_clearProvider());
    // Hide all routes immediately. Clear the durable credential even if offline.
    final revoke = _revoke();
    try {
      await _store.clear();
    } catch (_) {
      await revoke;
      if (_current(revision)) _set(SessionPhase.storageError);
      return;
    }
    final confirmed = await revoke;
    if (!_current(revision)) return;
    if (_auth.currentSession != null) {
      _set(SessionPhase.storageError);
      return;
    }
    _set(
      SessionPhase.login,
      confirmed
          ? message
          : 'Signed out on this phone. Server sign-out could not be confirmed.',
    );
  }

  Future<bool> _revoke() async {
    try {
      await _auth.signOut(scope: SignOutScope.local);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_events.cancel());
    super.dispose();
  }
}
