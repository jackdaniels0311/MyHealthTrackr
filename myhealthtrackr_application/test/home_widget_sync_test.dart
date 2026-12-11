import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/home_widget_sync.dart';
import 'package:myhealthtrackr/services/streak_service.dart';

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

  test('never writes a null, which crashes the app on iOS', () async {
    await sync.signedOut();
    sync.start();
    await sync.updateCalories(date: now, eatenKcal: 300, goalKcal: null);
    for (final data in writes) {
      expect(data.values, everyElement(isNotNull));
    }
  });
}
