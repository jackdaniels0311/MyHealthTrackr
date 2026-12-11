import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/home_widget_sync.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 11, 8, 15);
  late List<Map<String, Object>> writes;
  late HomeWidgetSync sync;

  setUp(() {
    writes = [];
    sync = HomeWidgetSync(
      write: (data) async => writes.add(data),
      clock: () => now,
    );
  });

  test('saves today\'s calories, goal and day', () async {
    await sync.updateCalories(
      date: DateTime(2026, 12, 11),
      eatenKcal: 1240.4,
      goalKcal: 2100,
    );
    expect(writes.single, {
      'signed_in': true,
      'day': '2026-12-11',
      'eaten_kcal': 1240,
      'goal_kcal': 2100,
      'streak_days': 0,
      'water_day': '',
      'water_ml': 0,
      'water_goal_ml': 0,
      'weight_day': '',
      'weight_kg': 0.0,
      'weight_change_kg': 0.0,
      'weight_change_days': 0,
      'weight_recent_kg': '',
      'dark_mode': true,
      'accent_argb': 0xFFDB5A2C,
    });
    expect(sync.snapshot.leftKcal, 860);
  });

  test('ignores other days so browsing the Diary changes nothing', () async {
    await sync.updateCalories(
      date: DateTime(2026, 12, 10),
      eatenKcal: 2400,
      goalKcal: 2100,
    );
    expect(writes, isEmpty);
  });

  test('only writes when something changed', () async {
    for (var i = 0; i < 3; i++) {
      await sync.updateCalories(date: now, eatenKcal: 500, goalKcal: 2000);
    }
    expect(writes, hasLength(1));
    await sync.updateCalories(date: now, eatenKcal: 650, goalKcal: 2000);
    expect(writes, hasLength(2));
    expect(sync.snapshot.leftKcal, 1350);
  });

  test('follows the streak and blanks on sign-out', () async {
    sync.start();
    StreakStore.instance.set(
      7,
      const StreakData(currentDays: 12, longestDays: 20, loggedToday: true),
    );
    await Future<void>.delayed(Duration.zero);
    expect(writes.last['streak_days'], 12);

    await sync.updateCalories(date: now, eatenKcal: 2300, goalKcal: 2100);
    expect(sync.snapshot.leftKcal, -200);
    expect(writes.last['streak_days'], 12);

    await sync.signedOut();
    expect(writes.last['signed_in'], false);
    expect(writes.last['goal_kcal'], 0);
    expect(writes.last['day'], '');
  });

  test('follows the app\'s mode and accent, also after sign-out', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    ThemeController.instance = theme;
    addTearDown(() {
      ThemeController.instance = ThemeController();
      AppColours.palette = AppPalette.of(
        AppThemeMode.dark,
        AccentColour.orange,
      );
    });
    sync.start();
    await theme.setMode(AppThemeMode.light);
    await theme.setAccent(AccentColour.fromId('blue'));
    expect(writes.last['dark_mode'], false);
    expect(writes.last['accent_argb'], 0xFF2F74E8);

    await sync.signedOut();
    expect(writes.last['signed_in'], false);
    expect(writes.last['dark_mode'], false);
  });

  test('never writes a null, which crashes the app on iOS', () async {
    await sync.signedOut();
    sync.start();
    await sync.updateCalories(date: now, eatenKcal: 300, goalKcal: null);
    await sync.updateWater(date: now, totalMl: 0, goalMl: null);
    await sync.updateWeight(const []);
    for (final data in writes) {
      expect(data.values, everyElement(isNotNull));
    }
  });

  test('saves today\'s water and goal, and ignores other days', () async {
    await sync.updateWaterDay(
      WaterDayData(
        date: DateTime(2026, 12, 11),
        entries: [
          for (final amount in [250, 500])
            WaterEntryData(
              id: amount,
              amountMl: amount,
              logDay: DateTime(2026, 12, 11),
              loggedAt: now,
            ),
        ],
        targetMl: 2500,
      ),
    );
    expect(writes.last['water_day'], '2026-12-11');
    expect(writes.last['water_ml'], 750);
    expect(writes.last['water_goal_ml'], 2500);

    await sync.updateWater(
      date: DateTime(2026, 12, 10),
      totalMl: 3000,
      goalMl: 2500,
    );
    expect(writes, hasLength(1));

    await sync.updateWater(date: now, totalMl: 750, goalMl: null);
    expect(writes.last['water_goal_ml'], 0);
  });

  group('weight', () {
    WeightEntryData entry(DateTime at, double kg) =>
        WeightEntryData(id: 1, userId: 7, weightKg: kg, recordedAt: at);

    test('saves the latest weight and the change over about a month', () async {
      await sync.updateWeight([
        entry(DateTime(2026, 12, 10), 81.25),
        entry(DateTime(2026, 10, 1), 85),
        entry(DateTime(2026, 11, 9), 83.4),
        entry(DateTime(2026, 11, 20), 82.6),
      ]);
      final data = writes.last;
      expect(data['weight_day'], '2026-12-10');
      expect(data['weight_kg'], 81.3);
      // From 9 Nov, the last weigh-in at least 28 days before 10 Dec.
      expect(data['weight_change_kg'], closeTo(-2.1, 0.001));
      expect(data['weight_change_days'], 31);
      expect(data['weight_recent_kg'], '85.0,83.4,82.6,81.3');
    });

    test('uses the first weigh-in when all are recent', () async {
      await sync.updateWeight([
        entry(DateTime(2026, 12, 1), 80),
        entry(DateTime(2026, 12, 8), 80.5),
      ]);
      expect(writes.last['weight_change_kg'], 0.5);
      expect(writes.last['weight_change_days'], 7);
    });

    test('has no trend with a single weigh-in, and clears with none', () async {
      await sync.updateWeight([entry(DateTime(2026, 12, 8), 80)]);
      expect(writes.last['weight_kg'], 80.0);
      expect(writes.last['weight_change_days'], 0);

      await sync.updateWeight(const []);
      expect(writes.last['weight_day'], '');
      expect(writes.last['weight_kg'], 0.0);
      expect(writes.last['weight_recent_kg'], '');
    });

    test('keeps only the most recent weigh-ins for the sparkline', () async {
      await sync.updateWeight([
        for (var day = 1; day <= 20; day++)
          entry(DateTime(2026, 11, day), 90 - day / 10),
      ]);
      final recent = (writes.last['weight_recent_kg']! as String).split(',');
      expect(recent, hasLength(WeightWidgetData.recentCount));
      expect(recent.last, '88.0');
    });
  });

  test('sign-out clears water and weight too', () async {
    await sync.updateWater(date: now, totalMl: 900, goalMl: 2000);
    await sync.updateWeight([
      WeightEntryData(
        id: 1,
        userId: 7,
        weightKg: 80,
        recordedAt: DateTime(2026, 12, 9),
      ),
    ]);
    await sync.signedOut();
    expect(writes.last['water_ml'], 0);
    expect(writes.last['water_day'], '');
    expect(writes.last['weight_kg'], 0.0);
    expect(writes.last['weight_day'], '');
  });
}
