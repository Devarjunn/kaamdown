import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kaamdown/app/hosted_session.dart';
import 'package:kaamdown/app/hosted_supabase.dart';
import 'package:kaamdown/features/tasks/hosted_tasks.dart';
import 'package:kaamdown/features/tasks/personal_tasks.dart';
import 'package:kaamdown/features/tasks/task_change.dart';
import 'package:supabase/supabase.dart';

class _Store implements SessionStore {
  String? saved;
  bool failSave = false;

  @override
  Future<String?> read() async => saved;

  @override
  Future<void> save(String token) async {
    if (failSave) throw StateError('storage unavailable');
    saved = token;
  }

  @override
  Future<void> clear() async {
    saved = null;
  }
}

class _Offline extends GoTrueClient {
  _Offline()
    : super(
        autoRefreshToken: false,
        httpClient: MockClient((_) async => http.Response('', 503)),
      );

  @override
  Future<AuthResponse> setSession(
    String refreshToken, {
    String? accessToken,
  }) async {
    throw AuthRetryableFetchException();
  }
}

// PostgREST reads the original method and headers when parsing a response.
http.Response _json(http.Request request, Object data, [int status = 200]) =>
    http.Response(
      jsonEncode(data),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );

Map<String, Object> _session(String owner, String refresh) => {
  'access_token': 'mock-access',
  'refresh_token': refresh,
  'token_type': 'bearer',
  'user': {'id': owner},
};

void main() {
  group('Hosted session boundary', () {
    late _Store store;
    late GoTrueClient auth;
    late HostedSession gate;
    late int rotations;
    late String owner;
    late bool invalid;

    setUp(() {
      rotations = 0;
      owner = 'first';
      invalid = false;
      store = _Store();
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/logout')) {
          return _json(request, {});
        }
        if (invalid) {
          return _json(request, {
            'error_code': 'refresh_token_not_found',
            'msg': 'Expired',
          }, 400);
        }
        return _json(request, _session(owner, 'rotation-${++rotations}'));
      });
      auth = GoTrueClient(httpClient: mock, autoRefreshToken: false);
      gate = HostedSession(auth, store);
      addTearDown(mock.close);
      addTearDown(auth.dispose);
      addTearDown(gate.dispose);
    });

    test('Restoration hides private content, rotates credentials and clears on logout', () async {
      store.saved = 'old';
      final pending = gate.restore();
      expect(gate.phase, SessionPhase.restoring);
      expect(gate.owner, isNull);
      await pending;
      expect(gate.phase, SessionPhase.active);
      expect(gate.owner?.id, 'first');
      expect(store.saved, 'rotation-1');
      await auth.refreshSession();
      await Future<void>.delayed(Duration.zero);
      expect(store.saved, 'rotation-2');
      final logout = gate.signOut();
      expect(gate.owner, isNull);
      await logout;
      expect(store.saved, isNull);
      expect(auth.currentSession, isNull);
      expect(gate.phase, SessionPhase.login);
    });

    test('Network failure preserves the credential while rejected refresh removes it', () async {
      store.saved = 'old';
      final offline = _Offline();
      final blocked = HostedSession(offline, store);
      addTearDown(offline.dispose);
      addTearDown(blocked.dispose);
      await blocked.restore();
      expect(blocked.phase, SessionPhase.retry);
      expect(blocked.owner, isNull);
      expect(store.saved, 'old');
      invalid = true;
      await gate.restore();
      expect(gate.phase, SessionPhase.login);
      expect(gate.owner, isNull);
      expect(store.saved, isNull);
    });

    test(
      'SDK login alone cannot enter the planner and a failed save fails closed',
      () async {
        await gate.restore();
        await auth.setSession('mock');
        await Future<void>.delayed(Duration.zero);
        expect(gate.phase, SessionPhase.login);
        expect(store.saved, isNull);
        store.failSave = true;
        await gate.admit();
        expect(gate.owner, isNull);
        expect(auth.currentSession, isNull);
        expect(gate.phase, SessionPhase.login);
      },
    );

    test('An unexpected owner change drops the previous session', () async {
      store.saved = 'first-token';
      await gate.restore();
      owner = 'second';
      await auth.setSession('another-token');
      await Future<void>.delayed(Duration.zero);
      expect(gate.owner, isNull);
      expect(store.saved, isNull);
    });
  });

  group('Hosted tasks with mocked HTTP', () {
    late SupabaseClient client;
    late MockClient mock;
    late HostedTasks repository;
    late List<Map<String, dynamic>> rows;
    late int inserts;
    late bool active;
    late bool loseReply;
    Completer<void>? readDelay;
    Completer<void>? readStarted;

    Future<SupabaseClient> newClient() async {
      final connection = SupabaseClient(
        hostedOrigin,
        'sb_publishable_mock',
        httpClient: HostedTransport(mock),
        authOptions: const AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.implicit,
        ),
        postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
      );
      addTearDown(connection.dispose);
      await connection.auth.setSession('mock');
      return connection;
    }

    setUp(() async {
      active = true;
      loseReply = false;
      rows = [];
      inserts = 0;
      readDelay = null;
      readStarted = null;
      mock = MockClient((request) async {
        if (request.url.path == '/auth/v1/token') {
          return _json(request, _session('first', 'mock-rotation'));
        }
        expect(request.url.path, '/rest/v1/tasks');
        if (request.method == 'GET') {
          expect(request.url.queryParameters['user_id'], 'eq.first');
          readStarted?.complete();
          await readDelay?.future;
          return _json(request, rows);
        }
        if (request.method == 'PATCH' || request.method == 'DELETE') {
          final filters = request.url.queryParameters;
          expect(filters['user_id'], 'eq.first');
          final matches = rows
              .where(
                (row) =>
                    filters['id'] == 'eq.${row['id']}' &&
                    filters['updated_at'] == 'eq.${row['updated_at']}',
              )
              .toList();
          if (matches.isEmpty) {
            return _json(request, {
              'code': 'PGRST116',
              'message': 'Version conflict',
            }, 406);
          }
          final row = matches.single;
          if (request.method == 'DELETE') {
            rows.remove(row);
          } else {
            row.addAll(jsonDecode(request.body) as Map<String, dynamic>);
            row['updated_at'] = '${row['updated_at']}-updated';
          }
          return _json(request, row);
        }
        expect(request.method, 'POST');
        inserts++;
        final payload = jsonDecode(request.body);
        final values = payload is List ? payload : [payload];
        final saved = <Map<String, dynamic>>[];
        for (final value in values) {
          expect(value['user_id'], 'first');
          final row = <String, dynamic>{
            ...value as Map<String, dynamic>,
            'id': 'row-${rows.length}',
            'updated_at': '2026-12-22T10:00:00Z',
            'created_at': '2026-12-22T10:00:00Z',
            'status': 'open',
          };
          rows.add(row);
          saved.add(row);
        }
        if (loseReply) throw http.ClientException('reply lost');
        return _json(request, payload is List ? saved : saved.single, 201);
      });
      addTearDown(mock.close);
      client = await newClient();
      repository = HostedTasks(client, 'first', () => active);
    });

    test('Another client can reload a saved draft and late reads cannot cross sessions', () async {
      const draft = TaskDraft('Library', date: '2026-12-23');
      await repository.add(draft);
      final reader = HostedTasks(await newClient(), 'first', () => true);
      expect((await reader.load()).single.day, draft.date);
      readDelay = Completer<void>();
      readStarted = Completer<void>();
      final pending = repository.load();
      await readStarted!.future;
      active = false;
      readDelay!.complete();
      await expectLater(pending, throwsStateError);
      await expectLater(repository.add(draft), throwsStateError);
      expect(inserts, 1);
    });

    test(
      'Edits, completion, Undo and delete use the displayed owner version',
      () async {
        final reader = HostedTasks(await newClient(), 'first', () => true);
        final added = await repository.add(const TaskDraft('Library'));
        final edited = await repository.edit(
          added,
          const TaskDraft('Books', date: '2026-12-29'),
        );
        await expectLater(
          reader.delete(added),
          throwsA(isA<PostgrestException>()),
        );
        final done = await repository.setDone(edited, true);
        expect((await reader.load()).single.done, isTrue);
        final undo = await TaskChange(edited, done).undo(repository);
        expect(undo.after!.done, isFalse);
        expect(undo.after!.day, '2026-12-29');
        await reader.delete(undo.after!);
        expect(await repository.load(), isEmpty);
      },
    );

    test(
      'A lost manual insert response is checked before resubmission',
      () async {
        const draft = TaskDraft('Library');
        loseReply = true;
        await expectLater(
          repository.add(draft),
          throwsA(isA<http.ClientException>()),
        );
        loseReply = false;
        await expectLater(repository.add(draft), throwsA(isA<UncertainSave>()));
        expect(inserts, 1);
        expect((await repository.load()).single.title, draft.title);
      },
    );

    test('A lost reviewed batch cannot be repeated blindly', () async {
      const drafts = [TaskDraft('Library'), TaskDraft('Groceries')];
      Future<List<PersonalTask>> save() =>
          repository.addReviewed(drafts, CaptureSource.voice);
      loseReply = true;
      await expectLater(save(), throwsA(isA<http.ClientException>()));
      loseReply = false;
      await expectLater(save(), throwsA(isA<UncertainSave>()));
      expect(inserts, 1);
      expect((await repository.load()), hasLength(2));
    });
  });
}
