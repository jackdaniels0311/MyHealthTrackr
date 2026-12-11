import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/account_created_page.dart';
import 'package:myhealthtrackr/pages/goals_setup_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/onboarding_finish_page.dart';
import 'package:myhealthtrackr/pages/setup_gate.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/onboarding_progress.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'health_sync_test.dart' show FakeHealthStore;
import 'reminders_test.dart' show FakeScheduler;
import 'support/fake_api_client.dart';
import 'support/fake_identity_provider.dart';

/// Closing the app part way through first-run setup and opening it again
/// goes back to the same step, with the answers given so far.
void main() {
  final store = OnboardingProgressStore();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<OnboardingProgress?> saved() => store.load(1);

  Future<void> seed(OnboardingProgress progress) async {
    SharedPreferences.setMockInitialValues({
      OnboardingProgressStore.key(1): jsonEncode(progress.toJson()),
    });
  }

  /// Stands in for opening the app: a fresh widget tree.
  Future<void> open(WidgetTester tester, Widget home) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AuthScope(
        controller: _SignedInController(
          authService: const AuthService(),
          identityProvider: FakeIdentityProvider(),
        ),
        child: MaterialApp(
          key: UniqueKey(),
          home: home,
          routes: {
            HomePage.routeName: (_) => const Scaffold(body: Text('Home')),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(ElevatedButton, label));
    await tester.pumpAndSettle();
  }

  FakeApiClient profileApi() => FakeApiClient({
    'GET /users/me': {
      'id': 1,
      'email': 'sam@example.com',
      'is_active': true,
      'name': 'Sam Taylor',
    },
    'GET /users/profile': <String, Object?>{},
    'PUT /users/me': (RecordedRequest r) => {
      'id': 1,
      'email': 'sam@example.com',
      'is_active': true,
      ...?r.body,
    },
    'PUT /users/profile': (RecordedRequest r) => {'profile_id': 1, ...?r.body},
  });

  testWidgets('profile answers are kept and setup reopens at the same step', (
    tester,
  ) async {
    final api = profileApi();
    await open(
      tester,
      AccountCreatedPage(
        email: 'sam@example.com',
        name: 'Sam Taylor',
        profileService: ProfileService(apiClient: api),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Sam T');
    await tapButton(tester, 'Continue');
    await tester.tap(find.text('Male'));
    await tester.pump();

    var progress = await saved();
    expect(progress?.stage, OnboardingStage.profile);
    expect(progress?.step, 'about');
    expect(progress?.answers['name'], 'Sam T');
    expect(progress?.answers['gender'], 'Male');

    // Closed with no date of birth yet, so it reopens on that step.
    await open(
      tester,
      AccountCreatedPage(
        email: 'sam@example.com',
        name: '',
        profileService: ProfileService(apiClient: api),
        resume: progress,
      ),
    );
    expect(find.text('About you'), findsOneWidget);
    expect(find.text('Choose your date of birth'), findsOneWidget);

    // With every answer given up to the food step, it reopens there.
    await seed(
      OnboardingProgress(
        stage: OnboardingStage.profile,
        step: 'food',
        answers: {
          'name': 'Sam T',
          'dateOfBirth': DateTime(1990, 5, 1).toIso8601String(),
          'gender': 'Male',
          'height': '180',
          'weight': '82',
          'activity': 'Active',
          'allergies': ['Dairy'],
          'diets': <String>[],
          'otherAllergies': 'Sesame',
        },
      ),
    );
    progress = await saved();
    await open(
      tester,
      AccountCreatedPage(
        email: 'sam@example.com',
        name: '',
        profileService: ProfileService(apiClient: api),
        resume: progress,
      ),
    );
    expect(find.text('Any food needs?'), findsOneWidget);
    await tapButton(tester, 'Save profile');

    final body = api.requestsTo('PUT /users/profile').single.body!;
    expect(body['gender'], 'Male');
    expect(body['height_cm'], 180);
    expect(body['weight_kg'], 82);
    expect(body['activity_level'], 'Active');
    expect(body['allergies'], 'Dairy, Sesame');
    expect(api.requestsTo('PUT /users/me').single.body!['name'], 'Sam T');

    // On to the goal, and that's where the app now reopens.
    expect(find.text("What's your goal?"), findsOneWidget);
    progress = await saved();
    expect(progress?.stage, OnboardingStage.goal);
    expect(progress?.answers['profileWeightKg'], 82);
  });

  testWidgets('the goal reopens at the same step with its answers', (
    tester,
  ) async {
    await open(
      tester,
      const GoalsSetupPage(isOnboarding: true, initialStartingWeightKg: 82),
    );
    await tester.tap(find.text('Lose Weight'));
    await tester.pump();
    await tapButton(tester, 'Continue');
    await tester.enterText(find.byType(TextField).at(1), '75');
    await tester.pump();

    final progress = await saved();
    expect(progress?.stage, OnboardingStage.goal);
    expect(progress?.step, 'weights');
    expect(progress?.answers['target'], '75');

    // Reopening goes through the gate, as the app does.
    await open(tester, const SetupGate());
    expect(find.byType(GoalsSetupPage), findsOneWidget);
    expect(find.text('82'), findsOneWidget);
    expect(find.text('75'), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Continue'),
          )
          .onPressed,
      isNotNull,
    );

    // Leaving the goal for later moves setup on to the last part.
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect((await saved())?.stage, OnboardingStage.finish);
  });

  testWidgets('the last part reopens at the same step, then finishing ends '
      'setup for good', (tester) async {
    await seed(
      const OnboardingProgress(
        stage: OnboardingStage.finish,
        step: 'reminders',
        answers: {
          'reminders': [1],
        },
      ),
    );
    final progress = await saved();
    await open(
      tester,
      OnboardingFinishPage(
        resume: progress,
        reminders: ReminderService(scheduler: FakeScheduler()),
        health: HealthSyncService(
          store: FakeHealthStore()..available = HealthAvailability.unsupported,
        ),
        theme: ThemeController(),
      ),
    );
    expect(find.text('Stay on track'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await tapButton(tester, 'Start tracking');
    expect(find.text('Home'), findsOneWidget);
    expect(await saved(), isNull);
  });

  testWidgets('people who finished setup go straight home', (tester) async {
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => openHomeOrSetup(context),
          child: const Text('Signed in'),
        ),
      ),
    );
    await tester.tap(find.text('Signed in'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('signing in with setup unfinished goes back into it', (
    tester,
  ) async {
    await seed(
      const OnboardingProgress(
        stage: OnboardingStage.goal,
        answers: {'profileWeightKg': 70},
      ),
    );
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => openHomeOrSetup(context),
          child: const Text('Signed in'),
        ),
      ),
    );
    await tester.tap(find.text('Signed in'));
    await tester.pumpAndSettle();
    expect(find.text("What's your goal?"), findsOneWidget);
  });
}

/// Signed in as user 1 without going through sign-in.
class _SignedInController extends AuthController {
  _SignedInController({super.authService, super.identityProvider});

  @override
  AuthSession? get session => fakeSession();

  @override
  Future<T> withAuthenticatedSession<T>(
    Future<T> Function(AuthSession session) action,
  ) => action(fakeSession());
}
