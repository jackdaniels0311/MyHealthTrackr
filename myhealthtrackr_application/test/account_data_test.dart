import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/delete_account_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/account_data_service.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/auth_token_store.dart';
import 'package:myhealthtrackr/services/identity_provider.dart';
import 'package:myhealthtrackr/services/offline/offline_cache.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_client.dart';
import 'support/fake_identity_provider.dart';

void main() {
  group('AccountDataService', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('export-test');
    });
    tearDown(() => directory.delete(recursive: true));

    test('saves the export as a dated JSON file and counts records', () async {
      final api = FakeApiClient({
        'GET /users/me/export': {
          'format': 'myhealthtrackr-export',
          'account': {'id': 1},
          'data': {
            'food_logs': [
              {'food_log_id': 1},
              {'food_log_id': 2},
            ],
            'weight_entries': [
              {'weight_entry_id': 3},
            ],
            'water_entries': [],
          },
        },
      });
      final service = AccountDataService(
        apiClient: api,
        directory: () async => directory,
      );

      final export = await service.exportToFile(
        session: fakeSession(),
        now: DateTime(2026, 12, 1),
      );

      expect(export.file.path, endsWith('myhealthtrackr-data-2026-12-01.json'));
      expect(export.recordCount, 3);
      final saved = jsonDecode(await export.file.readAsString());
      expect(saved['format'], 'myhealthtrackr-export');
      expect(saved['data']['food_logs'], hasLength(2));
    });

    test('the export is never kept in the offline cache', () {
      expect(
        OfflineCache.isCacheable(Uri.parse('https://x/users/me/export')),
        isFalse,
      );
      expect(
        OfflineCache.isCacheable(Uri.parse('https://x/users/me/avatar')),
        isTrue,
      );
    });
  });

  group('AuthController.deleteAccount', () {
    late FakeIdentityProvider identity;
    late FakeApiClient api;
    late AuthController controller;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      identity = FakeIdentityProvider();
      api = FakeApiClient({'DELETE /users/me': null});
      controller = AuthController(
        authService: _ExchangeAuthService(),
        tokenStore: _MemoryTokenStore(),
        identityProvider: identity,
        apiClient: api,
      );
      await controller.login(email: 'one@example.com', password: 'pw123456');
      identity.calls.clear();
    });

    tearDown(() => PendingSyncQueue.shared = null);

    test('deletes the data, then the sign-in, then signs out', () async {
      await controller.deleteAccount();

      expect(api.requests.map((r) => r.route), ['DELETE /users/me']);
      expect(identity.calls, ['deleteSignIn', 'signOut']);
      expect(controller.status, AuthStatus.unauthenticated);
      expect(controller.session, isNull);
    });

    test('drops offline logs that were waiting for this user', () async {
      final queue = PendingSyncQueue();
      PendingSyncQueue.shared = queue;
      await queue.add(
        userId: 1,
        kind: PendingLogKind.values.first,
        payload: {},
      );
      await queue.add(
        userId: 2,
        kind: PendingLogKind.values.first,
        payload: {},
      );

      await controller.deleteAccount();

      expect(queue.forUser(1), isEmpty);
      expect(queue.forUser(2), hasLength(1));
    });

    test('keeps the account when the server refuses', () async {
      api.on('DELETE /users/me', const ApiFailure('Nope', statusCode: 500));

      await expectLater(controller.deleteAccount(), throwsA(isA<ApiFailure>()));

      expect(identity.calls, isEmpty);
      expect(controller.status, AuthStatus.authenticated);
    });

    test('still signs out if Firebase will not delete the sign-in', () async {
      identity.deleteFailure = const AuthFailure('requires-recent-login');

      await controller.deleteAccount();

      expect(controller.status, AuthStatus.unauthenticated);
    });

    test('confirms the password for the signed-in email', () async {
      await controller.reauthenticateWithPassword('secret');
      expect(identity.calls, ['reauth one@example.com secret']);
    });

    test('confirms Google against the signed-in email', () async {
      expect(await controller.reauthenticateWithGoogle(), isTrue);
      expect(identity.calls, ['reauthGoogle one@example.com']);
    });
  });

  group('DeleteAccountPage', () {
    late FakeIdentityProvider identity;
    late FakeApiClient api;
    late AuthController controller;

    Future<void> pumpPage(WidgetTester tester) async {
      await tester.pumpWidget(
        AuthScope(
          controller: controller,
          child: MaterialApp(
            home: const DeleteAccountPage(),
            routes: {
              StartPage.routeName: (_) => const Scaffold(body: Text('Start')),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    FilledButton deleteButton(WidgetTester tester) =>
        tester.widget(find.byKey(const ValueKey('delete-account-button')));

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      identity = FakeIdentityProvider();
      api = FakeApiClient({'DELETE /users/me': null});
      controller = AuthController(
        authService: _ExchangeAuthService(),
        tokenStore: _MemoryTokenStore(),
        identityProvider: identity,
        apiClient: api,
      );
      await controller.login(email: 'one@example.com', password: 'pw123456');
      identity.calls.clear();
    });

    testWidgets('needs DELETE typed and the password before it deletes', (
      tester,
    ) async {
      await pumpPage(tester);
      expect(deleteButton(tester).onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('delete-confirm-field')),
        'delete',
      );
      await tester.pump();
      expect(deleteButton(tester).onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('delete-password-field')),
        'secret',
      );
      await tester.pump();
      expect(deleteButton(tester).onPressed, isNotNull);

      await tester.ensureVisible(
        find.byKey(const ValueKey('delete-account-button')),
      );
      await tester.tap(find.byKey(const ValueKey('delete-account-button')));
      // Signing out awaits storage set up outside the test's fake clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(identity.calls, [
        'reauth one@example.com secret',
        'deleteSignIn',
        'signOut',
      ]);
      expect(api.requestsTo('DELETE /users/me'), hasLength(1));
      expect(find.text('Start'), findsOneWidget);
    });

    testWidgets('a wrong password deletes nothing and says why', (
      tester,
    ) async {
      await pumpPage(tester);
      identity.failure = const AuthFailure('Incorrect email or password.');

      await tester.enterText(
        find.byKey(const ValueKey('delete-confirm-field')),
        'DELETE',
      );
      await tester.enterText(
        find.byKey(const ValueKey('delete-password-field')),
        'wrong',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('delete-account-button')),
      );
      await tester.tap(find.byKey(const ValueKey('delete-account-button')));
      await tester.pumpAndSettle();

      expect(api.requests, isEmpty);
      expect(find.text('Incorrect email or password.'), findsOneWidget);
      expect(controller.status, AuthStatus.authenticated);
    });

    testWidgets('Google users confirm with Google, and can cancel', (
      tester,
    ) async {
      identity.method = ReauthMethod.google;
      identity.googleReauthResult = false;
      await pumpPage(tester);
      expect(find.byKey(const ValueKey('delete-password-field')), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('delete-confirm-field')),
        'DELETE',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('delete-account-button')),
      );
      await tester.tap(find.byKey(const ValueKey('delete-account-button')));
      await tester.pumpAndSettle();

      expect(identity.calls, ['reauthGoogle one@example.com']);
      expect(api.requests, isEmpty);
      expect(controller.status, AuthStatus.authenticated);
    });
  });
}

class _ExchangeAuthService extends AuthService {
  @override
  Future<AuthSession> exchangeFirebaseToken({
    required String idToken,
    String? name,
  }) async => fakeSession(userId: 1);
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
