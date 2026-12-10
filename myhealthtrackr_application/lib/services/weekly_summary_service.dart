import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';

/// The Monday that starts the week holding [day].
DateTime weekStartFor(DateTime day) {
  final date = dateOnly(day);
  return DateTime(
    date.year,
    date.month,
    date.day - (date.weekday - DateTime.monday),
  );
}

/// The week a summary opened at [now] is about: this week on a Sunday, when
/// the week is wrapping up, and otherwise the week that just ended.
DateTime defaultSummaryWeek(DateTime now) {
  final thisWeek = weekStartFor(now);
  if (now.weekday == DateTime.sunday) return thisWeek;
  return DateTime(thisWeek.year, thisWeek.month, thisWeek.day - 7);
}

/// Which way the user wants their weight to go, from their goal type.
enum WeightDirection { down, up, steady }

WeightDirection? weightDirectionFor(UserGoal? goal) => switch (goal?.goalType) {
  'Lose Weight' => WeightDirection.down,
  'Gain Weight' => WeightDirection.up,
  'Maintain Weight' => WeightDirection.steady,
  _ => null,
};

/// One Monday-to-Sunday week's numbers for the Weekly summary screen.
@immutable
class WeeklySummary {
  const WeeklySummary({
    required this.weekStart,
    required this.today,
    required this.week,
    required this.targets,
    required this.loggedDays,
    this.previousWeek,
    this.weighIns = 0,
    this.weightStartKg,
    this.weightEndKg,
    this.weightDirection,
    this.streak,
  });

  final DateTime weekStart;

  /// The date the summary was worked out on. Days after it haven't happened.
  final DateTime today;

  /// The week's logged days (Monday first), up to [today].
  final TrendBucket week;

  /// The week before, for comparison. Null when nothing was logged in it.
  final TrendBucket? previousWeek;

  final TrendTargets targets;

  /// Days with food, water or a weigh-in logged.
  final Set<DateTime> loggedDays;

  final int weighIns;

  /// The weight going into the week (the last weigh-in before it, or the
  /// week's first) and the week's last weigh-in.
  final double? weightStartKg;
  final double? weightEndKg;

  final WeightDirection? weightDirection;

  /// The user's streak as of [today]. Null when it couldn't be loaded.
  final StreakData? streak;

  DateTime get weekEnd =>
      DateTime(weekStart.year, weekStart.month, weekStart.day + 6);

  /// The 7 days of the week, Monday first.
  List<DateTime> get weekDays => [
    for (var i = 0; i < 7; i++)
      DateTime(weekStart.year, weekStart.month, weekStart.day + i),
  ];

  /// Whether the week is still going on [today].
  bool get isInProgress => !dateOnly(today).isAfter(weekEnd);

  /// Days of the week that have happened, up to 7.
  int get daysSoFar {
    if (!isInProgress) return 7;
    return dateOnly(today).difference(weekStart).inDays + 1;
  }

  int get daysLogged => loggedDays.length;

  double? get weightChangeKg {
    final start = weightStartKg;
    final end = weightEndKg;
    if (start == null || end == null) return null;
    return end - start;
  }

  /// Whether the change moved towards the goal. Null without a goal or a
  /// change, or when a maintenance goal moved by a little.
  bool? get weightOnTrack {
    final change = weightChangeKg;
    final direction = weightDirection;
    if (change == null || direction == null) return null;
    return switch (direction) {
      WeightDirection.down => change <= 0,
      WeightDirection.up => change >= 0,
      WeightDirection.steady => change.abs() <= 0.5,
    };
  }

  /// Change in average daily calories from the week before.
  double? get caloriesChangeKcal {
    final now = week.averageCaloriesKcal;
    final before = previousWeek?.averageCaloriesKcal;
    if (now == null || before == null) return null;
    return now - before;
  }

  /// Change in average daily water from the week before.
  double? get waterChangeMl {
    final now = week.averageWaterMl;
    final before = previousWeek?.averageWaterMl;
    if (now == null || before == null) return null;
    return now - before;
  }

  bool get isEmpty => daysLogged == 0;

  /// Works the summary out from two weeks of trend days (the week before and
  /// the week itself) and the user's weight history.
  factory WeeklySummary.build({
    required DateTime weekStart,
    required DateTime today,
    required TrendsData trends,
    required List<WeightEntryData> weights,
    UserGoal? goal,
    StreakData? streak,
  }) {
    final start = dateOnly(weekStart);
    final end = DateTime(start.year, start.month, start.day + 6);
    final lastDay = dateOnly(today).isBefore(end) ? dateOnly(today) : end;

    bool inWeek(DateTime day) => !day.isBefore(start) && !day.isAfter(end);

    final days = <TrendDayData>[];
    final before = <TrendDayData>[];
    for (final day in trends.days) {
      final date = dateOnly(day.date);
      if (date.isAfter(lastDay)) continue;
      if (inWeek(date)) {
        days.add(day);
      } else if (date.isBefore(start)) {
        before.add(day);
      }
    }

    final weekWeights = <WeightEntryData>[];
    WeightEntryData? lastBefore;
    final sortedWeights = [...weights]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    for (final entry in sortedWeights) {
      final date = dateOnly(entry.recordedAt.toLocal());
      if (date.isBefore(start)) {
        lastBefore = entry;
      } else if (!date.isAfter(lastDay)) {
        weekWeights.add(entry);
      }
    }

    final logged = <DateTime>{
      for (final day in days)
        if (day.foodLogged || day.waterLogged) dateOnly(day.date),
      for (final entry in weekWeights) dateOnly(entry.recordedAt.toLocal()),
    };

    double? weightStart;
    double? weightEnd;
    if (weekWeights.isNotEmpty) {
      weightEnd = weekWeights.last.weightKg;
      if (lastBefore != null) {
        weightStart = lastBefore.weightKg;
      } else if (weekWeights.length > 1) {
        weightStart = weekWeights.first.weightKg;
      }
    }

    final previous = TrendBucket(
      start: DateTime(start.year, start.month, start.day - 7),
      end: DateTime(start.year, start.month, start.day - 1),
      days: before,
    );

    return WeeklySummary(
      weekStart: start,
      today: dateOnly(today),
      week: TrendBucket(start: start, end: end, days: days),
      previousWeek: previous.hasFood || previous.hasWater ? previous : null,
      targets: trends.targets,
      loggedDays: logged,
      weighIns: weekWeights.length,
      weightStartKg: weightStart,
      weightEndKg: weightEnd,
      weightDirection: weightDirectionFor(goal),
      streak: streak,
    );
  }
}

/// Loads everything the Weekly summary screen needs in one go.
class WeeklySummaryService {
  const WeeklySummaryService({
    this.trendsService = const TrendsService(),
    this.weightService = const WeightHistoryService(),
    this.streakService = const StreakService(),
    this.goalService = const GoalService(),
  });

  final TrendsService trendsService;
  final WeightHistoryService weightService;
  final StreakService streakService;
  final GoalService goalService;

  /// The summary for the week starting [weekStart]. Trends must load; the
  /// weight, goal and streak are left out if they can't.
  Future<WeeklySummary> fetch({
    required AuthSession session,
    required DateTime weekStart,
    DateTime? now,
  }) async {
    final today = dateOnly(now ?? DateTime.now());
    final start = weekStartFor(weekStart);
    final weekEnd = DateTime(start.year, start.month, start.day + 6);
    final end = today.isBefore(weekEnd) ? today : weekEnd;

    final trendsFuture = trendsService.fetchTrendsBetween(
      session: session,
      start: DateTime(start.year, start.month, start.day - 7),
      end: end,
    );
    final weightsFuture = _orNull(
      () => weightService.fetchWeightEntries(session: session),
    );
    final goalFuture = _orNull(
      () => goalService.fetchCurrentGoal(session: session),
    );
    final streakFuture = _orNull(
      () => streakService.fetchStreak(session: session, now: now),
    );

    final trends = await trendsFuture;
    return WeeklySummary.build(
      weekStart: start,
      today: today,
      trends: trends,
      weights: await weightsFuture ?? const [],
      goal: await goalFuture,
      streak: await streakFuture,
    );
  }

  static Future<T?> _orNull<T>(Future<T> Function() load) async {
    try {
      return await load();
    } catch (error) {
      debugPrint('Weekly summary: $error');
      return null;
    }
  }
}
