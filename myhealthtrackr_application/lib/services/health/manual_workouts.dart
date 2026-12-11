import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Workouts logged by hand, for exercise Apple Health or Health Connect
/// didn't record: a gym session without a watch, a game of football, a
/// class. Their calories count towards Burned on Home and the Activity page.
///
/// Kept on this device, like the activity goals.
class ManualWorkoutsService extends ChangeNotifier {
  ManualWorkoutsService({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// The app-wide instance. Tests can replace it.
  static ManualWorkoutsService instance = ManualWorkoutsService();

  static const _prefsKey = 'manual_workouts.v1';

  /// Workouts older than this are dropped, to match the Activity page's
  /// longest range.
  static const keepFor = Duration(days: 400);

  /// Used for the calorie estimate until Home has loaded a real weight.
  static const defaultBodyWeightKg = 70.0;

  static const durationRange = (min: 5, max: 300, step: 5);

  final DateTime Function() _clock;
  List<HealthWorkout> _workouts = const [];
  double? _bodyWeightKg;
  Future<void>? _loading;
  int _saved = 0;

  /// Every logged workout, oldest first.
  List<HealthWorkout> get workouts => _workouts;

  /// The user's latest weight, for the calorie estimate.
  double? get bodyWeightKg => _bodyWeightKg;

  Future<void> initialize() => _loading ??= _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      _bodyWeightKg = (json['body_weight_kg'] as num?)?.toDouble();
      final loaded = <HealthWorkout>[];
      for (final item in json['workouts'] as List? ?? const []) {
        final workout = _fromJson(item);
        if (workout != null) loaded.add(workout);
      }
      _workouts = _sorted(loaded);
      notifyListeners();
    } catch (_) {
      // A damaged list just means starting again with none.
    }
  }

  /// Logged workouts that started between [from] and [to].
  List<HealthWorkout> between(DateTime from, DateTime to) => [
    for (final workout in _workouts)
      if (!workout.start.isBefore(from) && workout.start.isBefore(to)) workout,
  ];

  /// Logged workouts on the day of [day], local time.
  List<HealthWorkout> onDay(DateTime day) {
    final midnight = DateTime(day.year, day.month, day.day);
    return between(
      midnight,
      DateTime(midnight.year, midnight.month, midnight.day + 1),
    );
  }

  /// Calories from the workouts logged on the day of [day], or null when
  /// none were logged.
  double? caloriesOn(DateTime day) {
    final logged = onDay(day);
    if (logged.isEmpty) return null;
    return logged.fold<double>(0, (sum, w) => sum + (w.kcal ?? 0));
  }

  /// Saves a new workout, or replaces the one with the same id.
  Future<HealthWorkout> save({
    String? id,
    required WorkoutKind kind,
    required DateTime start,
    required Duration duration,
    required double kcal,
  }) async {
    await initialize();
    final workout = HealthWorkout(
      id: id ?? 'manual-${DateTime.now().microsecondsSinceEpoch}-${_saved++}',
      kind: kind,
      start: start,
      end: start.add(duration),
      kcal: kcal <= 0 ? null : kcal.roundToDouble(),
      sourceName: 'MyHealthTrackr',
      manual: true,
    );
    _workouts = _sorted([
      for (final existing in _workouts)
        if (existing.id != workout.id) existing,
      workout,
    ]);
    await _persist();
    return workout;
  }

  Future<void> delete(String id) async {
    await initialize();
    final before = _workouts.length;
    _workouts = List.unmodifiable(_workouts.where((w) => w.id != id));
    if (_workouts.length == before) return;
    await _persist();
  }

  /// Remembers the user's weight for the next estimate.
  Future<void> setBodyWeight(double? kg) async {
    await initialize();
    if (kg == null || kg <= 0 || kg == _bodyWeightKg) return;
    _bodyWeightKg = kg;
    await _persist(notify: false);
  }

  /// Active calories for [duration] of [kind]: the MET value less the one
  /// MET the body uses at rest, so it matches what a watch counts as active
  /// energy.
  double estimateCalories(WorkoutKind kind, Duration duration) {
    final kg = _bodyWeightKg ?? defaultBodyWeightKg;
    final hours = duration.inSeconds / 3600;
    final kcal = math.max(kind.met - 1, 0) * kg * hours;
    // Round to 5 so the estimate doesn't look more precise than it is.
    return (kcal / 5).roundToDouble() * 5;
  }

  Future<void> _persist({bool notify = true}) async {
    final cutoff = _clock().subtract(keepFor);
    _workouts = List.unmodifiable(
      _workouts.where((w) => w.start.isAfter(cutoff)),
    );
    if (notify) notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({
        'body_weight_kg': _bodyWeightKg,
        'workouts': [for (final w in _workouts) _toJson(w)],
      }),
    );
  }

  static List<HealthWorkout> _sorted(List<HealthWorkout> workouts) =>
      List.unmodifiable(
        [...workouts]..sort((a, b) => a.start.compareTo(b.start)),
      );

  static Map<String, dynamic> _toJson(HealthWorkout w) => {
    'id': w.id,
    'kind': w.kind.name,
    'start': w.start.toUtc().toIso8601String(),
    'minutes': w.duration.inMinutes,
    'kcal': w.kcal,
  };

  static HealthWorkout? _fromJson(Object? item) {
    if (item is! Map) return null;
    final start = DateTime.tryParse('${item['start']}')?.toLocal();
    final minutes = (item['minutes'] as num?)?.toInt();
    final id = item['id'];
    if (start == null || minutes == null || minutes <= 0 || id is! String) {
      return null;
    }
    final kind = WorkoutKind.values.firstWhere(
      (k) => k.name == item['kind'],
      orElse: () => WorkoutKind.other,
    );
    return HealthWorkout(
      id: id,
      kind: kind,
      start: start,
      end: start.add(Duration(minutes: minutes)),
      kcal: (item['kcal'] as num?)?.toDouble(),
      sourceName: 'MyHealthTrackr',
      manual: true,
    );
  }
}
