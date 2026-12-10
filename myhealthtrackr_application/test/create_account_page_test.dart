import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/create_account_details_page.dart';
import 'package:myhealthtrackr/pages/create_account_page.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_identity_provider.dart';

void main() {
  late FakeIdentityProvider identity;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    identity = FakeIdentityProvider();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    final controller = AuthController(
      authService: const AuthService(),
      identityProvider: identity,
    );
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AuthScope(
        controller: controller,
        child: const MaterialApp(home: CreateAccountPage()),
      ),
    );
    await tester.pump();
  }

  final continueButton = find.widgetWithText(
    ElevatedButton,
    'Continue with email',
  );

  testWidgets('asks only for an email, with Google as the other option', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.widgetWithText(TextFormField, 'Enter email'), findsOneWidget);
    expect(find.text('Enter full name'), findsNothing);
    expect(find.text('Create password'), findsNothing);
    expect(continueButton, findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('an invalid email does not move on', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextFormField), 'not-an-email');
    await tester.pump();
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.byType(CreateAccountDetailsPage), findsNothing);
  });

  testWidgets('a valid email opens the name and password page', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextFormField), '  new@example.com ');
    await tester.pump();
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.byType(CreateAccountDetailsPage), findsOneWidget);
    expect(
      find.text('Creating an account for new@example.com'),
      findsOneWidget,
    );
    expect(find.text('Enter full name'), findsOneWidget);
    expect(find.text('Create password'), findsOneWidget);
    expect(find.text('Confirm password'), findsWidgets);
    expect(find.text('Continue with Google'), findsNothing);
    expect(identity.calls, isEmpty);
  });
}
