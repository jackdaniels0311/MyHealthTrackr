// Plain tests (no testWidgets), so real sockets work.
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/auth_token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_client.dart';
import 'support/fake_server.dart';

Map<String, dynamic> tokens(int userId) => {
  'access_token': fakeJwt(userId: userId),
  'refresh_token': fakeJwt(userId: userId, validFor: const Duration(days: 30)),
  'token_type': 'bearer',
};

void main() {
  group('AuthSession', () {
    test('reads the user id and expiry from the token', () {
      final session = fakeSession(userId: 42);
      expect(session.userId, 42);
      expect(session.isExpired, isFalse);
      expect(session.isRefreshTokenExpired, isFalse);
      expect(session.authorizationValue, startsWith('bearer '));
    });

    test('expired and malformed tokens count as expired', () {
      final expired = AuthSession(
        accessToken: fakeJwt(userId: 1, validFor: const Duration(minutes: -1)),
        refreshToken: 'garbage',
        tokenType: 'bearer',
      );
      expect(expired.isExpired, isTrue);
      expect(expired.isRefreshTokenExpired, isTrue);
      expect(
        const AuthSession(
          accessToken: 'a.b',
          refreshToken: '',
          tokenType: 'bearer',
        ).userId,
        isNull,
      );
    });
  });

  group('AuthService over HTTP', () {
    late FakeServer server;
    late AuthService service;

    setUp(() async {
      server = await FakeServer.start();
      service = AuthService(clientFactory: server.proxyClient);
    });
    tearDown(() => server.close());

    test('login posts a form and returns the session', () async {
      server.handler = (_) => (200, tokens(3));
      final session = await service.login(
        email: 'me+test@example.com',
        password: 'p&ss word',
      );

      expect(session.userId, 3);
      final request = server.requests.single;
      expect(request.path, '/auth/login');
      expect(
        request.headers.contentType?.mimeType,
        'application/x-www-form-urlencoded',
      );
      expect(Uri.splitQueryString(request.body), {
        'username': 'me+test@example.com',
        'password': 'p&ss word',
      });
    });

    test('login shows the server reason, including rate limiting', () async {
      server.handler = (_) => (
        429,
        {'detail': 'Too many attempts. Please wait 1 minute and try again.'},
      );
      await expectLater(
        service.login(email: 'a@b.co', password: 'x'),
        throwsA(
          isA<AuthFailure>().having(
            (e) => e.message,
            'message',
            contains('Too many attempts'),
          ),
        ),
      );

      server.handler = (_) => (401, {'detail': 'Incorrect email or password'});
      await expectLater(
        service.login(email: 'a@b.co', password: 'x'),
        throwsA(
          isA<AuthFailure>().having(
            (e) => e.message,
            'message',
            'Incorrect email or password',
          ),
        ),
      );
    });

    test('refresh sends the refresh token as JSON', () async {
      server.handler = (_) => (200, tokens(3));
      await service.refresh(refreshToken: 'the-refresh-token');
      expect(server.requests.single.path, '/auth/refresh');
      expect(server.requests.single.json, {
        'refresh_token': 'the-refresh-token',
      });
    });

    test('create account posts the new user', () async {
      server.handler = (_) =>
          (201, {'id': 9, 'email': 'new@example.com', 'is_active': true});
      await service.createAccount(
        name: 'New',
        email: 'new@example.com',
        password: 'longenough',
      );
      expect(server.requests.single.path, '/users');
      expect(server.requests.single.json['email'], 'new@example.com');
    });
  });

  group('AuthController.withAuthenticatedSession', () {
    late _ScriptedAuthService authService;
    late AuthController controller;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      authService = _ScriptedAuthService();
      controller = AuthController(
        authService: authService,
        tokenStore: _MemoryTokenStore(),
      );
      await controller.login(email: 'one@example.com', password: 'pw');
    });

    test('refreshes and retries once after a 401', () async {
      var calls = 0;
      final result = await controller.withAuthenticatedSession((session) async {
        calls++;
        if (calls == 1) throw const ApiFailure('expired', statusCode: 401);
        return session.userId;
      });
      expect(result, 1);
      expect(calls, 2);
      expect(authService.refreshCalls, 1);
    });

    test('does not refresh on a 429, it passes the message on', () async {
      await expectLater(
        controller.withAuthenticatedSession<void>(
          (_) async =>
              throw const ApiFailure('Too many attempts', statusCode: 429),
        ),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 429),
        ),
      );
      expect(authService.refreshCalls, 0);
    });

    test('signs out when the refresh is refused', () async {
      authService.refreshFails = true;
      await expectLater(
        controller.withAuthenticatedSession<void>(
          (_) async => throw const ApiFailure('expired', statusCode: 401),
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(controller.status, AuthStatus.unauthenticated);
      expect(controller.session, isNull);
    });
  });
}

class _ScriptedAuthService extends AuthService {
  int refreshCalls = 0;
  bool refreshFails = false;

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async => fakeSession(userId: 1);

  @override
  Future<AuthSession> refresh({required String refreshToken}) async {
    refreshCalls++;
    if (refreshFails) throw const AuthFailure('Invalid refresh token');
    return fakeSession(userId: 1);
  }
}

class _MemoryTokenStore implements AuthTokenStore {
  final values = <String, String>{};

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
