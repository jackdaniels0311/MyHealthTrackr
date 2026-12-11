import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/nutrition_targets_service.dart';
import 'package:myhealthtrackr/services/smart_goals_service.dart';
import 'package:myhealthtrackr/widgets/smart_goals_card.dart';

import 'support/fake_api_client.dart';

Map<String, dynamic> adjustmentJson({
  int id = 1,
  String outcome = 'adjusted',
  double previous = 2759,
  double next = 2609,
  double weekly = 0.04,
  double planned = 0,
}) => {
  'goal_adjustment_id': id,
  'created_at': '2026-12-04T09:00:00Z',
  'outcome': outcome,
  'window_start': '2026-11-06',
  'window_end': '2026-12-03',
  'logged_days': 21,
  'weigh_in_days': 4,
  'average_intake_kcal': 2500.4,
  'weekly_weight_change_kg': weekly,
  'planned_weekly_change_kg': planned,
  'measured_tdee_kcal': 2500,
  'formula_tdee_kcal': 2759,
  'previous_correction_kcal': 0,
  'correction_kcal': -150,
  'previous_calories_kcal': previous,
  'new_calories_kcal': next,
};

Map<String, dynamic> smartGoalsJson({
  bool enabled = true,
  String state = 'active',
  double correction = -150,
  List<Map<String, dynamic>>? history,
  int weighInsNeeded = 0,
  int trackingNeeded = 0,
  int loggedNeeded = 0,
}) => {
  'enabled': enabled,
  'state': state,
  'correction_kcal': correction,
  'last_checked_at': '2026-12-04T09:00:00Z',
  'next_check_at': '2026-12-11T09:00:00Z',
  'weigh_in_days_needed': weighInsNeeded,
  'tracking_days_needed': trackingNeeded,
  'logged_days_needed': loggedNeeded,
  'history': history ?? [adjustmentJson()],
};

void main() {
  group('SmartGoals', () {
    test('parses the API reply', () {
      final smart = SmartGoals.fromApi(smartGoalsJson());
      expect(smart.enabled, isTrue);
      expect(smart.state, SmartGoalsState.active);
      expect(smart.correctionKcal, -150);
      expect(smart.hasCorrection, isTrue);
      expect(smart.history.single.changeKcal, -150);
      expect(smart.history.single.loggedDays, 21);
    });

    test('explains each state', () {
      expect(
        SmartGoals.fromApi(smartGoalsJson()).statusText,
        'Your target is 150 kcal lower than the standard formula, based on '
        'how your weight has really changed. It\'s checked once a week.',
      );
      expect(
        SmartGoals.fromApi(smartGoalsJson(correction: 0)).statusText,
        'Your target matches the standard formula. It\'s checked once a week.',
      );
      expect(
        SmartGoals.fromApi(
          smartGoalsJson(enabled: false, state: 'off'),
        ).statusText,
        startsWith('Off.'),
      );
      expect(
        SmartGoals.fromApi(
          smartGoalsJson(
            state: 'collecting',
            weighInsNeeded: 1,
            trackingNeeded: 5,
            loggedNeeded: 7,
          ),
        ).statusText,
        'Getting to know you. To check your target, weigh in on 1 more day, '
        'keep weighing in for 5 more days and log your food on 7 more days.',
      );
      expect(
        SmartGoals.fromApi(smartGoalsJson(state: 'needs_profile')).statusText,
        'Complete your health profile to use smart adjustments.',
      );
    });

    test('describes each check', () {
      final lowered = GoalAdjustmentRecord.fromApi(adjustmentJson());
      expect(lowered.title, 'Lowered by 150 kcal');
      expect(
        lowered.detail,
        'You averaged 2,500 kcal a day and your weight changed 0 kg a week '
        '(plan: 0 kg). New target 2,609 kcal.',
      );
      expect(
        GoalAdjustmentRecord.fromApi(
          adjustmentJson(previous: 2209, next: 2359, weekly: -1, planned: -0.5),
        ).title,
        'Raised by 150 kcal',
      );
      expect(
        GoalAdjustmentRecord.fromApi(
          adjustmentJson(outcome: 'on_track', next: 2759),
        ).title,
        'No change needed',
      );
      expect(
        GoalAdjustmentRecord.fromApi(
          adjustmentJson(outcome: 'reset', previous: 2609, next: 2759),
        ).title,
        'Reset to the standard target',
      );
      expect(formatWeeklyChange(-0.44), '-0.4 kg');
      expect(formatWeeklyChange(0.25), '+0.3 kg');
      expect(formatKcal(12345.6), '12,346');
    });

    test('nutrition targets carry the correction', () {
      final targets = NutritionTargets.fromApi({
        'nutrition_target_id': 1,
        'user_id': 1,
        'profile_id': 1,
        'tdee_kcal': 2759,
        'tdee_correction_kcal': -150,
        'recommended_calories_kcal': 2609,
      });
      expect(targets.tdeeCorrectionKcal, -150);
      expect(
        NutritionTargets.fromApi({
          'nutrition_target_id': 1,
          'user_id': 1,
          'profile_id': 1,
        }).tdeeCorrectionKcal,
        0,
      );
    });
  });

  group('SmartGoalsService', () {
    final session = fakeSession();

    test('fetches, switches and resets', () async {
      final api = FakeApiClient({
        'GET /users/1/smart-goals': smartGoalsJson(),
        'PUT /users/1/smart-goals': smartGoalsJson(
          enabled: false,
          state: 'off',
          correction: 0,
        ),
        'POST /users/1/smart-goals/reset': smartGoalsJson(correction: 0),
      });
      final service = SmartGoalsService(apiClient: api);

      expect((await service.fetch(session: session)).correctionKcal, -150);

      final off = await service.setEnabled(session: session, enabled: false);
      expect(off.enabled, isFalse);
      expect(api.requestsTo('PUT /users/1/smart-goals').single.body, {
        'enabled': false,
      });

      final reset = await service.reset(session: session);
      expect(reset.hasCorrection, isFalse);
    });
  });

  group('SmartGoalsCard', () {
    Future<void> pump(
      WidgetTester tester,
      SmartGoals smart, {
      ValueChanged<bool>? onToggle,
      VoidCallback? onReset,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SmartGoalsCard(
                smartGoals: smart,
                onToggle: onToggle ?? (_) {},
                onReset: onReset ?? () {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('shows the status, history and a reset button', (tester) async {
      var resets = 0;
      bool? toggledTo;
      await pump(
        tester,
        SmartGoals.fromApi(smartGoalsJson()),
        onToggle: (value) => toggledTo = value,
        onReset: () => resets++,
      );

      expect(find.textContaining('150 kcal lower'), findsOneWidget);
      expect(find.text('4 Dec: Lowered by 150 kcal'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('smart-goals-reset')));
      expect(resets, 1);

      await tester.tap(find.byKey(const ValueKey('smart-goals-switch')));
      expect(toggledTo, isFalse);
    });

    testWidgets('no reset button when off or with nothing to reset', (
      tester,
    ) async {
      await pump(
        tester,
        SmartGoals.fromApi(
          smartGoalsJson(enabled: false, state: 'off', correction: -150),
        ),
      );
      expect(find.byKey(const ValueKey('smart-goals-reset')), findsNothing);

      await pump(tester, SmartGoals.fromApi(smartGoalsJson(correction: 0)));
      expect(find.byKey(const ValueKey('smart-goals-reset')), findsNothing);
    });

    testWidgets('the switch is disabled until the profile is complete', (
      tester,
    ) async {
      await pump(
        tester,
        SmartGoals.fromApi(
          smartGoalsJson(state: 'needs_profile', correction: 0, history: []),
        ),
      );
      final toggle = tester.widget<Switch>(
        find.byKey(const ValueKey('smart-goals-switch')),
      );
      expect(toggle.onChanged, isNull);
    });
  });
}
