import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/activity_page.dart';
import 'package:myhealthtrackr/services/health/activity_goals.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/health/manual_workouts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'health_sync_test.dart' show FakeHealthStore;

void main() {
  final now = DateTime(2026, 12, 10, 18, 30);
  late ManualWorkoutsService manual;
  late FakeHealthStore store;
  late HealthSyncService health;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ActivityGoalsService.instance = ActivityGoalsService();
    manual = ManualWorkoutsService(clock: () => now);
    ManualWorkoutsService.instance = manual;
    store = FakeHealthStore();
    health = HealthSyncService(store: store, clock: () => now, manual: manual);
  });

  group('ManualWorkoutsService', () {
    test('saves, edits and deletes workouts, and keeps them', () async {
      final gym = await manual.save(
        kind: WorkoutKind.strength,
        start: DateTime(2026, 12, 10, 17),
        duration: const Duration(minutes: 45),
        kcal: 200,
      );
      await manual.save(
        kind: WorkoutKind.sport,
        start: DateTime(2026, 12, 9, 19),
        duration: const Duration(minutes: 60),
        kcal: 400,
      );

      expect(manual.onDay(now).single.id, gym.id);
      expect(manual.onDay(now).single.manual, isTrue);
      expect(manual.caloriesOn(now), 200);
      expect(manual.caloriesOn(DateTime(2026, 12, 9)), 400);
      expect(manual.caloriesOn(DateTime(2026, 12, 8)), isNull);

      await manual.save(
        id: gym.id,
        kind: WorkoutKind.strength,
        start: gym.start,
        duration: const Duration(minutes: 60),
        kcal: 250,
      );
      expect(manual.onDay(now).single.duration.inMinutes, 60);
      expect(manual.caloriesOn(now), 250);

      // A fresh service reads the same list back from the device.
      final reloaded = ManualWorkoutsService(clock: () => now);
      await reloaded.initialize();
      expect(reloaded.workouts, hasLength(2));
      expect(reloaded.onDay(now).single.kind, WorkoutKind.strength);
      expect(reloaded.caloriesOn(now), 250);

      await manual.delete(gym.id);
      expect(manual.onDay(now), isEmpty);
      expect(manual.caloriesOn(now), isNull);
    });

    test(
      'estimates active calories from the type, length and weight',
      () async {
        // (5 METs - 1 at rest) x 70 kg x 0.5 h.
        expect(
          manual.estimateCalories(
            WorkoutKind.strength,
            const Duration(minutes: 30),
          ),
          140,
        );
        await manual.setBodyWeight(90);
        // 8.8 x 90 x 0.5 = 396, rounded to 5.
        expect(
          manual.estimateCalories(
            WorkoutKind.running,
            const Duration(minutes: 30),
          ),
          395,
        );
      },
    );

    test('drops workouts older than the longest chart range', () async {
      await manual.save(
        kind: WorkoutKind.walking,
        start: now.subtract(const Duration(days: 500)),
        duration: const Duration(minutes: 30),
        kcal: 100,
      );
      expect(manual.workouts, isEmpty);
    });
  });

  group('Activity totals', () {
    test('logged calories and workouts add to what Health recorded', () async {
      await health.turnOn();
      store.workoutList = [
        HealthWorkout(
          id: 'watch-run',
          kind: WorkoutKind.running,
          start: DateTime(2026, 12, 10, 7),
          end: DateTime(2026, 12, 10, 7, 30),
          kcal: 300,
        ),
      ];
      await manual.save(
        kind: WorkoutKind.strength,
        start: DateTime(2026, 12, 10, 17),
        duration: const Duration(minutes: 45),
        kcal: 180,
      );

      final days = await health.fetchRecentActivity();

      expect(health.healthActiveCaloriesToday, 312);
      expect(health.activeCaloriesToday, 312 + 180);
      expect(health.healthWorkoutsToday.single.id, 'watch-run');
      expect(health.workoutsToday.map((w) => w.kind), [
        WorkoutKind.running,
        WorkoutKind.strength,
      ]);
      expect(days.last.activeKcal, 312 + 180);
      expect(days.last.workoutTime, const Duration(minutes: 75));
      // Other days are Health only.
      expect(days.first.activeKcal, 312);
    });

    test('with sync off, logged workouts still count', () async {
      expect(health.activeCaloriesToday, isNull);
      await manual.save(
        kind: WorkoutKind.sport,
        start: DateTime(2026, 12, 10, 12),
        duration: const Duration(minutes: 60),
        kcal: 420,
      );
      expect(health.activeCaloriesToday, 420);
      expect(health.workoutsToday, hasLength(1));
      final days = await health.fetchRecentActivity();
      expect(days.last.activeKcal, 420);
      expect(days.first.activeKcal, isNull);
    });
  });

  group('Activity page', () {
    late HealthSyncService live;

    setUp(() {
      // The sheet starts workouts at the real time, so use the real clock.
      manual = ManualWorkoutsService();
      live = HealthSyncService(store: FakeHealthStore(), manual: manual);
    });

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: ActivityPage(service: live)));
      await tester.pumpAndSettle();
    }

    testWidgets('a workout can be logged, edited and deleted with sync off', (
      tester,
    ) async {
      await pumpPage(tester);
      expect(find.text('Connect Apple Health'), findsOneWidget);
      expect(find.text('0 / 500 kcal'), findsOneWidget);
      expect(find.text('History'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('activity-log-workout')));
      await tester.pumpAndSettle();
      expect(find.text('Log a workout'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('log-workout-kind-running')));
      await tester.pump();
      // 30 min run at 70 kg: 8.8 x 70 x 0.5 = 308, rounded to 310.
      expect(find.text('310'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('log-workout-minutes-plus')));
      await tester.pump();
      expect(find.text('35 min'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('log-workout-kcal')),
        '350',
      );
      await tester.tap(find.byKey(const ValueKey('log-workout-save')));
      await tester.pumpAndSettle();

      expect(manual.workouts.single.kcal, 350);
      expect(find.text('350 / 500 kcal'), findsOneWidget);
      expect(find.text('35 / 60 min'), findsOneWidget);
      expect(find.text('Run'), findsOneWidget);
      expect(find.textContaining('Logged by you'), findsOneWidget);

      final id = manual.workouts.single.id;
      await tester.tap(find.byKey(ValueKey('workout-row-$id')));
      await tester.pumpAndSettle();
      expect(find.text('Edit workout'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('log-workout-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(manual.workouts, isEmpty);
      expect(find.text('0 / 500 kcal'), findsOneWidget);
    });

    testWidgets('Health workouts can\'t be edited from the list', (
      tester,
    ) async {
      final store = FakeHealthStore();
      final today = DateTime.now();
      store.workoutList = [
        HealthWorkout(
          id: 'watch',
          kind: WorkoutKind.cycling,
          start: DateTime(today.year, today.month, today.day),
          end: DateTime(today.year, today.month, today.day, 0, 40),
        ),
      ];
      live = HealthSyncService(store: store, manual: manual);
      await live.turnOn();
      await pumpPage(tester);
      expect(find.text('Cycle'), findsOneWidget);
      expect(find.byKey(const ValueKey('workout-row-watch')), findsNothing);
    });
  });
}
