import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase/supabase.dart';

/// Environment key matching Kaamdown's existing `--dart-define` convention.
/// Pass ONLY the Google OAuth **Web** Client ID — NEVER a client secret!
const String googleWebClientIdFromEnv = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
);

bool validGoogleWebClientId(String value) =>
    RegExp(r'^\d+-[a-zA-Z0-9_-]+\.apps\.googleusercontent\.com$')
        .hasMatch(value);

sealed class GoogleSignInResult {
  const GoogleSignInResult();
}

final class GoogleSignInSuccess extends GoogleSignInResult {
  const GoogleSignInSuccess(this.response);
  final AuthResponse response;
}

final class GoogleSignInCancelled extends GoogleSignInResult {
  const GoogleSignInCancelled();
}

final class GoogleSignInFailure extends GoogleSignInResult {
  const GoogleSignInFailure(this.message, {this.isNetwork = false});
  final String message;
  final bool isNetwork;
}

abstract interface class GoogleAuthService {
  bool get isConfigured;
  Future<GoogleSignInResult> signInWithSupabase(GoTrueClient auth);

  /// Clears Google SDK account selection so the picker reappears next login,
  /// without revoking the user's Google authorization.
  Future<void> clearAccountSelection();
}

/// Native Android Google Sign-In (`google_sign_in` v7 + Supabase `signInWithIdToken`).
/// - Requests ONLY basic identity (`email`, `profile`) — zero Gmail/Drive/Calendar/Contacts scopes.
/// - Never embeds client secrets, never prints tokens, never opens browser OAuth redirects.
/// - Relies on Supabase's verified identity linking (preserves existing user UUID, tasks & settings).
class NativeGoogleAuthService implements GoogleAuthService {
  NativeGoogleAuthService({required String webClientId, GoogleSignIn? signIn})
    : _webClientId = webClientId.trim(),
      _signIn = signIn ?? GoogleSignIn.instance;

  final String _webClientId;
  final GoogleSignIn _signIn;
  bool _initialized = false;
  bool _inFlight = false;

  static const _basicScopes = <String>['email', 'profile'];

  @override
  bool get isConfigured => validGoogleWebClientId(_webClientId);

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await _signIn.initialize(serverClientId: _webClientId);
    _initialized = true;
  }

  @override
  Future<GoogleSignInResult> signInWithSupabase(GoTrueClient auth) async {
    if (!isConfigured) {
      return const GoogleSignInFailure(
        'Google sign-in is not configured yet. Please use email for now.',
      );
    }
    if (_inFlight) {
      return const GoogleSignInCancelled();
    }
    _inFlight = true;
    try {
      await _ensureInitialized();
      final account = await _signIn.authenticate(scopeHint: _basicScopes);
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        return const GoogleSignInFailure(
          'Could not verify your Google account. Check app OAuth configuration and try again.',
        );
      }

      // Optional access token for Supabase; failure here does not block valid ID-token auth.
      String? accessToken;
      try {
        final authz = await account.authorizationClient.authorizationForScopes(
          _basicScopes,
        );
        accessToken = authz?.accessToken;
      } catch (_) {
        accessToken = null;
      }

      final response = await auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );
      if (response.session == null || response.user == null) {
        return const GoogleSignInFailure(
          'Google sign-in could not be completed. Please try again.',
        );
      }
      return GoogleSignInSuccess(response);
    } on GoogleSignInException catch (error) {
      return _mapGoogleException(error);
    } on AuthRetryableFetchException {
      return const GoogleSignInFailure(
        'No internet connection. Connect to sign in with Google, or continue offline.',
        isNetwork: true,
      );
    } on AuthException catch (error) {
      return _mapAuthException(error);
    } on PlatformException catch (error) {
      final msg = (error.message ?? '').toLowerCase();
      if (msg.contains('network') || msg.contains('offline')) {
        return const GoogleSignInFailure(
          'No internet connection. Connect to sign in with Google, or continue offline.',
          isNetwork: true,
        );
      }
      if (msg.contains('play services') || msg.contains('api unavailable')) {
        return const GoogleSignInFailure(
          'Google Play Services is unavailable on this phone. Please use email instead.',
        );
      }
      return const GoogleSignInFailure(
        'Could not open Google sign-in on this phone. Please try again or use email.',
      );
    } catch (_) {
      return const GoogleSignInFailure(
        'Google sign-in failed. Check your connection and try again.',
      );
    } finally {
      _inFlight = false;
    }
  }

  GoogleSignInResult _mapGoogleException(GoogleSignInException error) {
    final desc = (error.description ?? '').toLowerCase();
    // Android Credential Manager sometimes reports SHA-1 / package / OAuth misconfig
    // as `canceled` with "[16] Account reauth failed" or developer error hints.
    if (error.code == GoogleSignInExceptionCode.canceled) {
      final looksLikeConfigFailure =
          desc.contains('[16]') ||
          desc.contains('reauth failed') ||
          desc.contains('developer error') ||
          desc.contains('sha-1') ||
          desc.contains('signature');
      if (looksLikeConfigFailure) {
        return const GoogleSignInFailure(
          'Google sign-in configuration mismatch. Check the Android SHA-1 and Web Client ID.',
        );
      }
      return const GoogleSignInCancelled();
    }
    return switch (error.code) {
      GoogleSignInExceptionCode.clientConfigurationError ||
      GoogleSignInExceptionCode.providerConfigurationError =>
        const GoogleSignInFailure(
          'Google sign-in is not configured properly for this app.',
        ),
      GoogleSignInExceptionCode.uiUnavailable => const GoogleSignInFailure(
        'Google sign-in could not open right now. Please try again or use email.',
      ),
      GoogleSignInExceptionCode.interrupted => const GoogleSignInCancelled(),
      _ => const GoogleSignInFailure(
        'Could not complete Google sign-in. Please try again.',
      ),
    };
  }

  GoogleSignInResult _mapAuthException(AuthException error) {
    final code = error.code ?? '';
    return switch (code) {
      'provider_disabled' => const GoogleSignInFailure(
        'Google sign-in is not enabled yet. Please sign in with email.',
      ),
      'over_request_rate_limit' => const GoogleSignInFailure(
        'Too many sign-in attempts. Wait a moment and try again.',
      ),
      'identity_already_exists' ||
      'email_conflict_identity_not_deletable' => const GoogleSignInFailure(
        'This account is already linked to another sign-in method. Sign in with email first.',
      ),
      'signup_disabled' => const GoogleSignInFailure(
        'New sign-ups are currently closed.',
      ),
      _ => const GoogleSignInFailure(
        'Could not sign in with Google. Please try again or use email.',
      ),
    };
  }

  @override
  Future<void> clearAccountSelection() async {
    try {
      if (_initialized) {
        await _signIn.signOut();
      }
    } catch (_) {
      // Never block logout if Google Play Services is offline or unavailable.
    }
  }
}
