import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';

/// The latest weight and how it has moved, for the weight widget.
@immutable
class WeightWidgetData {
  const WeightWidgetData({
    required this.day,
    required this.latestKg,
    required this.changeKg,
    required this.changeDays,
    required this.recentKg,
  });

  /// How far back the trend looks: the change is measured from the last
  /// weigh-in at least this many days before the latest one.
  static const trendDays = 28;

  /// How many recent weigh-ins the widget's sparkline shows.
  static const recentCount = 12;

  /// Null when there are no weigh-ins.
  static WeightWidgetData? fromEntries(List<WeightEntryData> entries) {
    if (entries.isEmpty) return null;
    final sorted = List<WeightEntryData>.of(entries)
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final latest = sorted.last;
    final cutoff = latest.recordedAt.subtract(const Duration(days: trendDays));
    // The last weigh-in from before the window, or the first one there is.
    final reference = sorted.lastWhere(
      (entry) => !entry.recordedAt.isAfter(cutoff),
      orElse: () => sorted.first,
    );
    final hasTrend = !identical(reference, latest) && sorted.length > 1;
    final recent = sorted.length > recentCount
        ? sorted.sublist(sorted.length - recentCount)
        : sorted;
    return WeightWidgetData(
      day: HomeWidgetSync.dayKey(latest.recordedAt.toLocal()),
      latestKg: _round1(latest.weightKg),
      // From the rounded weights, so the change adds up with what's shown.
      changeKg: hasTrend
          ? _round1(_round1(latest.weightKg) - _round1(reference.weightKg))
          : 0,
      changeDays: hasTrend
          ? latest.recordedAt.difference(reference.recordedAt).inDays
          : 0,
      recentKg: [for (final entry in recent) _round1(entry.weightKg)],
    );
  }

  static double _round1(double value) => (value * 10).round() / 10;

  /// yyyy-MM-dd of the latest weigh-in.
  final String day;
  final double latestKg;

  /// Latest minus the reference weigh-in. 0 with [changeDays] 0 when there
  /// is only one weigh-in.
  final double changeKg;
  final int changeDays;

  /// Up to [recentCount] weights, oldest first.
  final List<double> recentKg;

  @override
  bool operator ==(Object other) =>
      other is WeightWidgetData &&
      other.day == day &&
      other.latestKg == latestKg &&
      other.changeKg == changeKg &&
      other.changeDays == changeDays &&
      listEquals(other.recentKg, recentKg);

  @override
  int get hashCode => Object.hash(
    day,
    latestKg,
    changeKg,
    changeDays,
    Object.hashAll(recentKg),
  );
}

/// What the home screen and Lock Screen widgets show.
@immutable
class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.day,
    required this.eatenKcal,
    required this.goalKcal,
    required this.streakDays,
    required this.signedIn,
    this.waterDay,
    this.waterMl = 0,
    this.waterGoalMl,
    this.weight,
    this.darkMode = true,
    this.accentArgb = _defaultAccent,
  });

  static const _defaultAccent = 0xFFDB5A2C;

  static const signedOut = HomeWidgetSnapshot(
    day: null,
    eatenKcal: 0,
    goalKcal: null,
    streakDays: 0,
    signedIn: false,
  );

  /// The day [eatenKcal] is for, as yyyy-MM-dd. The widget shows the whole
  /// goal left once this day has passed, so it never shows yesterday's
  /// total in the morning.
  final String? day;
  final int eatenKcal;
  final int? goalKcal;
  final int streakDays;
  final bool signedIn;

  /// The day [waterMl] is for, as yyyy-MM-dd, like [day].
  final String? waterDay;
  final int waterMl;
  final int? waterGoalMl;

  /// Null when there are no weigh-ins.
  final WeightWidgetData? weight;

  /// The app's appearance, so the widget matches it.
  final bool darkMode;
  final int accentArgb;

  int? get leftKcal => goalKcal == null ? null : goalKcal! - eatenKcal;

  HomeWidgetSnapshot copyWith({
    String? day,
    int? eatenKcal,
    int? goalKcal,
    bool clearGoal = false,
    int? streakDays,
    bool? signedIn,
    String? waterDay,
    int? waterMl,
    int? waterGoalMl,
    bool clearWaterGoal = false,
    WeightWidgetData? weight,
    bool clearWeight = false,
    bool? darkMode,
    int? accentArgb,
  }) => HomeWidgetSnapshot(
    day: day ?? this.day,
    eatenKcal: eatenKcal ?? this.eatenKcal,
    goalKcal: clearGoal ? null : (goalKcal ?? this.goalKcal),
    streakDays: streakDays ?? this.streakDays,
    signedIn: signedIn ?? this.signedIn,
    waterDay: waterDay ?? this.waterDay,
    waterMl: waterMl ?? this.waterMl,
    waterGoalMl: clearWaterGoal ? null : (waterGoalMl ?? this.waterGoalMl),
    weight: clearWeight ? null : (weight ?? this.weight),
    darkMode: darkMode ?? this.darkMode,
    accentArgb: accentArgb ?? this.accentArgb,
  );

  /// Keys and values as the Swift widget reads them from the shared
  /// app group. Never null: home_widget hands a null to iOS as NSNull,
  /// which UserDefaults rejects by aborting the app. A missing day is
  /// written as '' and a missing goal or weight as 0, which the widgets
  /// read as none.
  Map<String, Object> toWidgetData() => {
    'signed_in': signedIn,
    'day': day ?? '',
    'eaten_kcal': eatenKcal,
    'goal_kcal': goalKcal ?? 0,
    'streak_days': streakDays,
    'water_day': waterDay ?? '',
    'water_ml': waterMl,
    'water_goal_ml': waterGoalMl ?? 0,
    'weight_day': weight?.day ?? '',
    'weight_kg': weight?.latestKg ?? 0.0,
    'weight_change_kg': weight?.changeKg ?? 0.0,
    'weight_change_days': weight?.changeDays ?? 0,
    // A list would need a plist array; a plain string is simplest to share.
    'weight_recent_kg': weight?.recentKg.join(',') ?? '',
    'dark_mode': darkMode,
    'accent_argb': accentArgb,
  };

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetSnapshot &&
      other.day == day &&
      other.eatenKcal == eatenKcal &&
      other.goalKcal == goalKcal &&
      other.streakDays == streakDays &&
      other.signedIn == signedIn &&
      other.waterDay == waterDay &&
      other.waterMl == waterMl &&
      other.waterGoalMl == waterGoalMl &&
      other.weight == weight &&
      other.darkMode == darkMode &&
      other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(
    day,
    eatenKcal,
    goalKcal,
    streakDays,
    signedIn,
    waterDay,
    waterMl,
    waterGoalMl,
    weight,
    darkMode,
    accentArgb,
  );
}

/// Writes the numbers behind the iPhone widgets: calories left today and
/// the logging streak, today's water, and the latest weight. Home and the
/// Diary call [updateCalories] and [updateWater] after loading today, Home
/// and Weight history call [updateWeight], and the streak follows
/// [StreakStore].
class HomeWidgetSync {
  HomeWidgetSync({
    Future<void> Function(Map<String, Object> data)? write,
    DateTime Function()? clock,
  }) : _write = write ?? _writeToWidget,
       _clock = clock ?? DateTime.now;

  static HomeWidgetSync instance = HomeWidgetSync();

  /// Shared with the widget extension. Must match both entitlements files.
  static const appGroupId = 'group.com.jackdaniels.MyHealthTrackr';

  /// Each widget's `kind` in ios/CaloriesWidget. All of them read the same
  /// data, so all are reloaded when it changes.
  static const iOSWidgetNames = [
    'CaloriesWidget',
    'WaterWidget',
    'WeightWidget',
  ];

  final Future<void> Function(Map<String, Object> data) _write;
  final DateTime Function() _clock;

  HomeWidgetSnapshot _snapshot = HomeWidgetSnapshot.signedOut;
  HomeWidgetSnapshot? _written;
  bool _listening = false;

  HomeWidgetSnapshot get snapshot => _snapshot;

  /// Starts following the streak. Safe to call more than once.
  void start() {
    if (_listening) return;
    _listening = true;
    StreakStore.instance.addListener(_onStreak);
    ThemeController.instance.addListener(_onTheme);
    _onStreak();
    _onTheme();
  }

  void _onTheme() {
    final theme = ThemeController.instance;
    _update(
      _snapshot.copyWith(
        darkMode: theme.isDark,
        accentArgb: theme.accent.colour.toARGB32(),
      ),
    );
  }

  void _onStreak() {
    final streak = StreakStore.instance.value;
    if (streak == null) return;
    _update(_snapshot.copyWith(streakDays: streak.currentDays));
  }

  /// Today's eaten calories and goal. Ignored for any other day, so
  /// browsing the Diary doesn't change the widget.
  Future<void> updateCalories({
    required DateTime date,
    required double eatenKcal,
    required double? goalKcal,
  }) {
    if (!_isToday(date)) return Future.value();
    return _update(
      _snapshot.copyWith(
        signedIn: true,
        day: dayKey(date),
        eatenKcal: eatenKcal.round(),
        goalKcal: goalKcal?.round(),
        clearGoal: goalKcal == null,
      ),
    );
  }

  /// Today's water and goal. Ignored for any other day, like
  /// [updateCalories].
  Future<void> updateWater({
    required DateTime date,
    required int totalMl,
    required int? goalMl,
  }) {
    if (!_isToday(date)) return Future.value();
    final goal = goalMl != null && goalMl > 0 ? goalMl : null;
    return _update(
      _snapshot.copyWith(
        signedIn: true,
        waterDay: dayKey(date),
        waterMl: totalMl < 0 ? 0 : totalMl,
        waterGoalMl: goal,
        clearWaterGoal: goal == null,
      ),
    );
  }

  /// [updateWater] from a loaded or changed day of water.
  Future<void> updateWaterDay(WaterDayData day) =>
      updateWater(date: day.date, totalMl: day.totalMl, goalMl: day.targetMl);

  /// The weigh-ins, in any order. An empty list clears the weight widget.
  Future<void> updateWeight(List<WeightEntryData> entries) {
    final weight = WeightWidgetData.fromEntries(entries);
    return _update(
      _snapshot.copyWith(
        signedIn: true,
        weight: weight,
        clearWeight: weight == null,
      ),
    );
  }

  bool _isToday(DateTime date) {
    final today = _clock();
    return date.year == today.year &&
        date.month == today.month &&
        date.day == today.day;
  }

  /// Blanks the widget so it doesn't show the last account's numbers.
  Future<void> signedOut() => _update(
    HomeWidgetSnapshot.signedOut.copyWith(
      darkMode: _snapshot.darkMode,
      accentArgb: _snapshot.accentArgb,
    ),
  );

  Future<void> _update(HomeWidgetSnapshot next) async {
    _snapshot = next;
    if (next == _written) return;
    _written = next;
    try {
      await _write(next.toWidgetData());
    } catch (_) {
      // The widget is a convenience: the app works the same without it.
    }
  }

  static String dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static Future<void> _writeToWidget(Map<String, Object> data) async {
    // Only the iPhone has the widgets so far.
    if (kIsWeb || !Platform.isIOS) return;
    await HomeWidget.setAppGroupId(appGroupId);
    for (final entry in data.entries) {
      await HomeWidget.saveWidgetData<Object>(entry.key, entry.value);
    }
    for (final name in iOSWidgetNames) {
      await HomeWidget.updateWidget(iOSName: name);
    }
  }
}
