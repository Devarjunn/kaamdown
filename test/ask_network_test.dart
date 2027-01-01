import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/features/ask/ask_client.dart';

AskClient clientFor(
  Future<http.Response> Function(http.Request) send, {
  String? session = 'fixture',
}) => AskClient(
  accessToken: () => session,
  publishableKey: 'public-test',
  client: MockClient(send),
);

void main() {
  test('Explicit unavailability wins even with kill switch off', () {
    for (final available in [false, true]) {
      for (final kill in [false, true]) {
        final state = AiAvailability.fromJson({
          'available': available,
          'kill_switch': kill,
        });
        expect(state.available, available && !kill);
      }
    }
  });

  test('Serializes fallback opt-in and withdrawal, deduplicates and retries failures', () async {
    final sent = <bool>[];
    final client = clientFor((req) async {
      expect(req.url.path, endsWith('/consent'));
      sent.add(jsonDecode(req.body)['ai_fallback_consent'] as bool);
      return http.Response('{}', sent.length == 2 ? 503 : 200);
    });
    Future<void> sync(bool enabled) =>
        client.syncPreferences(false, false, enabled, false);
    final first = sync(true);
    final duplicate = sync(true);
    final revoke = sync(false);
    await Future.wait([
      first,
      duplicate,
      expectLater(revoke, throwsA(isA<AiApiException>())),
    ]);
    await sync(false);
    await sync(false);
    expect(sent, [true, false, false]);
  });

  test('Signed out never dispatches, even to availability', () async {
    var count = 0;
    final client = clientFor((_) async {
      count++;
      return http.Response('{}', 200);
    }, session: null);
    await expectLater(
      client.fetchAvailability(),
      throwsA(isA<AiApiException>().having((e) => e.status, 'status', 401)),
    );
    expect(count, 0);
  });

  test(
    'Compatibility retry only follows a missing availability endpoint',
    () async {
      final paths = <String>[];
      final client = clientFor((req) async {
        paths.add(req.url.pathSegments.last);
        return paths.length == 1
            ? http.Response('<html/>', 404)
            : http.Response('{"available":true}', 200);
      });
      expect((await client.fetchAvailability()).available, isTrue);
      expect(paths, ['availability', 'usage']);
    },
  );

  for (final status in [
    301,
    400,
    401,
    403,
    409,
    413,
    429,
    500,
    502,
    503,
    504,
  ]) {
    test('Redacts body and preserves HTTP $status', () async {
      final client = clientFor((req) async {
        expect(req.followRedirects, isFalse);
        return http.Response('private message', status);
      });
      await expectLater(
        client.saveMemory('goal', 'fixture'),
        throwsA(
          isA<AiApiException>()
              .having((e) => e.status, 'status', status)
              .having((e) => e.message, 'message', isNot(contains('private'))),
        ),
      );
    });
  }
  test('Connection timeout remains retryable', () async {
    final client = clientFor((_) async => throw TimeoutException('fixture'));
    await expectLater(
      client.fetchAvailability(),
      throwsA(isA<AiApiException>().having((e) => e.code, 'code', 'timeout')),
    );
  });
  for (final intent in [
    'assistant',
    'extract',
    'summary',
    'plan',
    'edit',
    'bulk',
  ]) {
    test('Bounded UTF-8 text and personal-only fields for $intent', () async {
      final client = clientFor((req) async {
        expect(req.method, 'POST');
        final body =
            jsonDecode(utf8.decode(req.bodyBytes)) as Map<String, dynamic>;
        expect(body['text'], 'পরীক্ষা');
        expect(body.toString(), isNot(contains('PRIVATE')));
        if (intent == 'extract') {
          expect(body.containsKey('tasks'), isFalse);
          expect(body.containsKey('recent_turns'), isFalse);
        } else {
          expect(body['intent'], intent);
          expect(body['tasks'], hasLength(20));
          expect(body['tasks'][0]['title'], 'a' * 159);
          expect(body['recent_turns'], hasLength(6));
          expect(body['recent_turns'][0]['text'], 'b' * 399);
        }
        return http.Response.bytes(
          utf8.encode('{"reply":{"message":"明日"}}'),
          200,
        );
      });
      final result = await client.ask(
        text: 'পরীক্ষা',
        idempotencyKey: 'qa',
        localDate: '2026-12-29',
        localTime: '20:00',
        timeZone: 'Asia/Kolkata',
        outputLanguage: 'Bengali',
        spokenLocale: 'bn-IN',
        intent: intent,
        tasks: [
          for (var i = 1; i <= 21; i++)
            {
              'ref': 't$i',
              'title': '${'a' * 159}🚲',
              'notes': 'PRIVATE',
              'user_id': 'PRIVATE',
            },
        ],
        recentTurns: [
          {'role': 'user', 'text': 'PRIVATE'},
          for (var i = 0; i < 6; i++)
            {'role': 'user', 'text': '${'b' * 399}🌙', 'contact': 'PRIVATE'},
        ],
      );
      expect(result.reply.message, '明日');
    });
  }
}
