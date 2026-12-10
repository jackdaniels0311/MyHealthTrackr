import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/auth_token_store.dart';
import 'package:myhealthtrackr/services/identity_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_client.dart';
import 'support/fake_identity_provider.dart';

void main() {
  test('restoreSession reads tokens from secure storage', () async {
    SharedPreferences.setMockInitialValues({'auth.email': 'test@example.com'});
    final tokenStore = _FakeTokenStore()
      ..values['auth.access_token'] = _fakeJwt(
        subject: '42',
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      )
      ..values['auth.refresh_token'] = _fakeJwt(
        subject: '42',
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 1)),
      )
      ..values['auth.token_type'] = 'bearer';

    final controller = AuthController(
      authService: _FakeAuthService(),
      tokenStore: tokenStore,
    );

    await controller.restoreSession();

    expect(controller.status, AuthStatus.authenticated);
    expect(controller.session?.userId, 42);
    expect(controller.currentEmail, 'test@example.com');
  });

  test('restoreSession migrates legacy SharedPreferences tokens', () async {
    final accessToken = _fakeJwt(
      subject: '7',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );
    final refreshToken = _fakeJwt(
      subject: '7',
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 1)),
    );
    SharedPreferences.setMockInitialValues({
      'auth.access_token': accessToken,
      'auth.refresh_token': refreshToken,
      'auth.token_type': 'bearer',
    });
    final tokenStore = _FakeTokenStore();

    final controller = AuthController(
      authService: _FakeAuthService(),
      tokenStore: tokenStore,
    );

    await controller.restoreSession();
    final preferences = await SharedPreferences.getInstance();

    expect(controller.status, AuthStatus.authenticated);
    expect(tokenStore.values['auth.access_token'], accessToken);
    expect(tokenStore.values['auth.refresh_token'], refreshToken);
    expect(preferences.getString('auth.access_token'), isNull);
    expect(preferences.getString('auth.refresh_token'), isNull);
    expect(preferences.getString('auth.token_type'), isNull);
  });

  test('logout clears secure session tokens', () async {
    SharedPreferences.setMockInitialValues({});
    final tokenStore = _FakeTokenStore()
      ..values['auth.access_token'] = 'access'
      ..values['auth.refresh_token'] = 'refresh'
      ..values['auth.token_type'] = 'bearer';

    final controller = AuthController(
      authService: _FakeAuthService(),
      tokenStore: tokenStore,
    );

    await controller.logout();

    expect(tokenStore.values.containsKey('auth.access_token'), isFalse);
    expect(tokenStore.values.containsKey('auth.refresh_token'), isFalse);
    expect(tokenStore.values.containsKey('auth.token_type'), isFalse);
  });

  group('Firebase sign-in', () {
    late FakeIdentityProvider identity;
    late _ExchangeAuthService authService;
    late _FakeTokenStore tokenStore;
    late AuthController controller;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      identity = FakeIdentityProvider();
      authService = _ExchangeAuthService();
      tokenStore = _FakeTokenStore();
      controller = AuthController(
        authService: authService,
        tokenStore: tokenStore,
        identityProvider: identity,
      );
    });

    test('email sign-in exchanges the Firebase token for a session', () async {
      final session = await controller.login(
        email: 'one@example.com',
        password: 'password1',
      );

      expect(identity.calls, ['signIn one@example.com password1']);
      expect(authService.exchanges, [('token-for-one@example.com', null)]);
      expect(session.userId, 1);
      expect(controller.status, AuthStatus.authenticated);
      expect(controller.currentEmail, 'one@example.com');
      expect(tokenStore.values['auth.access_token'], session.accessToken);
    });

    test('create account sends the name with the token', () async {
      await controller.createAccount(
        name: 'Jack',
        email: 'new@example.com',
        password: 'password1',
      );
      expect(identity.calls.first, 'create Jack new@example.com password1');
      expect(authService.exchanges, [('token-for-new@example.com', 'Jack')]);
      expect(controller.lastSignInName, 'Jack');
    });

    test('Google sign-in uses the Google name and email', () async {
      final session = await controller.signInWithGoogle();
      expect(session, isNotNull);
      expect(authService.exchanges, [('google-token', 'Google User')]);
      expect(controller.currentEmail, 'g@example.com');
    });

    test('cancelling Google sign-in changes nothing', () async {
      identity.googleIdentity = null;
      expect(await controller.signInWithGoogle(), isNull);
      expect(authService.exchanges, isEmpty);
      expect(controller.status, isNot(AuthStatus.authenticated));
    });

    test('Firebase errors are passed on without calling the API', () async {
      identity.failure = const AuthFailure('Incorrect email or password.');
      await expectLater(
        controller.login(email: 'one@example.com', password: 'nope'),
        throwsA(isA<AuthFailure>()),
      );
      expect(authService.exchanges, isEmpty);
    });

    test(
      'an older account with an unverified email gets a link sent',
      () async {
        identity.emailVerified = false;
        authService.failure = const AuthFailure(
          'An account with this email already exists. '
          'Verify your email address to link it.',
          statusCode: 409,
        );
        await expectLater(
          controller.login(email: 'old@example.com', password: 'password1'),
          throwsA(
            isA<AuthFailure>().having(
              (e) => e.message,
              'message',
              allOf(contains('verification link'), contains('old@example.com')),
            ),
          ),
        );
        expect(identity.calls, containsAllInOrder(['verify', 'signOut']));
        expect(controller.status, isNot(AuthStatus.authenticated));
      },
    );

    test('an API refusal signs out of Firebase too', () async {
      authService.failure = const AuthFailure('Inactive user', statusCode: 403);
      await expectLater(
        controller.login(email: 'one@example.com', password: 'password1'),
        throwsA(
          isA<AuthFailure>().having(
            (e) => e.message,
            'message',
            'Inactive user',
          ),
        ),
      );
      expect(identity.calls.last, 'signOut');
      expect(identity.calls, isNot(contains('verify')));
    });

    test('password reset goes to Firebase with the trimmed email', () async {
      await controller.sendPasswordReset('  one@example.com ');
      expect(identity.calls, ['reset one@example.com']);
    });

    test('logout signs out of Firebase', () async {
      await controller.login(email: 'one@example.com', password: 'password1');
      await controller.logout();
      expect(identity.calls.last, 'signOut');
      expect(controller.status, AuthStatus.unauthenticated);
    });
  });

  test('Firebase error codes become readable messages', () {
    expect(
      authFailureForFirebaseCode('invalid-credential').message,
      'Incorrect email or password.',
    );
    expect(
      authFailureForFirebaseCode('email-already-in-use').message,
      contains('Sign in instead'),
    );
    expect(
      authFailureForFirebaseCode('network-request-failed').isNetworkError,
      isTrue,
    );
    expect(authFailureForFirebaseCode('mystery').message, contains('mystery'));
  });
}

class _ExchangeAuthService extends AuthService {
  final exchanges = <(String, String?)>[];
  AuthFailure? failure;

  @override
  Future<AuthSession> exchangeFirebaseToken({
    required String idToken,
    String? name,
  }) async {
    exchanges.add((idToken, name));
    final error = failure;
    if (error != null) throw error;
    return fakeSession(userId: 1);
  }
}

class _FakeTokenStore implements AuthTokenStore {
  final values = <String, String>{};

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

class _FakeAuthService extends AuthService {}

String _fakeJwt({required String subject, required DateTime expiresAt}) {
  String encodeJson(Map<String, Object> value) {
    return base64Url
        .encode(utf8.encode(jsonEncode(value)))
        .replaceAll(RegExp(r'=+$'), '');
  }

  final header = encodeJson({'alg': 'HS256', 'typ': 'JWT'});
  final payload = encodeJson({
    'sub': subject,
    'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
    'token_type': 'access',
  });
  return '$header.$payload.signature';
}
