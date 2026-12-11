import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/sign_in_page.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/auth_token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_client.dart';
import 'support/fake_identity_provider.dart';

void main() {
  late _FakeAuthService authService;
  late FakeIdentityProvider identity;
  late AuthController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = _FakeAuthService();
    identity = FakeIdentityProvider();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    // Created inside the test so its futures run on the test's fake clock.
    controller = AuthController(
      authService: authService,
      tokenStore: _MemoryTokenStore(),
      identityProvider: identity,
    );
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AuthScope(
        controller: controller,
        child: MaterialApp(
          home: const SignInPage(),
          routes: {
            HomePage.routeName: (_) =>
                const Scaffold(body: Text('Home screen')),
          },
        ),
      ),
    );
    await tester.pump();
  }

  Finder field(String hint) => find.widgetWithText(TextFormField, hint);
  final logIn = find.widgetWithText(ElevatedButton, 'Log In');

  Future<void> tapLogIn(WidgetTester tester) async {
    await tester.ensureVisible(logIn);
    await tester.tap(logIn);
    await tester.pump();
  }

  testWidgets('does nothing until the email and password are filled in', (
    tester,
  ) async {
    await pumpPage(tester);
    await tapLogIn(tester);
    expect(identity.calls, isEmpty);

    await tester.enterText(field('Enter email'), 'not-an-email');
    await tester.enterText(field('Enter password'), 'password1');
    await tester.pump();
    expect(find.text('Enter a valid email'), findsOneWidget);
    await tapLogIn(tester);
    expect(identity.calls, isEmpty);
  });

  testWidgets('signs in with the trimmed email and goes home', (tester) async {
    await pumpPage(tester);
    await tester.enterText(field('Enter email'), '  one@example.com ');
    await tester.enterText(field('Enter password'), 'password1');
    await tester.pump();
    await tapLogIn(tester);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(identity.calls, ['signIn one@example.com password1']);
    expect(authService.exchanges, ['token-for-one@example.com']);
    expect(controller.status, AuthStatus.authenticated);
    expect(find.text('Home screen'), findsOneWidget);
  });

  testWidgets('shows the server message when sign-in is refused', (
    tester,
  ) async {
    authService.failure = const AuthFailure(
      'Too many attempts. Please wait 1 minute and try again.',
    );
    await pumpPage(tester);
    await tester.enterText(field('Enter email'), 'one@example.com');
    await tester.enterText(field('Enter password'), 'password1');
    await tester.pump();
    await tapLogIn(tester);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('Too many attempts'), findsOneWidget);
    expect(controller.status, isNot(AuthStatus.authenticated));
    expect(find.text('Home screen'), findsNothing);
    // The button is usable again.
    expect(tester.widget<ElevatedButton>(logIn).onPressed, isNotNull);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('Continue with Google signs in and goes home', (tester) async {
    await pumpPage(tester);
    final google = find.text('Continue with Google');
    await tester.ensureVisible(google);
    await tester.tap(google);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(identity.calls, ['google']);
    expect(authService.exchanges, ['google-token']);
    expect(find.text('Home screen'), findsOneWidget);
  });

  testWidgets('Forgot Password sends a reset link for the typed email', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.enterText(field('Enter email'), 'one@example.com');
    final forgot = find.text('Forgot password?');
    await tester.ensureVisible(forgot);
    await tester.tap(forgot);
    await tester.pumpAndSettle();

    expect(find.text('Reset password'), findsOneWidget);
    await tester.tap(find.text('Send link'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(identity.calls, ['reset one@example.com']);
    expect(find.textContaining('reset link is on its way'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });
}

class _FakeAuthService extends AuthService {
  final exchanges = <String>[];
  AuthFailure? failure;

  @override
  Future<AuthSession> exchangeFirebaseToken({
    required String idToken,
    String? name,
  }) async {
    exchanges.add(idToken);
    final error = failure;
    if (error != null) throw error;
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
