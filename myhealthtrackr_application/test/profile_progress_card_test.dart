import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/widgets/profile_progress_card.dart';

void main() {
  final today = DateTime(2026, 12, 10);

  WeightEntryData entry(int id, double kg, DateTime at) =>
      WeightEntryData(id: id, userId: 1, weightKg: kg, recordedAt: at);

  TrendsData week({required Set<int> calorieDaysAgo}) => TrendsData(
    startDay: today.subtract(const Duration(days: 6)),
    endDay: today,
    targets: const TrendTargets(),
    summary: const TrendSummary(
      totalDays: 7,
      daysFoodLogged: 7,
      daysWaterLogged: 0,
    ),
    days: [
      for (var i = 6; i >= 0; i--)
        TrendDayData(
          date: DateTime(today.year, today.month, today.day - i),
          foodLogged: true,
          calorieGoalHit: calorieDaysAgo.contains(i),
        ),
    ],
  );

  Future<void> pump(WidgetTester tester, ProfileProgressCard card) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: card)),
      ),
    );
  }

  testWidgets('shows weight, change, goal progress and goals hit', (
    tester,
  ) async {
    await pump(
      tester,
      ProfileProgressCard(
        entries: [
          entry(1, 100, DateTime(2026, 11, 1)),
          entry(2, 95, DateTime(2026, 12, 9)),
        ],
        goal: UserGoal(
          goalType: 'Lose',
          goalWeightKg: 90,
          goalDate: DateTime(2027, 6, 1),
          goalStartWeightKg: 100,
          weeklyGoal: -0.5,
        ),
        trends: week(calorieDaysAgo: {0, 1, 3}),
        activity: [
          ActivityDay(date: today, steps: 12000),
          ActivityDay(
            date: today.subtract(const Duration(days: 1)),
            steps: 400,
          ),
        ],
        stepsGoal: 10000,
        today: today,
        onOpenWeight: () {},
        onLogWeight: () {},
        onOpenWeek: () {},
      ),
    );

    expect(find.text('95 kg'), findsOneWidget);
    expect(find.text('−5 kg since 1 Nov'), findsOneWidget);
    expect(find.text('50% of the way'), findsOneWidget);
    expect(find.text('Goal 90 kg'), findsOneWidget);
    expect(find.text('Start 100 kg'), findsOneWidget);
    expect(find.text('3/7'), findsOneWidget); // calories
    expect(find.text('1/7'), findsOneWidget); // steps
    expect(find.text('Steps'), findsOneWidget);
  });

  testWidgets('hides steps when health sync is off', (tester) async {
    await pump(
      tester,
      ProfileProgressCard(
        entries: const [],
        goal: null,
        trends: week(calorieDaysAgo: const {}),
        activity: null,
        stepsGoal: 10000,
        fallbackWeightKg: 80,
        today: today,
        onOpenWeight: () {},
        onLogWeight: () {},
        onOpenWeek: () {},
      ),
    );

    expect(find.text('80 kg'), findsOneWidget);
    expect(find.text('Steps'), findsNothing);
    expect(find.text('Calories'), findsOneWidget);
  });
}
