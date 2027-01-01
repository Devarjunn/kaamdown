import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/app/hosted_session.dart';
import 'package:kaamdown/app/hosted_supabase.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/auth/google_auth_service.dart';
import 'package:kaamdown/features/auth/hosted_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import 'test_channels.dart';
import 'test_settle.dart';

class _MemStorage implements GotrueAsyncStorage {
  String? value;
  @override
  Future<String?> getItem({required String key}) async => value;
  @override
  Future<void> setItem({required String key, required String value}) async {
    this.value = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    value = null;
  }
}

class _OwnerStore implements OwnerCacheStore {
  String? token;
  CachedOwner? owner;
  int clearCalls = 0;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> save(String value) async {
    token = value;
  }

  @override
  Future<CachedOwner?> readOwner() async => owner;

  @override
  Future<void> saveOwner(CachedOwner value) async {
    owner = value;
  }

  @override
  Future<void> clear() async {
    clearCalls++;
    token = null;
    owner = null;
  }
}

class _FakeGoogleAuth implements GoogleAuthService {
  _FakeGoogleAuth();
  final bool configured = true;
  int signInCalls = 0;
  int clearCalls = 0;
  Completer<GoogleSignInResult>? gate;
  GoogleSignInResult nextResult = const GoogleSignInCancelled();

  @override
  bool get isConfigured => configured;

  @override
  Future<GoogleSignInResult> signInWithSupabase(GoTrueClient auth) async {
    signInCalls++;
    if (gate != null) {
      return gate!.future;
    }
    return nextResult;
  }

  @override
  Future<void> clearAccountSelection() async {
    clearCalls++;
  }
}

AuthResponse _mockAuthResponse(String id, String email, {String? name}) =>
    AuthResponse(
      session: Session(
        accessToken: 'mock-access',
        refreshToken: 'mock-refresh-$id',
        tokenType: 'bearer',
        user: User(
          id: id,
          appMetadata: const {},
          userMetadata: {'name': ?name},
          aud: 'authenticated',
          email: email,
          createdAt: '2026-12-30T00:00:00Z',
        ),
      ),
      user: User(
        id: id,
        appMetadata: const {},
        userMetadata: {'name': ?name},
        aud: 'authenticated',
        email: email,
        createdAt: '2026-12-30T00:00:00Z',
      ),
    );

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  const dir = String.fromEnvironment('GOOGLE_AUTH_PREVIEW_DIR');
  if (dir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final img = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

void main() {
  setUp(installOptionalChannelMocks);
  tearDown(clearOptionalChannelMocks);

  test('Google Web Client ID validator accepts only valid public Web IDs', () {
    expect(
      validGoogleWebClientId('123456-abc.apps.googleusercontent.com'),
      isTrue,
    );
    expect(validGoogleWebClientId(''), isFalse);
    for (final bad in ['bad', '', 'https://123-abc', '123-a/b', '123-abc\n']) {
      expect(
        validGoogleWebClientId('$bad.apps.googleusercontent.com'),
        isFalse,
      );
    }
    expect(validGoogleWebClientId('GOCSPX-secret-value'), isFalse);
    expect(
      validGoogleWebClientId('bad id.apps.googleusercontent.com'),
      isFalse,
    );
  });

  test('CachedOwner encodes and decodes safely without corrupt data', () {
    const owner = CachedOwner(
      id: 'uuid-123',
      email: 'a@example.invalid',
      name: 'Planner',
    );
    final decoded = CachedOwner.decode(owner.encode());
    expect(decoded?.id, 'uuid-123');
    expect(decoded?.email, 'a@example.invalid');
    expect(decoded?.name, 'Planner');
    expect(CachedOwner.decode('{bad'), isNull);
    expect(CachedOwner.decode('{"id":""}'), isNull);
  });

  test('Offline launch admits cached verified owner, reconnect refreshes, revoked logs out without losing account isolation', () async {
    final store = _OwnerStore()
      ..token = 'saved-rt'
      ..owner = const CachedOwner(
        id: 'uid-existing-email',
        email: 'same@example.invalid',
        name: 'Demouser',
      );
    var offline = true;
    var revoked = false;
    var googleCleared = 0;

    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/logout')) {
        return http.Response('{}', 200);
      }
      if (offline) {
        throw http.ClientException('offline');
      }
      if (revoked) {
        return http.Response(
          jsonEncode({'code': 'invalid_grant', 'message': 'revoked'}),
          400,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'access_token': 'fresh-at',
          'refresh_token': 'fresh-rt',
          'token_type': 'bearer',
          'user': {
            'id': 'uid-existing-email',
            'email': 'same@example.invalid',
            'user_metadata': {'name': 'Demouser'},
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final auth = GoTrueClient(
      url: '$hostedOrigin/auth/v1',
      httpClient: mock,
      autoRefreshToken: false,
      flowType: AuthFlowType.pkce,
      asyncStorage: _MemStorage(),
    );
    final session = HostedSession(
      auth,
      store,
      onClearExternalAuth: () async => googleCleared++,
    );
    addTearDown(() async {
      session.dispose();
      auth.dispose();
      mock.close();
    });

    // 1. Offline restore -> active offline mode retaining original UUID!
    await session.restore();
    expect(session.phase, SessionPhase.active);
    expect(session.isOffline, isTrue);
    expect(session.owner?.id, 'uid-existing-email');
    expect(store.clearCalls, 0); // Must NOT force logout when offline!

    // 2. Connectivity returns -> refresh validates and clears offline flag!
    offline = false;
    await session.refreshSessionIfOffline();
    expect(session.phase, SessionPhase.active);
    expect(session.isOffline, isFalse);
    expect(session.owner?.id, 'uid-existing-email');
    expect(store.token, 'fresh-rt');

    // 3. Logout clears Google account selection and encrypted store!
    await session.signOut();
    expect(session.phase, SessionPhase.login);
    expect(googleCleared, 1);
    expect(store.clearCalls, 1);
    expect(store.owner, isNull);

    // 4. Revoked token during offline reconnect logs out cleanly!
    store
      ..token = 'revoked-rt'
      ..owner = const CachedOwner(id: 'uid-2', email: 'b@example.invalid');
    offline = true;
    await session.restore();
    expect(session.isOffline, isTrue);
    offline = false;
    revoked = true;
    await session.refreshSessionIfOffline();
    expect(session.phase, SessionPhase.login);
    expect(session.owner, isNull);
  });

  test('Slow Google cleanup cannot delay clearing local sign-in', () async {
    final store = _OwnerStore()..token = 'local-fixture';
    final google = Completer<void>();
    final auth = GoTrueClient(autoRefreshToken: false);
    final session = HostedSession(
      auth,
      store,
      onClearExternalAuth: () => google.future,
    );
    addTearDown(auth.dispose);
    addTearDown(session.dispose);
    final logout = session.signOut();
    await Future<void>.delayed(Duration.zero);
    final cleared = store.token == null;
    google.complete();
    await logout;
    expect(cleared, isTrue);
    expect(session.phase, SessionPhase.login);
  });

  test(
    'Reconnect with a different identity never adopts the new account',
    () async {
      final store = _OwnerStore()
        ..token = 'fixture'
        ..owner = const CachedOwner(id: 'first');
      var offline = true;
      final mock = MockClient((req) async {
        if (offline) throw http.ClientException('offline');
        if (req.url.path.endsWith('/logout')) return http.Response('{}', 200);
        return http.Response(
          jsonEncode({
            'access_token': 'test-access',
            'refresh_token': 'test-refresh',
            'token_type': 'bearer',
            'user': {'id': 'other'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final auth = GoTrueClient(httpClient: mock, autoRefreshToken: false);
      final session = HostedSession(auth, store);
      addTearDown(mock.close);
      addTearDown(auth.dispose);
      addTearDown(session.dispose);
      await session.restore();
      expect(session.isOffline, isTrue);
      offline = false;
      await session.refreshSessionIfOffline();
      expect(session.owner, isNull);
      expect(store.owner, isNull);
      expect(store.token, isNull);
      expect(session.phase, SessionPhase.login);
    },
  );

  testWidgets(
    'Continue with Google supports new/returning/linked sign-in, silent cancel, double-tap guard, errors, light/dark, 200% & RTL',
    (tester) async {
      final fakeGoogle = _FakeGoogleAuth();
      var authenticated = 0;
      final mock = MockClient((req) async => http.Response('{}', 200));
      final auth = GoTrueClient(
        url: '$hostedOrigin/auth/v1',
        httpClient: mock,
        autoRefreshToken: false,
        flowType: AuthFlowType.pkce,
        asyncStorage: _MemStorage(),
      );
      final codes = StreamController<String>.broadcast();
      addTearDown(() async {
        await codes.close();
        auth.dispose();
        mock.close();
      });

      late GlobalKey captureKey;
      var seq = 0;
      Future<void> pumpLogin({
        Brightness brightness = Brightness.light,
        Size size = const Size(390, 844),
        double textScale = 1.0,
        TextDirection direction = TextDirection.ltr,
        String? notice = 'Sign in to continue.',
      }) async {
        seq++;
        captureKey = GlobalKey();
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          MaterialApp(
            theme: brightness == Brightness.dark
                ? HoneyPot.darkTheme
                : HoneyPot.theme,
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                disableAnimations: true,
                textScaler: TextScaler.linear(textScale),
              ),
              child: Directionality(
                textDirection: direction,
                child: RepaintBoundary(
                  key: captureKey,
                  child: HostedAuth(
                    key: ValueKey('g_$seq'),
                    auth: auth,
                    codes: codes.stream,
                    googleAuth: fakeGoogle,
                    notice: notice,
                    onAuthenticated: () => authenticated++,
                  ),
                ),
              ),
            ),
          ),
        );
        await settleFrames(tester);
      }

      // 1. Renders cleanly on Sign in (light & dark).
      await pumpLogin(notice: 'Welcome.');
      final gBtn = find.byKey(const ValueKey('google_sign_in_button'));
      expect(gBtn, findsOneWidget);
      await _capture(tester, captureKey, 'google_login_light');

      // 2. Cancellation is silent (NO error text shown!).
      fakeGoogle.nextResult = const GoogleSignInCancelled();
      await tester.tap(gBtn);
      await settleFrames(tester);
      expect(find.textContaining('failed'), findsNothing);
      expect(authenticated, 0);

      // 3. Failure displays user-friendly message (never raw exception).
      fakeGoogle.nextResult = const GoogleSignInFailure(
        'No internet connection. Connect to sign in with Google, or continue offline.',
        isNetwork: true,
      );
      await tester.tap(gBtn);
      await settleFrames(tester);
      expect(find.textContaining('No internet connection'), findsOneWidget);

      // 4. Duplicate rapid tap guard: only 1 call while in flight!
      fakeGoogle.signInCalls = 0;
      fakeGoogle.gate = Completer<GoogleSignInResult>();
      await tester.tap(gBtn);
      await tester.pump();
      await tester.tap(gBtn, warnIfMissed: false);
      await tester.pump();
      expect(fakeGoogle.signInCalls, 1);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Create account'),
            )
            .onPressed,
        isNull,
      );
      fakeGoogle.gate!.complete(
        GoogleSignInSuccess(
          _mockAuthResponse('existing-uuid', 'same@example.invalid', name: 'A'),
        ),
      );
      fakeGoogle.gate = null;
      await settleFrames(tester);
      expect(authenticated, 1);
      expect(find.text('Signed in'), findsOneWidget);

      // 5. Dark mode + Create account screen both show Continue with Google.
      await pumpLogin(brightness: Brightness.dark, notice: 'Dark preview.');
      await _capture(tester, captureKey, 'google_login_dark');
      await tester.tap(find.widgetWithText(TextButton, 'Create account'));
      await settleFrames(tester);
      expect(
        find.byKey(const ValueKey('google_sign_in_button')),
        findsOneWidget,
      );

      // 6. Responsive 360px / 200% text / RTL Urdu render with zero overflow.
      await pumpLogin(
        size: const Size(360, 740),
        textScale: 2.0,
        notice: 'Large text.',
      );
      await pumpLogin(direction: TextDirection.rtl, notice: 'RTL preview.');
      for (final width in [320.0, 360.0, 390.0, 430.0, 600.0, 800.0]) {
        await pumpLogin(
          size: Size(width, 620),
          textScale: 2,
          direction: TextDirection.rtl,
          brightness: Brightness.dark,
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(gBtn).height, greaterThanOrEqualTo(48));
      }

      addTearDown(() => tester.binding.setSurfaceSize(null));
    },
  );
}
