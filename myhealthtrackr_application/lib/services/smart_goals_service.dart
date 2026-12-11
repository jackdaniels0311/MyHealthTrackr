import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';

/// Where smart goals are up to.
enum SmartGoalsState {
  /// The user turned smart goals off.
  off,

  /// The health profile isn't complete enough to work out targets.
  needsProfile,

  /// Waiting for enough weigh-ins and logged days.
  collecting,

  /// Checking the target once a week.
  active;

  static SmartGoalsState fromApi(Object? value) => switch (value) {
    'off' => off,
    'needs_profile' => needsProfile,
    'active' => active,
    _ => collecting,
  };
}

/// One weekly smart-goals check.
@immutable
class GoalAdjustmentRecord {
  const GoalAdjustmentRecord({
    required this.id,
    required this.createdAt,
    required this.outcome,
    required this.previousCaloriesKcal,
    required this.newCaloriesKcal,
    required this.weeklyWeightChangeKg,
    required this.plannedWeeklyChangeKg,
    required this.averageIntakeKcal,
    required this.loggedDays,
  });

  final int id;
  final DateTime createdAt;

  /// "adjusted", "on_track" or "reset".
  final String outcome;
  final double previousCaloriesKcal;
  final double newCaloriesKcal;
  final double weeklyWeightChangeKg;
  final double plannedWeeklyChangeKg;
  final double averageIntakeKcal;
  final int loggedDays;

  double get changeKcal => newCaloriesKcal - previousCaloriesKcal;

  factory GoalAdjustmentRecord.fromApi(Map<String, dynamic> json) =>
      GoalAdjustmentRecord(
        id: _int(json['goal_adjustment_id']),
        createdAt:
            DateTime.tryParse(
              json['created_at']?.toString() ?? '',
            )?.toLocal() ??
            DateTime.now(),
        outcome: json['outcome']?.toString() ?? 'on_track',
        previousCaloriesKcal: _double(json['previous_calories_kcal']),
        newCaloriesKcal: _double(json['new_calories_kcal']),
        weeklyWeightChangeKg: _double(json['weekly_weight_change_kg']),
        plannedWeeklyChangeKg: _double(json['planned_weekly_change_kg']),
        averageIntakeKcal: _double(json['average_intake_kcal']),
        loggedDays: _int(json['logged_days']),
      );

  /// "Lowered by 150 kcal", "No change needed" or "Reset to the standard
  /// target".
  String get title {
    if (outcome == 'reset') return 'Reset to the standard target';
    final change = changeKcal.round();
    if (outcome != 'adjusted' || change == 0) return 'No change needed';
    return change < 0 ? 'Lowered by ${-change} kcal' : 'Raised by $change kcal';
  }

  /// What the check saw, in a sentence.
  String get detail {
    if (outcome == 'reset') {
      return 'Your target went back to ${formatKcal(newCaloriesKcal)} kcal.';
    }
    final actual = formatWeeklyChange(weeklyWeightChangeKg);
    final planned = formatWeeklyChange(plannedWeeklyChangeKg);
    return 'You averaged ${formatKcal(averageIntakeKcal)} kcal a day and '
        'your weight changed $actual a week (plan: $planned). '
        'New target ${formatKcal(newCaloriesKcal)} kcal.';
  }
}

/// Whether smart goals are on, what they still need, and what they changed.
@immutable
class SmartGoals {
  const SmartGoals({
    required this.enabled,
    required this.state,
    required this.correctionKcal,
    this.lastCheckedAt,
    this.nextCheckAt,
    this.weighInDaysNeeded = 0,
    this.trackingDaysNeeded = 0,
    this.loggedDaysNeeded = 0,
    this.history = const [],
  });

  final bool enabled;
  final SmartGoalsState state;

  /// How far the target is from the standard formula, in kcal a day.
  final double correctionKcal;
  final DateTime? lastCheckedAt;
  final DateTime? nextCheckAt;
  final int weighInDaysNeeded;
  final int trackingDaysNeeded;
  final int loggedDaysNeeded;

  /// Newest first.
  final List<GoalAdjustmentRecord> history;

  bool get hasCorrection => correctionKcal.round() != 0;

  factory SmartGoals.fromApi(Map<String, dynamic> json) => SmartGoals(
    enabled: json['enabled'] != false,
    state: SmartGoalsState.fromApi(json['state']),
    correctionKcal: _double(json['correction_kcal']),
    lastCheckedAt: DateTime.tryParse(
      json['last_checked_at']?.toString() ?? '',
    )?.toLocal(),
    nextCheckAt: DateTime.tryParse(
      json['next_check_at']?.toString() ?? '',
    )?.toLocal(),
    weighInDaysNeeded: _int(json['weigh_in_days_needed']),
    trackingDaysNeeded: _int(json['tracking_days_needed']),
    loggedDaysNeeded: _int(json['logged_days_needed']),
    history: [
      for (final row in (json['history'] as List? ?? const []))
        if (row is Map<String, dynamic>) GoalAdjustmentRecord.fromApi(row),
    ],
  );

  /// One or two sentences on where smart goals are up to.
  String get statusText {
    switch (state) {
      case SmartGoalsState.off:
        return 'Off. Your calorie target comes from the standard formula only.';
      case SmartGoalsState.needsProfile:
        return 'Complete your health profile to use smart adjustments.';
      case SmartGoalsState.collecting:
        final needs = [
          if (weighInDaysNeeded > 0)
            'weigh in on ${_moreDays(weighInDaysNeeded)}',
          if (trackingDaysNeeded > 0)
            'keep weighing in for ${_moreDays(trackingDaysNeeded)}',
          if (loggedDaysNeeded > 0)
            'log your food on ${_moreDays(loggedDaysNeeded)}',
        ];
        if (needs.isEmpty) {
          return 'Your first check runs the next time your targets load.';
        }
        return 'Getting to know you. To check your target, '
            '${_joinWithAnd(needs)}.';
      case SmartGoalsState.active:
        final change = correctionKcal.round();
        final where = change == 0
            ? 'Your target matches the standard formula.'
            : 'Your target is ${change.abs()} kcal '
                  '${change < 0 ? 'lower' : 'higher'} than the standard '
                  'formula, based on how your weight has really changed.';
        return '$where It\'s checked once a week.';
    }
  }

  static String _moreDays(int count) =>
      count == 1 ? '1 more day' : '$count more days';
}

class SmartGoalsService {
  const SmartGoalsService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  final ApiClient _apiClient;

  Future<SmartGoals> fetch({required AuthSession session}) async {
    final json = await _apiClient.getJson(
      AppConfig.userSmartGoalsUri(_userId(session)),
      session: session,
    );
    return _parse(json);
  }

  Future<SmartGoals> setEnabled({
    required AuthSession session,
    required bool enabled,
  }) async {
    final json = await _apiClient.putJson(
      AppConfig.userSmartGoalsUri(_userId(session)),
      session: session,
      body: {'enabled': enabled},
    );
    return _parse(json);
  }

  Future<SmartGoals> reset({required AuthSession session}) async {
    final json = await _apiClient.postJson(
      AppConfig.userSmartGoalsResetUri(_userId(session)),
      session: session,
    );
    return _parse(json);
  }

  static int _userId(AuthSession session) {
    final userId = session.userId;
    if (userId == null || userId <= 0) {
      throw const ApiFailure(
        'The current session does not contain a valid user id.',
      );
    }
    return userId;
  }

  static SmartGoals _parse(Map<String, dynamic>? json) {
    if (json == null) {
      throw const ApiFailure('The server returned an empty smart goals reply.');
    }
    return SmartGoals.fromApi(json);
  }
}

/// "2,609".
String formatKcal(double value) {
  final digits = value.round().abs().toString();
  final buffer = StringBuffer(value.round() < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// "-0.4 kg", "+0.2 kg" or "0 kg".
String formatWeeklyChange(double kg) {
  final rounded = (kg * 10).round() / 10;
  if (rounded == 0) return '0 kg';
  final sign = rounded > 0 ? '+' : '-';
  return '$sign${rounded.abs().toStringAsFixed(1)} kg';
}

String _joinWithAnd(List<String> parts) {
  if (parts.length == 1) return parts.single;
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
}

int _int(Object? value) => switch (value) {
  int number => number,
  num number => number.round(),
  String text => int.tryParse(text) ?? 0,
  _ => 0,
};

double _double(Object? value) => switch (value) {
  num number => number.toDouble(),
  String text => double.tryParse(text) ?? 0,
  _ => 0,
};
