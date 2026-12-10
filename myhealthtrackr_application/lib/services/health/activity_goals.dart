import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Daily targets for the Workouts, Burned and Steps bars.
@immutable
class ActivityGoals {
  const ActivityGoals({
    this.workoutMinutes = defaultWorkoutMinutes,
    this.burnedKcal = defaultBurnedKcal,
    this.steps = defaultSteps,
  });

  static const defaultWorkoutMinutes = 60;
  static const defaultBurnedKcal = 500;
  static const defaultSteps = 10000;

  static const workoutMinutesRange = (min: 5, max: 300, step: 5);
  static const burnedKcalRange = (min: 50, max: 3000, step: 50);
  static const stepsRange = (min: 1000, max: 50000, step: 500);

  final int workoutMinutes;
  final int burnedKcal;
  final int steps;

  bool get isDefault => this == const ActivityGoals();

  ActivityGoals copyWith({int? workoutMinutes, int? burnedKcal, int? steps}) {
    return ActivityGoals(
      workoutMinutes: workoutMinutes ?? this.workoutMinutes,
      burnedKcal: burnedKcal ?? this.burnedKcal,
      steps: steps ?? this.steps,
    );
  }

  Map<String, dynamic> toJson() => {
    'workout_minutes': workoutMinutes,
    'burned_kcal': burnedKcal,
    'steps': steps,
  };

  factory ActivityGoals.fromJson(Map<String, dynamic> json) {
    int read(String key, int fallback, ({int min, int max, int step}) range) {
      final value = (json[key] as num?)?.round();
      if (value == null) return fallback;
      return value.clamp(range.min, range.max);
    }

    return ActivityGoals(
      workoutMinutes: read(
        'workout_minutes',
        defaultWorkoutMinutes,
        workoutMinutesRange,
      ),
      burnedKcal: read('burned_kcal', defaultBurnedKcal, burnedKcalRange),
      steps: read('steps', defaultSteps, stepsRange),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ActivityGoals &&
      other.workoutMinutes == workoutMinutes &&
      other.burnedKcal == burnedKcal &&
      other.steps == steps;

  @override
  int get hashCode => Object.hash(workoutMinutes, burnedKcal, steps);
}

/// Keeps the user's [ActivityGoals] on this device.
class ActivityGoalsService extends ChangeNotifier {
  /// The app-wide instance. Tests can replace it.
  static ActivityGoalsService instance = ActivityGoalsService();

  static const _prefsKey = 'activity_goals.v1';

  ActivityGoals _goals = const ActivityGoals();
  Future<void>? _loading;

  ActivityGoals get goals => _goals;

  /// Loads saved goals once. Safe to call repeatedly.
  Future<void> initialize() => _loading ??= _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return;
    try {
      final loaded = ActivityGoals.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      if (loaded != _goals) {
        _goals = loaded;
        notifyListeners();
      }
    } catch (_) {
      // A damaged setting just means the default goals.
    }
  }

  Future<void> update(ActivityGoals goals) async {
    await initialize();
    if (goals == _goals) return;
    _goals = goals;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(goals.toJson()));
  }
}
