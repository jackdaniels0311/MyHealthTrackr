import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/trends_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';

import 'support/fake_api_client.dart';

const session = AuthSession(
  accessToken: 'not-a-jwt',
  refreshToken: '',
  tokenType: 'bearer',
);

Map<String, dynamic> dayJson(
  String day, {
  bool food = false,
  double calories = 0,
  double protein = 0,
  int water = 0,
  bool calorieHit = false,
}) => {
  'log_day': day,
  'food_logged': food,
  'calories_kcal': calories,
  'protein_g': protein,
  'carbs_g': food ? 200 : 0,
  'fat_g': food ? 60 : 0,
  'water_ml': water,
  'calorie_goal_hit': calorieHit,
  'protein_goal_hit': false,
  'water_goal_hit': water >= 2500,
};

Map<String, dynamic> trendsJson({List<Map<String, dynamic>>? days}) => {
  'start_day': '2026-12-03',
  'end_day': '2026-12-09',
  'calorie_tolerance': 0.1,
  'targets': {
    'calories_kcal': 2000,
    'protein_g': 150,
    'carbs_g': 220,
    'fat_g': 70,
    'water_ml': 2500,
  },
  'summary': {
    'total_days': 7,
    'days_food_logged': 2,
    'days_water_logged': 1,
    'average_calories_kcal': 1950,
    'average_protein_g': 120,
    'average_carbs_g': 200,
    'average_fat_g': 60,
    'average_water_ml': 2600,
    'days_calorie_goal_hit': 2,
    'days_protein_goal_hit': 0,
    'days_water_goal_hit': 1,
  },
  'days':
      days ??
      [
        dayJson('2026-12-03', food: true, calories: 1900, calorieHit: true),
        dayJson('2026-12-04'),
        dayJson(
          '2026-12-05',
          food: true,
          calories: 2000,
          water: 2600,
          calorieHit: true,
        ),
        dayJson('2026-12-06'),
        dayJson('2026-12-07'),
        dayJson('2026-12-08'),
        dayJson('2026-12-09'),
      ],
};

TrendDayData day(DateTime date, {double? calories, int water = 0}) =>
    TrendDayData(
      date: date,
      foodLogged: calories != null,
      caloriesKcal: calories ?? 0,
      waterMl: water,
    );

void main() {
  group('TrendRange', () {
    test('each range ends today and covers its number of days', () {
      final today = DateTime(2026, 12, 9, 22, 30);
      expect(TrendRange.week.startFor(today), DateTime(2026, 12, 3));
      expect(TrendRange.month.startFor(today), DateTime(2026, 11, 10));
      expect(TrendRange.year.startFor(today), DateTime(2025, 12, 10));
    });

    test('long ranges are bucketed so charts stay readable', () {
      expect(TrendRange.week.bucketSize, TrendBucketSize.day);
      expect(TrendRange.month.bucketSize, TrendBucketSize.day);
      expect(TrendRange.threeMonths.bucketSize, TrendBucketSize.week);
      expect(TrendRange.sixMonths.bucketSize, TrendBucketSize.week);
      expect(TrendRange.year.bucketSize, TrendBucketSize.month);
    });
  });

  group('TrendsData', () {
    test('parses the API response', () {
      final data = TrendsData.fromApi(trendsJson());
      expect(data.startDay, DateTime(2026, 12, 3));
      expect(data.days, hasLength(7));
      expect(data.days[2].date, DateTime(2026, 12, 5));
      expect(data.days[2].waterMl, 2600);
      expect(data.days[2].waterGoalHit, isTrue);
      expect(data.targets.caloriesKcal, 2000);
      expect(data.targets.waterMl, 2500);
      expect(data.summary.daysCalorieGoalHit, 2);
      expect(data.summary.averageWaterMl, 2600);
    });

    test('copes with missing targets', () {
      final json = trendsJson()
        ..['targets'] = {
          'calories_kcal': null,
          'protein_g': null,
          'carbs_g': null,
          'fat_g': null,
          'water_ml': null,
        };
      final data = TrendsData.fromApi(json);
      expect(data.targets.caloriesKcal, isNull);
      expect(data.targets.waterMl, isNull);
    });

    test('rejects a response without a range', () {
      expect(
        () => TrendsData.fromApi({...trendsJson(), 'start_day': null}),
        throwsA(isA<ApiFailure>()),
      );
    });
  });

  group('bucketTrendDays', () {
    test('weeks start on Monday and the edges can be partial', () {
      // Thu 3 Dec to Wed 16 Dec 2026.
      final days = [
        for (var i = 0; i < 14; i++) day(DateTime(2026, 12, 3 + i)),
      ];
      final weeks = bucketTrendDays(days, TrendBucketSize.week);
      expect(weeks.map((w) => (w.start, w.end)).toList(), [
        (DateTime(2026, 12, 3), DateTime(2026, 12, 6)),
        (DateTime(2026, 12, 7), DateTime(2026, 12, 13)),
        (DateTime(2026, 12, 14), DateTime(2026, 12, 16)),
      ]);
    });

    test('months group by calendar month', () {
      final days = [
        for (var i = 0; i < 45; i++) day(DateTime(2026, 11, 20 + i)),
      ];
      final months = bucketTrendDays(days, TrendBucketSize.month);
      expect(months, hasLength(3));
      expect(months[0].days, hasLength(11)); // 20–30 Nov
      expect(months[1].days, hasLength(31));
      expect(months[1].start, DateTime(2026, 12, 1));
      expect(months[2].start, DateTime(2027, 1, 1));
      expect(months[2].days, hasLength(3));
    });

    test('daily buckets keep one point per day', () {
      final days = [for (var i = 0; i < 7; i++) day(DateTime(2026, 12, 3 + i))];
      expect(bucketTrendDays(days, TrendBucketSize.day), hasLength(7));
    });

    test('averages skip days with nothing logged', () {
      final week = bucketTrendDays([
        day(DateTime(2026, 12, 7), calories: 1800, water: 2000),
        day(DateTime(2026, 12, 8)),
        day(DateTime(2026, 12, 9), calories: 2200),
      ], TrendBucketSize.week).single;
      expect(week.daysFoodLogged, 2);
      expect(week.averageCaloriesKcal, 2000);
      expect(week.daysWaterLogged, 1);
      expect(week.averageWaterMl, 2000);
    });

    test('an empty bucket has no averages', () {
      final week = bucketTrendDays([
        day(DateTime(2026, 12, 7)),
      ], TrendBucketSize.week).single;
      expect(week.hasFood, isFalse);
      expect(week.averageCaloriesKcal, isNull);
      expect(week.averageWaterMl, isNull);
    });
  });

  group('TrendsService', () {
    test('asks for the chosen range ending today', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'GET /users/1/trends': trendsJson(),
      });
      final data = await TrendsService(apiClient: api).fetchTrends(
        session: session,
        range: TrendRange.month,
        today: DateTime(2026, 12, 9, 18),
      );
      final request = api.requestsTo('GET /users/1/trends').single;
      expect(request.uri.queryParameters, {
        'start_day': '2026-11-10',
        'end_day': '2026-12-09',
      });
      expect(request.session, same(session));
      expect(data.days, hasLength(7));
    });

    test('passes API errors on', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'GET /users/1/trends': const ApiFailure('Nope', statusCode: 400),
      });
      expect(
        TrendsService(
          apiClient: api,
        ).fetchTrends(session: session, range: TrendRange.week),
        throwsA(isA<ApiFailure>()),
      );
    });
  });

  group('TrendsView', () {
    Future<void> pumpView(
      WidgetTester tester, {
      TrendsData? data,
      String? error,
      TrendRange range = TrendRange.week,
      ValueChanged<TrendRange>? onRangeChanged,
      VoidCallback? onRetry,
    }) async {
      await tester.binding.setSurfaceSize(const Size(390, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrendsView(
              range: range,
              data: data,
              errorMessage: error,
              onRangeChanged: onRangeChanged ?? (_) {},
              onRetry: onRetry,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows goal days, averages, charts and weekly averages', (
      tester,
    ) async {
      await pumpView(tester, data: TrendsData.fromApi(trendsJson()));

      expect(find.text('Days on target'), findsOneWidget);
      expect(find.text('Food logged on 2 of 7 days'), findsOneWidget);
      expect(find.text('2 / 7 days'), findsOneWidget); // calories
      expect(find.text('1 / 7 days'), findsOneWidget); // water
      // Range average tile, and the 3–6 Dec week.
      expect(find.text('1,950 kcal'), findsNWidgets(2));
      expect(find.text('Target 2,000 kcal'), findsNWidgets(2)); // tile + legend
      expect(find.text('2.6 L'), findsOneWidget);
      expect(find.text('Calories'), findsWidgets);
      expect(find.text('Macros'), findsOneWidget);
      expect(find.text('Water'), findsWidgets);
      expect(find.text('Weekly averages'), findsOneWidget);
      // Thu 3 – Sun 6 Dec, then Mon 7 – Wed 9 Dec.
      expect(find.text('7–9 Dec'), findsOneWidget);
      expect(find.text('3–6 Dec'), findsOneWidget);
      expect(find.text('No food logged'), findsOneWidget);
    });

    testWidgets('picking a range reports it', (tester) async {
      TrendRange? picked;
      await pumpView(
        tester,
        data: TrendsData.fromApi(trendsJson()),
        onRangeChanged: (range) => picked = range,
      );
      final chip = find.byKey(const ValueKey('trend-range-sixMonths'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      expect(picked, TrendRange.sixMonths);
    });

    testWidgets('explains an empty range', (tester) async {
      final json = trendsJson(days: [dayJson('2026-12-09')]);
      json['summary'] = {
        ...json['summary'] as Map<String, dynamic>,
        'days_food_logged': 0,
        'days_water_logged': 0,
      };
      await pumpView(tester, data: TrendsData.fromApi(json));
      expect(find.textContaining('Nothing logged'), findsOneWidget);
      expect(find.text('Days on target'), findsNothing);
    });

    testWidgets('shows an error with a retry', (tester) async {
      var retried = false;
      await pumpView(
        tester,
        error: 'Server down',
        onRetry: () => retried = true,
      );
      expect(find.text('Server down'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(retried, isTrue);
    });
  });
}
