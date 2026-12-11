import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/account_created_page.dart';
import 'package:myhealthtrackr/pages/create_account_page.dart';
import 'package:myhealthtrackr/pages/goals_setup_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/onboarding_finish_page.dart';
import 'package:myhealthtrackr/pages/sign_in_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'health_sync_test.dart' show FakeHealthStore;
import 'reminders_test.dart' show FakeScheduler;
import 'support/fake_api_client.dart';
import 'support/fake_identity_provider.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Map<String, WidgetBuilder> routes = const {},
  }) async {
    final controller = _SignedInController(
      authService: const AuthService(),
      identityProvider: FakeIdentityProvider(),
    );
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AuthScope(
        controller: controller,
        child: MaterialApp(
          home: home,
          routes: {
            HomePage.routeName: (_) => const Scaffold(body: Text('Home')),
            ...routes,
          },
        ),
      ),
    );
    await tester.pump();
  }

  group('Start page', () {
    testWidgets('introduces the app and leads to sign-up or sign-in', (
      tester,
    ) async {
      await pump(
        tester,
        const StartPage(),
        routes: {
          CreateAccountPage.routeName: (_) =>
              const Scaffold(body: Text('Create account route')),
          SignInPage.routeName: (_) =>
              const Scaffold(body: Text('Sign in route')),
        },
      );

      expect(find.text('Log food in seconds'), findsOneWidget);
      expect(find.text('I already have an account'), findsOneWidget);

      // Moves on to the next slide by itself.
      await tester.pump(StartPage.slideInterval);
      await tester.pumpAndSettle();
      expect(find.text('Goals that keep up with you'), findsOneWidget);

      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(find.text('Create account route'), findsOneWidget);
    });
  });

  group('Profile setup', () {
    testWidgets('asks one thing at a time and saves the answers', (
      tester,
    ) async {
      final api = FakeApiClient({
        'GET /users/me': {
          'id': 1,
          'email': 'sam@example.com',
          'is_active': true,
          'name': 'Sam Taylor',
        },
        'GET /users/profile': {'date_of_birth': '1990-05-01'},
        'PUT /users/me': (RecordedRequest r) => {
          'id': 1,
          'email': 'sam@example.com',
          'is_active': true,
          ...?r.body,
        },
        'PUT /users/profile': (RecordedRequest r) => {
          'profile_id': 1,
          ...?r.body,
        },
      });
      await pump(
        tester,
        AccountCreatedPage(
          email: 'sam@example.com',
          name: 'Sam Taylor',
          profileService: ProfileService(apiClient: api),
        ),
      );
      await tester.pumpAndSettle();

      Finder button(String label) => find.widgetWithText(ElevatedButton, label);
      bool enabled(String label) =>
          tester.widget<ElevatedButton>(button(label)).onPressed != null;
      Future<void> next([String label = 'Continue']) async {
        await tester.tap(button(label));
        await tester.pumpAndSettle();
      }

      expect(find.text('Welcome! What should we call you?'), findsOneWidget);
      expect(find.text('Signed in as sam@example.com'), findsOneWidget);
      await next();

      // The saved date of birth is kept; gender is still needed.
      expect(find.text('1 May 1990'), findsOneWidget);
      expect(enabled('Continue'), isFalse);
      await tester.tap(find.text('Male'));
      await tester.pump();
      await next();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '300');
      await tester.enterText(fields.at(1), '82');
      await tester.pump();
      expect(find.text('50 to 272'), findsOneWidget);
      expect(enabled('Continue'), isFalse);
      await tester.enterText(fields.at(0), '180');
      await tester.pump();
      await next();

      await tester.tap(find.text('Active'));
      await tester.pump();
      await next();

      expect(find.text('Any food needs?'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      await tester.tap(find.text('Dairy'));
      await tester.tap(find.text('Vegan'));
      await tester.enterText(find.byType(TextField).first, 'Sesame');
      await tester.pump();
      await next('Save profile');

      final saved = api.requestsTo('PUT /users/profile').single.body!;
      expect(saved['gender'], 'Male');
      expect(saved['height_cm'], 180);
      expect(saved['weight_kg'], 82);
      expect(saved['activity_level'], 'Active');
      expect(saved['allergies'], 'Dairy, Sesame');
      expect(saved['dietary_preferences'], 'Vegan');

      // Straight on to the goal, which starts from the weight just entered.
      expect(find.text("What's your goal?"), findsOneWidget);
    });
  });

  group('Goal setup during onboarding', () {
    Future<void> enterWeights(
      WidgetTester tester,
      String now,
      String target,
    ) async {
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), now);
      if (target.isNotEmpty) await tester.enterText(fields.at(1), target);
      await tester.pump();
    }

    Finder continueButton() => find.widgetWithText(ElevatedButton, 'Continue');

    bool enabled(WidgetTester tester, Finder button) =>
        tester.widget<ElevatedButton>(button).onPressed != null;

    testWidgets('works out the date from the pace and checks the direction', (
      tester,
    ) async {
      await pump(
        tester,
        const GoalsSetupPage(isOnboarding: true, initialStartingWeightKg: 80),
      );

      expect(enabled(tester, continueButton()), isFalse);
      await tester.tap(find.text('Lose Weight'));
      await tester.pump();
      await tester.tap(continueButton());
      await tester.pumpAndSettle();

      // Current weight comes from the profile.
      expect(find.widgetWithText(TextField, '80'), findsOneWidget);
      await enterWeights(tester, '80', '85');
      expect(
        find.text('Your target should be below your current weight.'),
        findsOneWidget,
      );
      expect(enabled(tester, continueButton()), isFalse);

      await enterWeights(tester, '80', '73');
      expect(enabled(tester, continueButton()), isTrue);
      await tester.tap(continueButton());
      await tester.pumpAndSettle();

      // Only losing paces are offered.
      expect(find.text('Gain 0.5 kg'), findsNothing);
      await tester.tap(find.text('Lose 0.5 kg'));
      await tester.pump();

      final now = DateTime.now();
      final expected = DateTime(now.year, now.month, now.day + 98);
      expect(find.text(UserGoal.formatDate(expected)), findsOneWidget);
      expect(
        find.text('Worked out from your pace. Tap to change it.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Save goal'),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('maintaining needs only the current weight', (tester) async {
      await pump(
        tester,
        const GoalsSetupPage(isOnboarding: true, initialStartingWeightKg: 70),
      );
      await tester.tap(find.text('Maintain Weight'));
      await tester.pump();
      await tester.tap(continueButton());
      await tester.pumpAndSettle();

      expect(find.text('Target weight'), findsNothing);
      await tester.tap(continueButton());
      await tester.pumpAndSettle();
      expect(find.text('Check-in date'), findsOneWidget);
      expect(find.text('Lose 0.5 kg'), findsNothing);
    });

    testWidgets('can be left for later', (tester) async {
      await pump(tester, const GoalsSetupPage(isOnboarding: true));
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingFinishPage), findsOneWidget);
    });
  });

  group('Finishing setup', () {
    late FakeScheduler scheduler;
    late ReminderService reminders;
    late FakeHealthStore store;
    late HealthSyncService health;
    late ThemeController theme;

    setUp(() {
      scheduler = FakeScheduler()..granted = false;
      store = FakeHealthStore();
    });

    tearDown(() {
      AppColours.palette = AppPalette.of(
        AppThemeMode.dark,
        AccentColour.orange,
      );
    });

    // Created inside the test so their futures run on the test's fake
    // clock.
    Future<void> pumpFinish(WidgetTester tester) {
      reminders = ReminderService(scheduler: scheduler);
      health = HealthSyncService(store: store);
      theme = ThemeController();
      return pump(
        tester,
        OnboardingFinishPage(
          reminders: reminders,
          health: health,
          theme: theme,
        ),
      );
    }

    Future<void> tapButton(WidgetTester tester, String label) async {
      await tester.tap(find.widgetWithText(ElevatedButton, label));
      await tester.pumpAndSettle();
    }

    testWidgets('sets the look, reminders and health sync, then goes home', (
      tester,
    ) async {
      await pumpFinish(tester);
      await tester.pumpAndSettle();

      expect(find.text('Make it yours'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('appearance-mode-light')));
      await tester.tap(find.byKey(const ValueKey('appearance-accent-teal')));
      await tester.pumpAndSettle();
      expect(theme.mode, AppThemeMode.light);
      expect(theme.accent.id, 'teal');
      await tapButton(tester, 'Continue');

      // Meals and the weekly summary are picked to start with; add water.
      expect(find.text('Stay on track'), findsOneWidget);
      expect(scheduler.permissionRequests, 0);
      await tester.tap(find.text('Water'));
      await tester.pump();
      await tapButton(tester, 'Turn on reminders');

      expect(scheduler.permissionRequests, 1);
      for (final kind in [
        ReminderKind.breakfast,
        ReminderKind.lunch,
        ReminderKind.dinner,
        ReminderKind.water,
        ReminderKind.weeklySummary,
      ]) {
        expect(reminders.settingFor(kind).enabled, isTrue, reason: '$kind');
      }
      expect(reminders.settingFor(ReminderKind.weighIn).enabled, isFalse);

      expect(find.text('Connect Apple Health'), findsWidgets);
      expect(store.accessRequests, 0);
      await tapButton(tester, 'Connect Apple Health');
      expect(store.accessRequests, 1);
      expect(health.enabled, isTrue);

      expect(find.text("You're all set"), findsOneWidget);
      await tapButton(tester, 'Start tracking');
      expect(find.text('Home'), findsOneWidget);
      // Lets the snack bar from connecting run out.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('asks for nothing when each step is skipped', (tester) async {
      store.available = HealthAvailability.unsupported;
      await pumpFinish(tester);
      await tester.pumpAndSettle();

      await tapButton(tester, 'Continue');
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      // No health app on this device, so that step is left out.
      expect(find.text("You're all set"), findsOneWidget);
      expect(scheduler.permissionRequests, 0);
      expect(reminders.anyEnabled, isFalse);
      expect(store.accessRequests, 0);
    });
  });
}

/// Signed in as user 1 without going through sign-in.
class _SignedInController extends AuthController {
  _SignedInController({super.authService, super.identityProvider});

  @override
  Future<T> withAuthenticatedSession<T>(
    Future<T> Function(AuthSession session) action,
  ) => action(fakeSession());
}
