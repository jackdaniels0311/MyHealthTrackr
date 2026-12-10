import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/weekly_summary_page.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/services/weekly_summary_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';

TrendDayData day(
  DateTime date, {
  double? calories,
  int water = 0,
  bool calorieHit = false,
}) => TrendDayData(
  date: date,
  foodLogged: calories != null,
  caloriesKcal: calories ?? 0,
  waterMl: water,
  calorieGoalHit: calorieHit,
);

WeightEntryData weight(DateTime at, double kg) =>
    WeightEntryData(id: at.day, userId: 1, weightKg: kg, recordedAt: at);

TrendsData trends(List<TrendDayData> days) => TrendsData(
  startDay: days.first.date,
  endDay: days.last.date,
  targets: const TrendTargets(caloriesKcal: 2000, waterMl: 2500),
  summary: const TrendSummary(
    totalDays: 0,
    daysFoodLogged: 0,
    daysWaterLogged: 0,
  ),
  days: days,
);

UserGoal goal(String type) => UserGoal(
  goalType: type,
  goalWeightKg: 75,
  goalDate: DateTime(2027, 6, 1),
  goalStartWeightKg: 85,
  weeklyGoal: -0.5,
);

void main() {
  group('weeks', () {
    test('weeks start on Monday', () {
      expect(weekStartFor(DateTime(2026, 12, 10, 18)), DateTime(2026, 12, 7));
      expect(weekStartFor(DateTime(2026, 12, 13)), DateTime(2026, 12, 7));
      expect(weekStartFor(DateTime(2026, 12, 7)), DateTime(2026, 12, 7));
    });

    test('a Sunday summary is about this week, otherwise last week', () {
      // Sunday 13 December 2026.
      expect(
        defaultSummaryWeek(DateTime(2026, 12, 13, 19)),
        DateTime(2026, 12, 7),
      );
      // Monday 14 December 2026.
      expect(
        defaultSummaryWeek(DateTime(2026, 12, 14, 8)),
        DateTime(2026, 12, 7),
      );
      // Thursday 10 December 2026.
      expect(
        defaultSummaryWeek(DateTime(2026, 12, 10)),
        DateTime(2026, 11, 30),
      );
    });
  });

  group('WeeklySummary.build', () {
    final weekStart = DateTime(2026, 11, 30);
    final sunday = DateTime(2026, 12, 6);

    test('averages this week and compares with the week before', () {
      final summary = WeeklySummary.build(
        weekStart: weekStart,
        today: sunday,
        trends: trends([
          day(DateTime(2026, 11, 24), calories: 2400),
          day(DateTime(2026, 11, 25), calories: 2200, water: 2000),
          day(DateTime(2026, 11, 30), calories: 1800, calorieHit: true),
          day(DateTime(2026, 12, 1)),
          day(DateTime(2026, 12, 2), calories: 2200, water: 3000),
          day(DateTime(2026, 12, 3), water: 1000),
        ]),
        weights: const [],
      );
      expect(summary.week.averageCaloriesKcal, 2000);
      expect(summary.week.averageWaterMl, 2000);
      expect(summary.caloriesChangeKcal, -300);
      expect(summary.waterChangeMl, 0);
      expect(summary.week.daysCalorieGoalHit, 1);
      expect(summary.daysLogged, 3);
      expect(summary.daysSoFar, 7);
      // Sunday is still part of the week until midnight.
      expect(summary.isInProgress, isTrue);
    });

    test('a weigh-in counts as a logged day', () {
      final summary = WeeklySummary.build(
        weekStart: weekStart,
        today: sunday,
        trends: trends([day(DateTime(2026, 11, 30))]),
        weights: [weight(DateTime(2026, 12, 4, 7), 80)],
      );
      expect(summary.loggedDays, {DateTime(2026, 12, 4)});
    });

    test('weight change runs from the last weigh-in before the week', () {
      final summary = WeeklySummary.build(
        weekStart: weekStart,
        today: sunday,
        trends: trends([day(weekStart)]),
        weights: [
          weight(DateTime(2026, 11, 20, 8), 83),
          weight(DateTime(2026, 11, 27, 8), 82.4),
          weight(DateTime(2026, 12, 2, 8), 82.0),
          weight(DateTime(2026, 12, 6, 8), 81.8),
          weight(DateTime(2026, 12, 8, 8), 80),
        ],
        goal: goal('Lose Weight'),
      );
      expect(summary.weightStartKg, 82.4);
      expect(summary.weightEndKg, 81.8);
      expect(summary.weighIns, 2);
      expect(summary.weightChangeKg, closeTo(-0.6, 0.001));
      expect(summary.weightOnTrack, isTrue);
    });

    test('no weigh-ins in the week means no change', () {
      final summary = WeeklySummary.build(
        weekStart: weekStart,
        today: sunday,
        trends: trends([day(weekStart)]),
        weights: [weight(DateTime(2026, 11, 27, 8), 82.4)],
      );
      expect(summary.weighIns, 0);
      expect(summary.weightChangeKg, isNull);
    });

    test('gaining against a weight-loss goal is off track', () {
      final summary = WeeklySummary.build(
        weekStart: weekStart,
        today: sunday,
        trends: trends([day(weekStart)]),
        weights: [
          weight(DateTime(2026, 11, 30, 8), 80),
          weight(DateTime(2026, 12, 5, 8), 80.5),
        ],
        goal: goal('Lose Weight'),
      );
      expect(summary.weightChangeKg, closeTo(0.5, 0.001));
      expect(summary.weightOnTrack, isFalse);
    });

    test('a week in progress only counts the days so far', () {
      final summary = WeeklySummary.build(
        weekStart: DateTime(2026, 12, 7),
        today: DateTime(2026, 12, 10),
        trends: trends([
          day(DateTime(2026, 12, 7), calories: 1800),
          day(DateTime(2026, 12, 8), calories: 1900),
        ]),
        weights: const [],
      );
      expect(summary.isInProgress, isTrue);
      expect(summary.daysSoFar, 4);
      expect(summary.daysLogged, 2);
      expect(summary.previousWeek, isNull);
    });
  });

  group('weekly summary reminder', () {
    test('defaults to Sunday evening and is off', () {
      final setting = ReminderSetting.defaultFor(ReminderKind.weeklySummary);
      expect(setting.enabled, isFalse);
      expect(setting.weekday, DateTime.sunday);
      expect(setting.time, const TimeOfDay(hour: 19, minute: 0));
      expect(ReminderKind.weeklySummary.isWeekly, isTrue);
    });

    test('is queued once a week on its day', () {
      final planned = ReminderService.planReminders(
        settings: [
          ReminderSetting.defaultFor(
            ReminderKind.weeklySummary,
          ).copyWith(enabled: true),
        ],
        // Thursday 10 December 2026.
        now: DateTime(2026, 12, 10, 10),
        doneToday: const {},
        days: ReminderService.daysAhead,
      );
      expect(planned.map((r) => r.at), [DateTime(2026, 12, 13, 19)]);
    });
  });

  group('WeeklySummaryView', () {
    Future<void> pump(WidgetTester tester, WeeklySummary summary) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeeklySummaryView(
              weekStart: summary.weekStart,
              thisWeek: DateTime(2026, 12, 7),
              summary: summary,
              onPreviousWeek: () {},
              onOpenTrends: () {},
            ),
          ),
        ),
      );
    }

    testWidgets('shows days logged, streak, weight and averages', (
      tester,
    ) async {
      final summary = WeeklySummary.build(
        weekStart: DateTime(2026, 11, 30),
        today: DateTime(2026, 12, 10),
        trends: trends([
          day(DateTime(2026, 11, 30), calories: 1800, calorieHit: true),
          day(DateTime(2026, 12, 2), calories: 2200, water: 3000),
        ]),
        weights: [
          weight(DateTime(2026, 11, 27, 8), 82.4),
          weight(DateTime(2026, 12, 6, 8), 81.8),
        ],
        goal: goal('Lose Weight'),
        streak: const StreakData(
          currentDays: 12,
          longestDays: 20,
          loggedToday: true,
        ),
      );
      await pump(tester, summary);

      expect(find.text('Last week'), findsOneWidget);
      expect(find.text('30 Nov – 6 Dec'), findsOneWidget);
      expect(find.text('12 days'), findsOneWidget);
      expect(find.text('streak · best 20'), findsOneWidget);
      expect(find.text('−0.6 kg'), findsOneWidget);
      expect(find.text('82.4 kg → 81.8 kg · 1 weigh-in'), findsOneWidget);
      expect(find.text('2,000 kcal'), findsOneWidget);
      expect(find.text('1 / 7 days'), findsOneWidget);
      expect(find.text('See all trends'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty week says so', (tester) async {
      final summary = WeeklySummary.build(
        weekStart: DateTime(2026, 12, 7),
        today: DateTime(2026, 12, 10),
        trends: trends([day(DateTime(2026, 12, 7))]),
        weights: const [],
      );
      await pump(tester, summary);
      expect(find.text('This week'), findsOneWidget);
      expect(
        find.textContaining('No meals or water logged this week yet'),
        findsOneWidget,
      );
      expect(find.text('No weigh-ins yet this week'), findsOneWidget);
    });
  });
}
