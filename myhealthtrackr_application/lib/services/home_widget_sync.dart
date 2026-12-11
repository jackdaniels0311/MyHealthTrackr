import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';

/// What the home screen widget shows.
@immutable
class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.day,
    required this.eatenKcal,
    required this.goalKcal,
    required this.streakDays,
    required this.signedIn,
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
    bool? darkMode,
    int? accentArgb,
  }) => HomeWidgetSnapshot(
    day: day ?? this.day,
    eatenKcal: eatenKcal ?? this.eatenKcal,
    goalKcal: clearGoal ? null : (goalKcal ?? this.goalKcal),
    streakDays: streakDays ?? this.streakDays,
    signedIn: signedIn ?? this.signedIn,
    darkMode: darkMode ?? this.darkMode,
    accentArgb: accentArgb ?? this.accentArgb,
  );

  /// Keys and values as the Swift widget reads them from the shared
  /// app group. Never null: home_widget hands a null to iOS as NSNull,
  /// which UserDefaults rejects by aborting the app. A missing day is
  /// written as '' and a missing goal as 0, which the widget reads as none.
  Map<String, Object> toWidgetData() => {
    'signed_in': signedIn,
    'day': day ?? '',
    'eaten_kcal': eatenKcal,
    'goal_kcal': goalKcal ?? 0,
    'streak_days': streakDays,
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
      other.darkMode == darkMode &&
      other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(
    day,
    eatenKcal,
    goalKcal,
    streakDays,
    signedIn,
    darkMode,
    accentArgb,
  );
}

/// Writes the numbers behind the iPhone home screen widget: calories left
/// today and the logging streak. Home and the Diary call [updateCalories]
/// after loading today, and the streak follows [StreakStore].
class HomeWidgetSync {
  HomeWidgetSync({
    Future<void> Function(Map<String, Object> data)? write,
    DateTime Function()? clock,
  }) : _write = write ?? _writeToWidget,
       _clock = clock ?? DateTime.now;

  static HomeWidgetSync instance = HomeWidgetSync();

  /// Shared with the widget extension. Must match both entitlements files.
  static const appGroupId = 'group.com.jackdaniels.MyHealthTrackr';

  /// The widget's `kind` in CaloriesWidget.swift.
  static const iOSWidgetName = 'CaloriesWidget';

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
    final today = _clock();
    if (date.year != today.year ||
        date.month != today.month ||
        date.day != today.day) {
      return Future.value();
    }
    return _update(
      _snapshot.copyWith(
        signedIn: true,
        day: _dayKey(date),
        eatenKcal: eatenKcal.round(),
        goalKcal: goalKcal?.round(),
        clearGoal: goalKcal == null,
      ),
    );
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

  static String _dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static Future<void> _writeToWidget(Map<String, Object> data) async {
    // Only the iPhone has the widget so far.
    if (kIsWeb || !Platform.isIOS) return;
    await HomeWidget.setAppGroupId(appGroupId);
    for (final entry in data.entries) {
      await HomeWidget.saveWidgetData<Object>(entry.key, entry.value);
    }
    await HomeWidget.updateWidget(iOSName: iOSWidgetName);
  }
}
