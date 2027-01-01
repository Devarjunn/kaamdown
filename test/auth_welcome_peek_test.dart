import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/app/hosted_supabase.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/auth/hosted_auth.dart';
import 'package:kaamdown/features/auth/pico_auth_mascot.dart';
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

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  const dir = String.fromEnvironment('AUTH_PEEK_PREVIEW_DIR');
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

  testWidgets(
    'Welcome pre-screen, shuffling taglines, curved Peek login/register, password privacy, and responsive states',
    (tester) async {
      var failLogin = false;
      var authenticated = 0;
      var offlineTapped = 0;

      final mock = MockClient((req) async {
        if (failLogin) {
          return http.Response(
            jsonEncode({'code': 'invalid_credentials', 'message': 'nope'}),
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({
            'access_token': 'tok',
            'refresh_token': 'ref',
            'token_type': 'bearer',
            'user': {'id': 'u1', 'email': 'pico@example.invalid'},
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
      final codes = StreamController<String>.broadcast();
      addTearDown(() async {
        await codes.close();
        auth.dispose();
        mock.close();
      });

      late GlobalKey captureKey;
      var pumpSeq = 0;
      Future<void> pumpAuth({
        Size size = const Size(390, 844),
        Brightness brightness = Brightness.light,
        bool reducedMotion = false,
        double viewInsetBottom = 0,
        double textScale = 1.0,
        TextDirection direction = TextDirection.ltr,
        String? notice,
      }) async {
        pumpSeq++;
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
                disableAnimations: reducedMotion,
                textScaler: TextScaler.linear(textScale),
                viewInsets: EdgeInsets.only(bottom: viewInsetBottom),
              ),
              child: Directionality(
                textDirection: direction,
                child: RepaintBoundary(
                  key: captureKey,
                  child: HostedAuth(
                    key: ValueKey('auth_$pumpSeq'),
                    auth: auth,
                    codes: codes.stream,
                    notice: notice,
                    onAuthenticated: () => authenticated++,
                    onContinueOffline: () => offlineTapped++,
                  ),
                ),
              ),
            ),
          ),
        );
        await settleFrames(tester);
      }

      // 1. Welcome pre-screen (Latch-inspired, NO tail!).
      await pumpAuth();
      expect(find.text('Come on in.'), findsOneWidget);
      expect(find.text('Life gets busy. Kaamdown.'), findsOneWidget);
      expect(find.byKey(const ValueKey('pico_tail_target')), findsNothing);
      expect(find.byKey(const ValueKey('pico_mascot_target')), findsOneWidget);
      await _capture(tester, captureKey, 'welcome_light');

      // Tagline shuffles smoothly!
      await tester.pump(const Duration(milliseconds: 3600));
      await settleFrames(tester);
      expect(find.text('Less on your mind. More in your day.'), findsOneWidget);

      // Dark welcome pre-screen.
      await pumpAuth(brightness: Brightness.dark);
      await _capture(tester, captureKey, 'welcome_dark');

      // Scenario A: tap "I already have an account" -> Peek curved Sign in screen!
      await pumpAuth();
      await tester.tap(
        find.widgetWithText(TextButton, 'I already have an account'),
      );
      await settleFrames(tester);
      expect(find.text('Welcome back!'), findsOneWidget);
      await _capture(tester, captureKey, 'login_peek_light');

      // Password focus covers eyes + Show password peeks without reading text.
      await tester.tap(find.widgetWithText(TextField, 'Password'));
      await settleFrames(tester);
      await _capture(tester, captureKey, 'login_password_cover_light');
      PicoAuthMascot pico() =>
          tester.widget<PicoAuthMascot>(find.byType(PicoAuthMascot));
      expect(pico().mood, PicoAuthMood.coveringEyes);
      final gaze = pico().inputLookRatio.value;
      for (final input in ['x', 'synthetic long input', '']) {
        await tester.enterText(
          find.widgetWithText(TextField, 'Password'),
          input,
        );
        await tester.pump();
        expect(pico().inputLookRatio.value, gaze);
        expect(pico().mood, PicoAuthMood.coveringEyes);
      }

      await tester.tap(find.byTooltip('Show password'));
      await settleFrames(tester);
      expect(pico().mood, PicoAuthMood.peekingPassword);
      await tester.pump(const Duration(milliseconds: 950));
      expect(pico().mood, PicoAuthMood.coveringEyes);
      final create = find.widgetWithText(TextButton, 'Create account');
      await tester.ensureVisible(create);
      await tester.tap(create);
      await settleFrames(tester);
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Password'))
            .obscureText,
        isTrue,
      );

      // Keyboard open shrinks Pico neatly.
      await pumpAuth(viewInsetBottom: 280, notice: 'Your session expired.');
      expect(find.text('Welcome back!'), findsOneWidget);
      await _capture(tester, captureKey, 'login_keyboard_light');

      // Dark Create account curved screen (Scenario A from Welcome).
      await pumpAuth(brightness: Brightness.dark);
      await tester.tap(find.widgetWithText(TextButton, 'Create account'));
      await settleFrames(tester);
      expect(find.text("Let's get started!"), findsOneWidget);
      await _capture(tester, captureKey, 'register_peek_dark');

      // Scenario B: notice bypasses Welcome and opens directly on Sign in with notice.
      failLogin = true;
      await pumpAuth(brightness: Brightness.dark, notice: 'Please sign in.');
      expect(find.text('Welcome back!'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Email'),
        'pico@example.invalid',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'wrong',
      );
      await tester.tap(find.widgetWithText(TextButton, 'Sign in'));
      await settleFrames(tester);
      expect(find.textContaining('Sign-in failed'), findsOneWidget);
      await _capture(tester, captureKey, 'login_error_dark');

      // Offline & valid login work cleanly.
      await tester.tap(find.text('Continue offline (on this device)'));
      await settleFrames(tester);
      expect(offlineTapped, 1);

      failLogin = false;
      await tester.tap(find.widgetWithText(TextButton, 'Sign in'));
      await settleFrames(tester);
      expect(authenticated, 1);

      // Compact, landscape, 200% text, and RTL Urdu render with zero overflows!
      await pumpAuth(size: const Size(360, 740), reducedMotion: true);
      await pumpAuth(size: const Size(800, 420), reducedMotion: true);
      await pumpAuth(
        size: const Size(390, 844),
        textScale: 2.0,
        reducedMotion: true,
      );
      await pumpAuth(
        size: const Size(390, 844),
        direction: TextDirection.rtl,
        reducedMotion: true,
      );

      addTearDown(() => tester.binding.setSurfaceSize(null));
    },
  );
}
