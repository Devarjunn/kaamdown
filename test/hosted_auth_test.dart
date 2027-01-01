import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/app/hosted_supabase.dart';
import 'package:kaamdown/app/kaamdown_app.dart';
import 'package:kaamdown/app/theme/honey_pot.dart';
import 'package:kaamdown/features/auth/hosted_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

class _Verifier implements GotrueAsyncStorage {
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

void main() {
  test(
    'Hosted settings and transport reject mixed origins and redirects',
    () async {
      const key = 'sb_publishable_example';
      expect(validHostedSettings(hostedOrigin, key), isTrue);
      expect(validHostedSettings(hostedOrigin, ''), isFalse);
      expect(validHostedSettings(hostedOrigin, 'sb_secret_example'), isFalse);
      expect(validHostedSettings('http://127.0.0.1:54321', key), isFalse);
      expect(validHostedSettings('$hostedOrigin.wrong.example', key), isFalse);
      final requests = <http.Request>[];
      final client = HostedTransport(
        MockClient((request) async {
          requests.add(request);
          return http.Response(
            '',
            302,
            headers: {'location': 'https://wrong.example'},
          );
        }),
      );
      addTearDown(client.close);
      for (final origin in [
        'http://127.0.0.1:54321',
        '$hostedOrigin.wrong.example',
        hostedOrigin.replaceFirst('https://', 'https://other@'),
      ]) {
        await expectLater(
          client.get(Uri.parse(origin)),
          throwsA(isA<http.ClientException>()),
        );
      }
      await client.get(Uri.parse('$hostedOrigin/auth/v1/user'));
      expect(requests.single.followRedirects, isFalse);
    },
  );

  group('Hosted email links with mocked HTTP only', () {
    const email = 'planner@example.invalid';
    const user = {'id': 'test-owner', 'email': email};
    const session = {
      'access_token': 'mock-access',
      'refresh_token': 'mock-refresh',
      'token_type': 'bearer',
      'user': user,
    };
    late _Verifier verifier;
    late StreamController<String> codes;
    late List<http.Request> requests;
    late GoTrueClient auth;
    late int admissions;

    Map<String, dynamic> body(http.Request request) =>
        jsonDecode(request.body) as Map<String, dynamic>;

    void startClient() {
      codes = StreamController<String>();
      addTearDown(codes.close);
      final mock = MockClient((request) async {
        requests.add(request);
        http.Response json(Object data, [int status = 200]) => http.Response(
          jsonEncode(data),
          status,
          headers: {
            'content-type': 'application/json',
            'x-supabase-api-version': '2024-01-01',
          },
        );
        http.Response error(String code) =>
            json({'code': code, 'message': 'Rejected'}, 400);
        switch (request.url.path) {
          case '/auth/v1/signup':
            return json(user);
          case '/auth/v1/user':
            if (body(request)['password'] == 'weak') {
              return error('weak_password');
            }
            return json(user);
          case '/auth/v1/token':
            if (request.url.queryParameters['grant_type'] == 'pkce') {
              if (body(request)['auth_code'] == 'expired-link') {
                return error('flow_state_expired');
              }
              return json(session);
            }
            return switch (body(request)['password']) {
              'unconfirmed' => error('email_not_confirmed'),
              'incorrect' => error('invalid_credentials'),
              _ => json(session),
            };
          case '/auth/v1/logout':
          case '/auth/v1/recover':
          case '/auth/v1/resend':
            return json({});
          default:
            throw StateError('Unexpected auth route');
        }
      });
      auth = GoTrueClient(
        url: '$hostedOrigin/auth/v1',
        httpClient: mock,
        autoRefreshToken: false,
        flowType: AuthFlowType.pkce,
        asyncStorage: verifier,
      );
      addTearDown(auth.dispose);
      addTearDown(mock.close);
    }

    setUp(() {
      admissions = 0;
      requests = [];
      verifier = _Verifier();
      startClient();
    });

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        KaamdownApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: HostedAuth(
                auth: auth,
                codes: codes.stream,
                onAuthenticated: () => admissions++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Navigate from the new Welcome pre-screen to Sign in.
      final existing = find.widgetWithText(
        TextButton,
        'I already have an account',
      );
      if (existing.evaluate().isNotEmpty) {
        await tester.ensureVisible(existing);
        await tester.pumpAndSettle();
        await tester.tap(existing);
        await tester.pumpAndSettle();
      }
    }

    Finder button(String label) => find.widgetWithText(TextButton, label);

    Future<void> press(WidgetTester tester, String label) async {
      final target = button(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Profile recovery opens the existing reset form without sending email',
      (tester) async {
        await tester.pumpWidget(
          KaamdownApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: HostedAuth(
                  auth: auth,
                  codes: codes.stream,
                  startRecovery: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Send reset link'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        expect(requests, isEmpty);
        await press(tester, 'Back to sign in');
        expect(find.text('Forgot password?'), findsOneWidget);
      },
    );

    Future<void> login(WidgetTester tester, String password) async {
      await tester.enterText(find.byType(TextField).first, email);
      await tester.enterText(find.byType(TextField).last, password);
      await press(tester, 'Sign in');
    }

    Future<void> register(WidgetTester tester) async {
      await press(tester, 'Create account');
      final fields = find.byType(TextField);
      await tester.enterText(fields.first, 'Planner');
      await tester.enterText(fields.at(1), email);
      await tester.enterText(fields.last, 'example only');
      await press(tester, 'Create account');
    }

    void expectEmailPost(String endpoint, {String? type}) {
      final request = requests.last;
      final payload = body(request);
      expect(request.method, 'POST');
      expect(request.url.path, '/auth/v1/$endpoint');
      expect(
        request.url.queryParameters['redirect_to'],
        'kaamdown.egjzqcrcmldgcfmzgkuv://auth/callback',
      );
      expect(payload['code_challenge_method'], 's256');
      expect(payload['code_challenge'], isNotEmpty);
      expect(payload['email'], email);
      if (type != null) {
        expect(payload['type'], type);
      }
    }

    void expectExchange(String code, String saved) {
      final request = requests.last;
      expect(request.method, 'POST');
      expect(request.url.path, '/auth/v1/token');
      expect(request.url.queryParameters['grant_type'], 'pkce');
      expect(body(request)['auth_code'], code);
      expect(body(request)['code_verifier'], saved.split('/').first);
      expect(verifier.value, isNull);
    }

    testWidgets(
      'Signup link signs in, clears the verifier and allows password retry',
      (tester) async {
        await open(tester);
        await register(tester);
        expectEmailPost('signup');
        expect(
          find.textContaining('Open the confirmation link'),
          findsOneWidget,
        );
        expect(button('Resend confirmation'), findsOneWidget);
        expect(find.text('Signed in'), findsNothing);
        final saved = verifier.value!;
        codes.add('confirmation-link');
        await tester.pumpAndSettle();
        expectExchange('confirmation-link', saved);
        expect(admissions, 1);
        expect(find.text('Email confirmed.'), findsOneWidget);
        expect(auth.currentUser?.email, email);
        await press(tester, 'Sign out');
        expect(auth.currentSession, isNull);
        expect(find.text(email), findsNothing);
        expect(button('Resend confirmation'), findsNothing);
        await login(tester, 'incorrect');
        expect(find.textContaining('Sign-in failed'), findsOneWidget);
        expect(button('Resend confirmation'), findsNothing);
        await login(tester, 'example only');
        expect(find.text('Signed in'), findsOneWidget);
      },
    );

    testWidgets(
      'Unconfirmed login reveals a second action beside Forgot password',
      (tester) async {
        await open(tester);
        final label = tester.widget<Text>(find.text('Create account')).style!;
        expect(label.fontSize, 20);
        expect(label.fontWeight!.value, greaterThanOrEqualTo(700));
        expect(button('Resend confirmation'), findsNothing);
        await login(tester, 'unconfirmed');
        expect(
          find.text(
            'Confirm your email first. Tap Resend confirmation for a new link.',
          ),
          findsOneWidget,
        );
        final forgot = tester.getRect(button('Forgot password?'));
        final resend = tester.getRect(button('Resend confirmation'));
        expect(resend.left - forgot.right, closeTo(8, 0.1));
        expect(resend.center.dy, closeTo(forgot.center.dy, 0.1));
        await press(tester, 'Resend confirmation');
        expectEmailPost('resend', type: 'signup');
        expect(find.textContaining('open the latest link'), findsOneWidget);
        expect(find.text(email), findsOneWidget);
        expect(button('Resend confirmation'), findsOneWidget);
        codes.add('resent-link');
        await tester.pumpAndSettle();
        expect(find.text('Email confirmed.'), findsOneWidget);
      },
    );

    testWidgets(
      'Cold recovery stays on password change until a valid update succeeds',
      (tester) async {
        await open(tester);
        await press(tester, 'Forgot password?');
        await tester.enterText(find.byType(TextField), email);
        await press(tester, 'Send reset link');
        expectEmailPost('recover');
        final saved = verifier.value!;
        await tester.pumpWidget(const SizedBox.shrink());
        // Recreate the client with only the verifier from the prior launch.
        startClient();
        expect(auth.currentSession, isNull);
        codes.add('recovery-link');
        await open(tester);
        expectExchange('recovery-link', saved);
        expect(admissions, 0);
        expect(find.text('Choose a new password'), findsOneWidget);
        expect(find.text('Signed in'), findsNothing);
        final fields = find.byType(TextField);
        await tester.enterText(fields.first, 'different password');
        await press(tester, 'Save new password');
        expect(find.textContaining('do not match'), findsOneWidget);
        expect(requests, hasLength(2));
        codes.add('second-link');
        await tester.pumpAndSettle();
        expect(requests, hasLength(2));
        expect(find.text('Signed in'), findsNothing);
        for (final password in ['weak', 'different password']) {
          await tester.enterText(fields.first, password);
          await tester.enterText(fields.last, password);
          await press(tester, 'Save new password');
          expect(requests.last.method, 'PUT');
          expect(requests.last.url.path, '/auth/v1/user');
          if (password == 'weak') {
            expect(admissions, 0);
            expect(find.text('Signed in'), findsNothing);
            expect(button('Cancel and sign out'), findsOneWidget);
          }
        }
        expect(find.text('Password updated.'), findsOneWidget);
        expect(admissions, 1);
        expect(find.text('Signed in'), findsOneWidget);
      },
    );

    testWidgets('Invalid, unsolicited and expired links cannot sign in', (
      tester,
    ) async {
      await open(tester);
      for (final code in ['', 'missing-verifier']) {
        codes.add(code);
        await tester.pumpAndSettle();
        expect(find.textContaining('invalid or expired'), findsOneWidget);
        expect(button('Resend confirmation'), findsNothing);
        expect(requests, isEmpty);
      }
      await register(tester);
      codes.add('expired-link');
      await tester.pumpAndSettle();
      expect(find.textContaining('invalid or expired'), findsOneWidget);
      expect(auth.currentSession, isNull);
      await press(tester, 'Resend confirmation');
      expectEmailPost('resend', type: 'signup');
      codes.add('new-link');
      await tester.pumpAndSettle();
      expect(find.text('Email confirmed.'), findsOneWidget);
    });

    testWidgets('Cancelling recovery signs out and prevents replay', (
      tester,
    ) async {
      await open(tester);
      await press(tester, 'Forgot password?');
      await tester.enterText(find.byType(TextField), email);
      await press(tester, 'Send reset link');
      expect(button('Resend confirmation'), findsNothing);
      codes.add('reset-link');
      await tester.pumpAndSettle();
      await press(tester, 'Cancel and sign out');
      expect(admissions, 0);
      expect(auth.currentSession, isNull);
      expect(button('Sign in'), findsOneWidget);
      final count = requests.length;
      codes.add('reset-link');
      await tester.pumpAndSettle();
      expect(requests, hasLength(count));
      expect(find.textContaining('invalid or expired'), findsOneWidget);
      expect(find.text('Signed in'), findsNothing);
    });

    testWidgets(
      '360 by 760 at 200% stacks both sign-in actions without overflow',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 760);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          MaterialApp(
            theme: HoneyPot.theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: HostedAuth(auth: auth, codes: codes.stream),
          ),
        );
        await tester.pumpAndSettle();
        await press(tester, 'I already have an account');
        await login(tester, 'unconfirmed');
        final resend = button('Resend confirmation');
        await tester.ensureVisible(resend);
        await tester.pumpAndSettle();
        final forgot = tester.getRect(button('Forgot password?'));
        expect(tester.getRect(resend).top, greaterThan(forgot.bottom));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
