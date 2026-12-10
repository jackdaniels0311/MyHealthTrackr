import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';

/// How many days a chart point covers.
enum TrendBucketSize { day, week, month }

/// The periods the Trends screen offers, each ending today.
enum TrendRange {
  week('7 days', 7, TrendBucketSize.day),
  month('Month', 30, TrendBucketSize.day),
  threeMonths('3 months', 91, TrendBucketSize.week),
  sixMonths('6 months', 182, TrendBucketSize.week),
  year('Year', 365, TrendBucketSize.month);

  const TrendRange(this.label, this.days, this.bucketSize);

  final String label;
  final int days;

  /// Daily points for short ranges; weekly or monthly averages for long ones
  /// so the charts stay readable.
  final TrendBucketSize bucketSize;

  /// The first day of the range ending on [today].
  DateTime startFor(DateTime today) {
    final end = dateOnly(today);
    return DateTime(end.year, end.month, end.day - (days - 1));
  }
}

DateTime dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

class TrendTargets {
  const TrendTargets({
    this.caloriesKcal,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.waterMl,
  });

  final double? caloriesKcal;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final int? waterMl;

  factory TrendTargets.fromApi(Map<String, dynamic>? json) {
    if (json == null) return const TrendTargets();
    return TrendTargets(
      caloriesKcal: _readDouble(json['calories_kcal']),
      proteinG: _readDouble(json['protein_g']),
      carbsG: _readDouble(json['carbs_g']),
      fatG: _readDouble(json['fat_g']),
      waterMl: _readDouble(json['water_ml'])?.round(),
    );
  }
}

class TrendDayData {
  const TrendDayData({
    required this.date,
    required this.foodLogged,
    this.caloriesKcal = 0,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
    this.waterMl = 0,
    this.calorieGoalHit = false,
    this.proteinGoalHit = false,
    this.waterGoalHit = false,
  });

  final DateTime date;
  final bool foodLogged;
  final double caloriesKcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final int waterMl;
  final bool calorieGoalHit;
  final bool proteinGoalHit;
  final bool waterGoalHit;

  bool get waterLogged => waterMl > 0;

  factory TrendDayData.fromApi(Map<String, dynamic> json) {
    final date = _readDate(json['log_day']);
    if (date == null) {
      throw const ApiFailure('The server returned a trend day without a date.');
    }
    return TrendDayData(
      date: date,
      foodLogged: json['food_logged'] == true,
      caloriesKcal: _readDouble(json['calories_kcal']) ?? 0,
      proteinG: _readDouble(json['protein_g']) ?? 0,
      carbsG: _readDouble(json['carbs_g']) ?? 0,
      fatG: _readDouble(json['fat_g']) ?? 0,
      waterMl: _readDouble(json['water_ml'])?.round() ?? 0,
      calorieGoalHit: json['calorie_goal_hit'] == true,
      proteinGoalHit: json['protein_goal_hit'] == true,
      waterGoalHit: json['water_goal_hit'] == true,
    );
  }
}

class TrendSummary {
  const TrendSummary({
    required this.totalDays,
    required this.daysFoodLogged,
    required this.daysWaterLogged,
    this.averageCaloriesKcal,
    this.averageProteinG,
    this.averageCarbsG,
    this.averageFatG,
    this.averageWaterMl,
    this.daysCalorieGoalHit = 0,
    this.daysProteinGoalHit = 0,
    this.daysWaterGoalHit = 0,
  });

  final int totalDays;
  final int daysFoodLogged;
  final int daysWaterLogged;
  final double? averageCaloriesKcal;
  final double? averageProteinG;
  final double? averageCarbsG;
  final double? averageFatG;
  final double? averageWaterMl;
  final int daysCalorieGoalHit;
  final int daysProteinGoalHit;
  final int daysWaterGoalHit;

  factory TrendSummary.fromApi(Map<String, dynamic>? json) {
    if (json == null) {
      throw const ApiFailure('The server returned trends without a summary.');
    }
    return TrendSummary(
      totalDays: _readDouble(json['total_days'])?.round() ?? 0,
      daysFoodLogged: _readDouble(json['days_food_logged'])?.round() ?? 0,
      daysWaterLogged: _readDouble(json['days_water_logged'])?.round() ?? 0,
      averageCaloriesKcal: _readDouble(json['average_calories_kcal']),
      averageProteinG: _readDouble(json['average_protein_g']),
      averageCarbsG: _readDouble(json['average_carbs_g']),
      averageFatG: _readDouble(json['average_fat_g']),
      averageWaterMl: _readDouble(json['average_water_ml']),
      daysCalorieGoalHit:
          _readDouble(json['days_calorie_goal_hit'])?.round() ?? 0,
      daysProteinGoalHit:
          _readDouble(json['days_protein_goal_hit'])?.round() ?? 0,
      daysWaterGoalHit: _readDouble(json['days_water_goal_hit'])?.round() ?? 0,
    );
  }
}

class TrendsData {
  const TrendsData({
    required this.startDay,
    required this.endDay,
    required this.targets,
    required this.summary,
    required this.days,
    this.calorieTolerance = 0.1,
  });

  final DateTime startDay;
  final DateTime endDay;
  final TrendTargets targets;
  final TrendSummary summary;
  final List<TrendDayData> days;

  /// Calories count as on target within this fraction either side.
  final double calorieTolerance;

  factory TrendsData.fromApi(Map<String, dynamic> json) {
    final startDay = _readDate(json['start_day']);
    final endDay = _readDate(json['end_day']);
    if (startDay == null || endDay == null) {
      throw const ApiFailure(
        'The server returned trends without a date range.',
      );
    }
    final daysJson = json['days'];
    final days = daysJson is List
        ? daysJson
              .whereType<Map<String, dynamic>>()
              .map(TrendDayData.fromApi)
              .toList(growable: false)
        : const <TrendDayData>[];
    return TrendsData(
      startDay: startDay,
      endDay: endDay,
      targets: TrendTargets.fromApi(json['targets'] as Map<String, dynamic>?),
      summary: TrendSummary.fromApi(json['summary'] as Map<String, dynamic>?),
      days: days,
      calorieTolerance: _readDouble(json['calorie_tolerance']) ?? 0.1,
    );
  }
}

/// Averages over a run of days: one chart point or one weekly-average row.
///
/// Food averages count only days with food logged, and water only days with
/// water logged, so a forgotten day doesn't look like a day of fasting.
class TrendBucket {
  TrendBucket({required this.start, required this.end, required this.days});

  final DateTime start;
  final DateTime end;
  final List<TrendDayData> days;

  late final List<TrendDayData> _foodDays = days
      .where((day) => day.foodLogged)
      .toList(growable: false);
  late final List<TrendDayData> _waterDays = days
      .where((day) => day.waterLogged)
      .toList(growable: false);

  int get daysFoodLogged => _foodDays.length;
  int get daysWaterLogged => _waterDays.length;
  bool get hasFood => _foodDays.isNotEmpty;
  bool get hasWater => _waterDays.isNotEmpty;

  double? get averageCaloriesKcal =>
      _average(_foodDays.map((day) => day.caloriesKcal));
  double? get averageProteinG => _average(_foodDays.map((day) => day.proteinG));
  double? get averageCarbsG => _average(_foodDays.map((day) => day.carbsG));
  double? get averageFatG => _average(_foodDays.map((day) => day.fatG));
  double? get averageWaterMl =>
      _average(_waterDays.map((day) => day.waterMl.toDouble()));

  int get daysCalorieGoalHit => days.where((day) => day.calorieGoalHit).length;
  int get daysProteinGoalHit => days.where((day) => day.proteinGoalHit).length;
  int get daysWaterGoalHit => days.where((day) => day.waterGoalHit).length;
}

/// Groups [days] (oldest first) into buckets of [size]. Weeks start on
/// Monday and months on the 1st, so the first and last buckets can be
/// partial.
List<TrendBucket> bucketTrendDays(
  List<TrendDayData> days,
  TrendBucketSize size,
) {
  final buckets = <TrendBucket>[];
  DateTime? currentKey;
  var current = <TrendDayData>[];

  void close() {
    if (current.isEmpty) return;
    buckets.add(
      TrendBucket(
        start: current.first.date,
        end: current.last.date,
        days: current,
      ),
    );
    current = <TrendDayData>[];
  }

  for (final day in days) {
    final key = _bucketKey(day.date, size);
    if (currentKey != null && key != currentKey) close();
    currentKey = key;
    current.add(day);
  }
  close();
  return buckets;
}

DateTime _bucketKey(DateTime date, TrendBucketSize size) {
  final day = dateOnly(date);
  return switch (size) {
    TrendBucketSize.day => day,
    TrendBucketSize.week => DateTime(
      day.year,
      day.month,
      day.day - (day.weekday - DateTime.monday),
    ),
    TrendBucketSize.month => DateTime(day.year, day.month),
  };
}

class TrendsService {
  const TrendsService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  final ApiClient _apiClient;

  Future<TrendsData> fetchTrends({
    required AuthSession session,
    required TrendRange range,
    DateTime? today,
  }) async {
    final end = dateOnly(today ?? DateTime.now());
    return fetchTrendsBetween(
      session: session,
      start: range.startFor(end),
      end: end,
    );
  }

  /// Trends for the days from [start] to [end], both included.
  Future<TrendsData> fetchTrendsBetween({
    required AuthSession session,
    required DateTime start,
    required DateTime end,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    final json = await _apiClient.getJson(
      AppConfig.userTrendsUri(
        userId,
        startDay: formatDay(dateOnly(start)),
        endDay: formatDay(dateOnly(end)),
      ),
      session: session,
    );
    if (json == null) {
      throw const ApiFailure('The server returned empty trends.');
    }
    return TrendsData.fromApi(json);
  }

  static String formatDay(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  Future<int> _fetchCurrentUserId({required AuthSession session}) async {
    final userJson = await _apiClient.getJson(
      AppConfig.userMeUri(),
      session: session,
    );
    final userId = _readDouble(userJson?['id'])?.round();
    if (userId == null || userId <= 0) {
      throw const ApiFailure('The server returned an invalid user id.');
    }
    return userId;
  }
}

double? _average(Iterable<double> values) {
  var count = 0;
  var total = 0.0;
  for (final value in values) {
    count++;
    total += value;
  }
  return count == 0 ? null : total / count;
}

double? _readDouble(Object? value) {
  return switch (value) {
    num number => number.toDouble(),
    String text => double.tryParse(text),
    _ => null,
  };
}

/// Parses "2026-12-09" as a local calendar date.
DateTime? _readDate(Object? value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  return parsed == null
      ? null
      : DateTime(parsed.year, parsed.month, parsed.day);
}
