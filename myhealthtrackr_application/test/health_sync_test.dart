import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/health_sync_page.dart';
import 'package:myhealthtrackr/services/health/activity_goals.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/health/manual_workouts.dart';
import 'package:myhealthtrackr/pages/activity_page.dart';
import 'package:myhealthtrackr/widgets/activity_card.dart';
import 'package:myhealthtrackr/widgets/health_workouts_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHealthStore implements HealthStore {
  FakeHealthStore({this.platform = HealthPlatform.appleHealth});

  @override
  final HealthPlatform platform;

  HealthAvailability available = HealthAvailability.available;
  bool grant = true;
  int accessRequests = 0;
  List<HealthWeightSample> weights = [];
  double? active = 312;
  int? stepCount = 6480;
  List<HealthWorkout> workoutList = [];
  final List<(double, DateTime)> written = [];
  final List<DateTime> readFrom = [];

  @override
  Future<HealthAvailability> availability() async => available;

  @override
  Future<void> openInstall() async {}

  @override
  Future<bool> requestAccess() async {
    accessRequests++;
    return grant;
  }

  @override
  Future<List<HealthWeightSample>> readWeights(
    DateTime from,
    DateTime to,
  ) async {
    readFrom.add(from);
    return weights
        .where((w) => !w.recordedAt.isBefore(from) && !w.recordedAt.isAfter(to))
        .toList();
  }

  @override
  Future<double?> activeCalories(DateTime from, DateTime to) async => active;

  /// Every day from [from] to [to] gets [active] / [stepCount].
  Map<DateTime, double> _everyDay(DateTime from, DateTime to, num? value) => {
    if (value != null)
      for (
        var day = DateTime(from.year, from.month, from.day);
        !day.isAfter(to);
        day = DateTime(day.year, day.month, day.day + 1)
      )
        day: value.toDouble(),
  };

  final List<(DateTime, DateTime)> dailyQueries = [];

  @override
  Future<Map<DateTime, double>> dailyActiveCalories(
    DateTime from,
    DateTime to,
  ) async {
    dailyQueries.add((from, to));
    return _everyDay(from, to, active);
  }

  @override
  Future<Map<DateTime, double>> dailySteps(DateTime from, DateTime to) async =>
      _everyDay(from, to, stepCount);

  @override
  Future<List<HealthWorkout>> workouts(DateTime from, DateTime to) async =>
      workoutList;

  @override
  Future<int?> steps(DateTime from, DateTime to) async => stepCount;

  @override
  Future<bool> writeWeight(double weightKg, DateTime recordedAt) async {
    written.add((weightKg, recordedAt));
    return true;
  }
}

HealthWeightSample sample(
  String id,
  double kg,
  DateTime at, {
  String sourceId = 'com.withings.wiScaleNG',
  String sourceName = 'Withings',
}) => HealthWeightSample(
  id: id,
  weightKg: kg,
  recordedAt: at,
  sourceId: sourceId,
  sourceName: sourceName,
);

void main() {
  final now = DateTime(2026, 12, 10, 9, 30);
  late FakeHealthStore store;
  late HealthSyncService service;
  late List<KnownWeight> known;
  late List<(double, DateTime)> logged;

  Future<List<KnownWeight>> knownWeights() async => known;
  Future<void> logWeight(double kg, DateTime at) async {
    logged.add((kg, at));
    known.add((weightKg: kg, recordedAt: at));
  }

  Future<HealthSyncResult> sync() =>
      service.syncNow(knownWeights: knownWeights, logWeight: logWeight);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ActivityGoalsService.instance = ActivityGoalsService();
    ManualWorkoutsService.instance = ManualWorkoutsService();
    store = FakeHealthStore();
    service = HealthSyncService(store: store, clock: () => now);
    known = [];
    logged = [];
  });

  group('HealthSyncService', () {
    test('turning on asks for access and stays off if refused', () async {
      store.grant = false;
      expect(await service.turnOn(), isFalse);
      expect(service.enabled, isFalse);

      store.grant = true;
      expect(await service.turnOn(), isTrue);
      expect(service.enabled, isTrue);
      expect(store.accessRequests, 2);
    });

    test('does nothing while off', () async {
      store.weights = [sample('a', 80, now.subtract(const Duration(days: 1)))];
      final result = await sync();
      expect(result.importedWeights, 0);
      expect(logged, isEmpty);
      expect(store.readFrom, isEmpty);
      expect(service.activeCaloriesToday, isNull);
    });

    test('first sync imports the last 30 days, rounded to 0.1 kg', () async {
      await service.turnOn();
      store.weights = [
        sample('old', 85, now.subtract(const Duration(days: 40))),
        sample('b', 81.64999, now.subtract(const Duration(days: 2))),
        sample('a', 82.2, now.subtract(const Duration(days: 10))),
      ];

      final result = await sync();

      expect(result.importedWeights, 2);
      expect(logged.map((e) => e.$1), [82.2, 81.6]);
      expect(store.readFrom.single, now.subtract(const Duration(days: 30)));
      expect(service.lastSyncedAt, now);
      expect(service.activeCaloriesToday, 312);
      expect(service.stepsToday, 6480);
    });

    test('skips weights this app wrote and ones already logged', () async {
      await service.turnOn();
      final at = now.subtract(const Duration(hours: 3));
      known = [(weightKg: 80.4, recordedAt: at)];
      store.weights = [
        sample(
          'own',
          79,
          at,
          sourceId: 'com.jackdaniels.MyHealthTrackr',
          sourceName: 'MyHealthTrackr',
        ),
        // Same weigh-in as the one already logged, a few minutes apart.
        sample('dupe', 80.43, at.add(const Duration(minutes: 4))),
      ];

      expect((await sync()).importedWeights, 0);
      expect(logged, isEmpty);
    });

    test('never imports the same reading twice', () async {
      await service.turnOn();
      store.weights = [sample('a', 80, now.subtract(const Duration(hours: 1)))];
      await sync();
      // The user deletes the imported entry in the app.
      known = [];
      await sync();
      expect(logged, hasLength(1));
    });

    test('later syncs look back two days past the last one', () async {
      await service.turnOn();
      await sync();
      final later = HealthSyncService(
        store: store,
        clock: () => now.add(const Duration(days: 1)),
      );
      await later.syncNow(knownWeights: knownWeights, logWeight: logWeight);
      expect(store.readFrom.last, now.subtract(const Duration(days: 2)));
    });

    test('syncIfDue waits 15 minutes between syncs', () async {
      var clock = now;
      service = HealthSyncService(store: store, clock: () => clock);
      await service.turnOn();

      expect(
        await service.syncIfDue(
          knownWeights: knownWeights,
          logWeight: logWeight,
        ),
        isNotNull,
      );
      clock = now.add(const Duration(minutes: 5));
      expect(
        await service.syncIfDue(
          knownWeights: knownWeights,
          logWeight: logWeight,
        ),
        isNull,
      );
      clock = now.add(const Duration(minutes: 16));
      expect(
        await service.syncIfDue(
          knownWeights: knownWeights,
          logWeight: logWeight,
        ),
        isNotNull,
      );
    });

    test('active calories from yesterday are not shown today', () async {
      var clock = now;
      service = HealthSyncService(store: store, clock: () => clock);
      await service.turnOn();
      await service.syncNow(knownWeights: knownWeights, logWeight: logWeight);
      expect(service.activeCaloriesToday, 312);
      clock = now.add(const Duration(days: 1));
      expect(service.activeCaloriesToday, isNull);
      expect(service.stepsToday, isNull);
    });

    test('exports logged weights only while on', () async {
      await service.exportWeight(80, now);
      expect(store.written, isEmpty);
      await service.turnOn();
      await service.exportWeight(80, now);
      expect(store.written, [(80.0, now)]);
    });

    test('reads today\'s workouts and clears them the next day', () async {
      var clock = now;
      service = HealthSyncService(store: store, clock: () => clock);
      await service.turnOn();
      store.workoutList = [
        HealthWorkout(
          id: 'w1',
          kind: WorkoutKind.running,
          start: DateTime(2026, 12, 10, 7, 5),
          end: DateTime(2026, 12, 10, 7, 47),
          kcal: 412,
          distanceMetres: 5230,
        ),
      ];
      await service.syncNow(knownWeights: knownWeights, logWeight: logWeight);
      expect(service.workoutsToday.single.kind, WorkoutKind.running);
      clock = now.add(const Duration(days: 1));
      expect(service.workoutsToday, isEmpty);
    });

    test('groups activity names into workout kinds', () {
      expect(
        WorkoutKind.fromActivityName('TRADITIONAL_STRENGTH_TRAINING'),
        WorkoutKind.strength,
      );
      expect(WorkoutKind.fromActivityName('BIKING'), WorkoutKind.cycling);
      expect(
        WorkoutKind.fromActivityName('HIGH_INTENSITY_INTERVAL_TRAINING'),
        WorkoutKind.hiit,
      );
      expect(
        WorkoutKind.fromActivityName('SWIMMING_POOL'),
        WorkoutKind.swimming,
      );
      expect(WorkoutKind.fromActivityName('TABLE_TENNIS'), WorkoutKind.sport);
      expect(WorkoutKind.fromActivityName('OTHER'), WorkoutKind.other);
    });

    test('formats workout durations', () {
      expect(formatWorkoutDuration(const Duration(minutes: 42)), '42 min');
      expect(formatWorkoutDuration(const Duration(minutes: 60)), '1 h');
      expect(formatWorkoutDuration(const Duration(minutes: 65)), '1 h 5 min');
      expect(formatWorkoutDuration(const Duration(seconds: 20)), '1 min');
    });

    test('asks once for access to new data if sync was on before', () async {
      // Saved by the first version, which only read weight and calories.
      SharedPreferences.setMockInitialValues({
        'health_sync.v1': '{"enabled":true,"imported_ids":[]}',
      });
      service = HealthSyncService(store: store, clock: () => now);
      await sync();
      await sync();
      expect(store.accessRequests, 1);
      expect(service.stepsToday, 6480);
    });

    test('no extra ask for people who turned it on with everything', () async {
      await service.turnOn();
      await sync();
      expect(store.accessRequests, 1);
    });

    test('remembers it is on across restarts', () async {
      await service.turnOn();
      await sync();
      final restarted = HealthSyncService(store: store, clock: () => now);
      await restarted.initialize();
      expect(restarted.enabled, isTrue);
      expect(restarted.lastSyncedAt, now);
    });
  });

  group('HealthSyncPage', () {
    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(home: HealthSyncPage(service: service)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows what syncs with the switch off', (tester) async {
      await pump(tester);
      expect(find.text('Apple Health'), findsOneWidget);
      expect(find.text('Sync with Apple Health'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Weight'), findsOneWidget);
      expect(find.text('Active calories'), findsOneWidget);
      expect(find.text('Steps'), findsOneWidget);
      expect(find.text('Workouts'), findsOneWidget);
      expect(find.text('Sync now'), findsNothing);
    });

    testWidgets('stays off when access is refused', (tester) async {
      store.grant = false;
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('health-sync-switch')));
      await tester.pumpAndSettle();
      expect(store.accessRequests, 1);
      expect(service.enabled, isFalse);
      expect(find.text('Off'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('asks to install Health Connect when it is missing', (
      tester,
    ) async {
      store = FakeHealthStore(platform: HealthPlatform.healthConnect)
        ..available = HealthAvailability.needsInstall;
      service = HealthSyncService(store: store, clock: () => now);
      await pump(tester);
      expect(find.text('Health Connect'), findsOneWidget);
      expect(find.text('Get Health Connect'), findsOneWidget);
      expect(find.byKey(const ValueKey('health-sync-switch')), findsNothing);
    });

    testWidgets('explains when the device has no health app', (tester) async {
      store.available = HealthAvailability.unsupported;
      await pump(tester);
      expect(find.text('Not available on this device'), findsOneWidget);
    });
  });

  group('HealthWorkoutsCard', () {
    testWidgets('lists each workout with time, length and calories', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HealthWorkoutsCard(
              workouts: [
                HealthWorkout(
                  id: 'w1',
                  kind: WorkoutKind.running,
                  start: DateTime(2026, 12, 10, 7, 5),
                  end: DateTime(2026, 12, 10, 7, 47),
                  kcal: 412.4,
                  distanceMetres: 5230,
                ),
                HealthWorkout(
                  id: 'w2',
                  kind: WorkoutKind.strength,
                  start: DateTime(2026, 12, 10, 18, 0),
                  end: DateTime(2026, 12, 10, 19, 5),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Run'), findsOneWidget);
      expect(find.text('7:05 AM · 42 min · 5.2 km'), findsOneWidget);
      expect(find.text('412 kcal'), findsOneWidget);
      expect(find.text('Strength training'), findsOneWidget);
      expect(find.text('6:00 PM · 1 h 5 min'), findsOneWidget);
    });
  });

  group('Activity', () {
    test(
      'fetchRecentActivity returns 7 days and files workouts by day',
      () async {
        await service.turnOn();
        store.workoutList = [
          HealthWorkout(
            id: 'mon',
            kind: WorkoutKind.cycling,
            start: DateTime(2026, 12, 7, 18),
            end: DateTime(2026, 12, 7, 19),
          ),
          HealthWorkout(
            id: 'today',
            kind: WorkoutKind.running,
            start: DateTime(2026, 12, 10, 7),
            end: DateTime(2026, 12, 10, 7, 30),
          ),
        ];

        final days = await service.fetchRecentActivity();

        expect(days, hasLength(7));
        expect(days.first.date, DateTime(2026, 12, 4));
        expect(days.last.date, DateTime(2026, 12, 10));
        expect(days[3].workouts.single.id, 'mon');
        expect(days.last.workouts.single.id, 'today');
        expect(days.last.steps, 6480);
        expect(service.workoutsToday.single.id, 'today');
      },
    );

    test('a year is one daily query per figure, not one per day', () async {
      await service.turnOn();
      final days = await service.fetchRecentActivity(days: 365);
      expect(days, hasLength(365));
      expect(store.dailyQueries, hasLength(1));
      expect(days.first.date, DateTime(2025, 12, 11));
      expect(days.every((day) => day.activeKcal == 312), isTrue);
    });

    testWidgets('range chips switch the charts to weekly and monthly bars', (
      tester,
    ) async {
      await service.turnOn();
      tester.view.physicalSize = const Size(1170, 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ActivityPage(service: service)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Daily average'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('activity-range-threeMonths')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Daily average'), findsNWidgets(2));
      expect(store.dailyQueries.last.$1, DateTime(2026, 9, 11));

      final year = find.byKey(const ValueKey('activity-range-year'));
      await tester.tap(year);
      await tester.pumpAndSettle();
      expect(store.dailyQueries.last.$1, DateTime(2025, 12, 11));
      // First and last month on both charts.
      expect(find.text("Dec '25"), findsNWidgets(2));
      expect(find.text("Dec '26"), findsNWidgets(2));
      expect(find.text('No active calories in this period yet.'), findsNothing);
    });

    testWidgets('all five range chips fit across a phone', (tester) async {
      await service.turnOn();
      // iPhone 16-sized screen: 393 points wide.
      tester.view.physicalSize = const Size(1179, 4000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ActivityPage(service: service)),
      );
      await tester.pumpAndSettle();
      final year = tester.getRect(
        find.byKey(const ValueKey('activity-range-year')),
      );
      expect(year.right, lessThanOrEqualTo(393 - 20));
    });

    test('with sync off, activity has only workouts logged by hand', () async {
      final days = await service.fetchRecentActivity();
      expect(days, hasLength(7));
      expect(days.every((day) => day.activeKcal == null), isTrue);
      expect(days.every((day) => day.steps == null), isTrue);
      expect(days.every((day) => day.workouts.isEmpty), isTrue);
    });

    testWidgets('Home card shows burned, steps and workout time', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityCard(
              burnedKcal: 420,
              steps: 6480,
              workouts: [
                HealthWorkout(
                  id: 'w',
                  kind: WorkoutKind.running,
                  start: DateTime(2026, 12, 10, 7),
                  end: DateTime(2026, 12, 10, 7, 42),
                ),
              ],
              onTap: () => tapped = true,
            ),
          ),
        ),
      );
      expect(find.text('420 / 500 kcal'), findsOneWidget);
      expect(find.text('6,480 / 10,000'), findsOneWidget);
      expect(find.text('42 / 60 min'), findsOneWidget);
      expect(find.text('Eaten'), findsNothing);
      await tester.tap(find.text('Activity'));
      expect(tapped, isTrue);
    });

    testWidgets('Activity page shows today, the week and workouts', (
      tester,
    ) async {
      await service.turnOn();
      store.workoutList = [
        HealthWorkout(
          id: 'w',
          kind: WorkoutKind.strength,
          start: DateTime(2026, 12, 10, 6),
          end: DateTime(2026, 12, 10, 6, 50),
          kcal: 280,
        ),
      ];
      tester.view.physicalSize = const Size(1170, 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ActivityPage(service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Today'), findsWidgets);
      expect(find.text('312 / 500 kcal'), findsOneWidget);
      expect(find.text('6,480 / 10,000'), findsOneWidget);
      expect(find.text('50 / 60 min'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Burned'), findsWidgets);
      expect(find.text('Eaten vs burned'), findsNothing);
      expect(find.text('Avg 312 kcal'), findsOneWidget);
      expect(find.text('Avg 6,480'), findsOneWidget);
      expect(find.text('Workouts this week'), findsOneWidget);
      expect(find.text('Strength training'), findsWidgets);
      expect(find.text('280 kcal'), findsOneWidget);
    });

    testWidgets('empty charts say so instead of showing a bare grid', (
      tester,
    ) async {
      await service.turnOn();
      store
        ..active = 0
        ..stepCount = 0;
      tester.view.physicalSize = const Size(1170, 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ActivityPage(service: service)),
      );
      await tester.pumpAndSettle();
      expect(find.text('No active calories this week yet.'), findsOneWidget);
      expect(find.text('No steps recorded this week yet.'), findsOneWidget);
    });

    testWidgets('daily goals can be changed from the Activity page', (
      tester,
    ) async {
      await service.turnOn();
      tester.view.physicalSize = const Size(1170, 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ActivityPage(service: service)),
      );
      await tester.pumpAndSettle();
      expect(find.text('312 / 500 kcal'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('activity-goals-button')));
      await tester.pumpAndSettle();
      expect(find.text('Daily goals'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('activity-goal-burned-plus')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('activity-goal-burned-plus')));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('activity-goal-workouts-minus')),
      );
      await tester.tap(find.byKey(const ValueKey('activity-goal-steps-plus')));
      await tester.pump();
      expect(find.text('600'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('activity-goals-save')));
      await tester.pumpAndSettle();

      expect(find.text('312 / 600 kcal'), findsOneWidget);
      expect(find.text('0 / 55 min'), findsOneWidget);
      expect(find.text('6,480 / 10,500'), findsOneWidget);

      // Saved for next time.
      final reloaded = ActivityGoalsService();
      await reloaded.initialize();
      expect(
        reloaded.goals,
        const ActivityGoals(workoutMinutes: 55, burnedKcal: 600, steps: 10500),
      );
    });

    test('saved goals outside the allowed range are clamped', () async {
      SharedPreferences.setMockInitialValues({
        'activity_goals.v1':
            '{"workout_minutes": 0, "burned_kcal": 99999, "steps": 8000}',
      });
      final goals = ActivityGoalsService();
      await goals.initialize();
      expect(goals.goals.workoutMinutes, ActivityGoals.workoutMinutesRange.min);
      expect(goals.goals.burnedKcal, ActivityGoals.burnedKcalRange.max);
      expect(goals.goals.steps, 8000);
    });
  });
}
