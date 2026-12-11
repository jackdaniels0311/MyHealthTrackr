import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

/// Which phone health app this device syncs with.
enum HealthPlatform {
  appleHealth('Apple Health', 'the Health app'),
  healthConnect('Health Connect', 'Health Connect'),
  none('Health sync', 'your health app');

  const HealthPlatform(this.label, this.appName);

  /// Product name, e.g. "Apple Health".
  final String label;

  /// How to refer to the app in a sentence, e.g. "the Health app".
  final String appName;
}

enum HealthAvailability {
  available,

  /// Android only: Health Connect is missing or needs an update.
  needsInstall,

  /// This device has no health store (web, desktop, iPad).
  unsupported,
}

/// A weight reading from the phone's health app.
@immutable
class HealthWeightSample {
  const HealthWeightSample({
    required this.id,
    required this.weightKg,
    required this.recordedAt,
    required this.sourceId,
    required this.sourceName,
  });

  final String id;
  final double weightKg;
  final DateTime recordedAt;
  final String sourceId;
  final String sourceName;
}

/// A workout recorded in the phone's health app, e.g. by an Apple Watch.
@immutable
class HealthWorkout {
  const HealthWorkout({
    required this.id,
    required this.kind,
    required this.start,
    required this.end,
    this.kcal,
    this.distanceMetres,
    this.sourceName = '',
    this.manual = false,
  });

  final String id;
  final WorkoutKind kind;
  final DateTime start;
  final DateTime end;

  /// Energy burned, when the recording app saved it.
  final double? kcal;
  final double? distanceMetres;
  final String sourceName;

  /// Logged by hand in this app, for a workout the phone or watch didn't
  /// record. These can be edited and deleted; health app ones can't.
  final bool manual;

  Duration get duration => end.difference(start);
}

/// Workout types, grouped into the handful the app shows differently.
enum WorkoutKind {
  running('Run', 9.8),
  walking('Walk', 3.5),
  hiking('Hike', 6.0),
  cycling('Cycle', 7.5),
  swimming('Swim', 7.0),
  strength('Strength training', 5.0),
  hiit('HIIT', 8.0),
  yoga('Yoga', 2.5),
  pilates('Pilates', 3.0),
  rowing('Rowing', 7.0),
  elliptical('Elliptical', 5.0),
  dance('Dance', 5.0),
  sport('Sport', 7.0),
  other('Workout', 5.0);

  const WorkoutKind(this.label, this.met);

  final String label;

  /// Typical intensity in METs, from the Compendium of Physical Activities,
  /// for estimating calories when a workout is logged by hand.
  final double met;

  /// Maps the plugin's activity name, e.g. TRADITIONAL_STRENGTH_TRAINING.
  static WorkoutKind fromActivityName(String name) {
    if (name.contains('RUNNING')) return running;
    if (name.contains('WALKING')) return walking;
    if (name.contains('HIKING')) return hiking;
    if (name.contains('BIKING') || name.contains('CYCLING')) return cycling;
    if (name.contains('SWIMMING')) return swimming;
    if (name.contains('STRENGTH') || name.contains('WEIGHTLIFTING')) {
      return strength;
    }
    if (name.contains('HIGH_INTENSITY')) return hiit;
    if (name.contains('YOGA')) return yoga;
    if (name.contains('PILATES')) return pilates;
    if (name.contains('ROWING')) return rowing;
    if (name.contains('ELLIPTICAL')) return elliptical;
    if (name.contains('DANC')) return dance;
    const sports = [
      'BALL',
      'TENNIS',
      'SOCCER',
      'RUGBY',
      'CRICKET',
      'HOCKEY',
      'BADMINTON',
      'SQUASH',
      'GOLF',
      'BOXING',
      'MARTIAL',
      'CLIMBING',
      'SKATING',
      'SKIING',
      'SNOWBOARDING',
      'SURFING',
    ];
    if (sports.any(name.contains)) return sport;
    return other;
  }
}

/// The phone's health app, behind a small interface so tests can fake it.
abstract class HealthStore {
  HealthPlatform get platform;

  Future<HealthAvailability> availability();

  /// Opens the Play Store page for Health Connect.
  Future<void> openInstall();

  /// Shows the system permission sheet. True when the user went through it.
  /// Apple never says whether reading was allowed, so on iPhone this is true
  /// even if the user left every switch off.
  Future<bool> requestAccess();

  Future<List<HealthWeightSample>> readWeights(DateTime from, DateTime to);

  /// Active calories burned between [from] and [to], counted once even when
  /// a watch and a phone both recorded them. Null when there is no data.
  Future<double?> activeCalories(DateTime from, DateTime to);

  /// Active calories for each day from [from] (a midnight) to [to], keyed
  /// by local midnight. Days with no data are left out.
  Future<Map<DateTime, double>> dailyActiveCalories(DateTime from, DateTime to);

  /// Steps for each day, like [dailyActiveCalories].
  Future<Map<DateTime, double>> dailySteps(DateTime from, DateTime to);

  /// Workouts that started between [from] and [to], oldest first.
  Future<List<HealthWorkout>> workouts(DateTime from, DateTime to);

  /// Steps between [from] and [to], counted once across a watch and a
  /// phone. Null when there is no data.
  Future<int?> steps(DateTime from, DateTime to);

  Future<bool> writeWeight(double weightKg, DateTime recordedAt);
}

/// [HealthStore] backed by the `health` plugin: HealthKit on iPhone and
/// Health Connect on Android.
class PluginHealthStore implements HealthStore {
  PluginHealthStore({Health? health}) : _health = health ?? Health();

  final Health _health;
  bool _configured = false;

  static const _readTypes = [
    HealthDataType.WEIGHT,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthDataType.STEPS,
    HealthDataType.WORKOUT,
  ];

  /// Health Connect reads a workout's distance and calories from separate
  /// records, so it needs to be allowed to read those too.
  static const _androidWorkoutExtras = [
    HealthDataType.DISTANCE_DELTA,
    HealthDataType.TOTAL_CALORIES_BURNED,
  ];

  List<HealthDataType> get _types => [
    ..._readTypes,
    if (platform == HealthPlatform.healthConnect) ..._androidWorkoutExtras,
  ];

  /// Read and write weight; read everything else.
  List<HealthDataAccess> get _access => [
    for (final type in _types)
      type == HealthDataType.WEIGHT
          ? HealthDataAccess.READ_WRITE
          : HealthDataAccess.READ,
  ];

  @override
  HealthPlatform get platform {
    if (kIsWeb) return HealthPlatform.none;
    if (Platform.isIOS) return HealthPlatform.appleHealth;
    if (Platform.isAndroid) return HealthPlatform.healthConnect;
    return HealthPlatform.none;
  }

  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  @override
  Future<HealthAvailability> availability() async {
    switch (platform) {
      case HealthPlatform.none:
        return HealthAvailability.unsupported;
      case HealthPlatform.appleHealth:
        await _configure();
        // iPads and Macs have no Health store; reading fails quietly there,
        // so check with a harmless permission query instead.
        try {
          await _health.hasPermissions(_types, permissions: _access);
          return HealthAvailability.available;
        } catch (_) {
          return HealthAvailability.unsupported;
        }
      case HealthPlatform.healthConnect:
        await _configure();
        final status = await _health.getHealthConnectSdkStatus();
        return status == HealthConnectSdkStatus.sdkAvailable
            ? HealthAvailability.available
            : HealthAvailability.needsInstall;
    }
  }

  @override
  Future<void> openInstall() async {
    await _configure();
    await _health.installHealthConnect();
  }

  @override
  Future<bool> requestAccess() async {
    await _configure();
    return _health.requestAuthorization(_types, permissions: _access);
  }

  @override
  Future<List<HealthWeightSample>> readWeights(
    DateTime from,
    DateTime to,
  ) async {
    await _configure();
    final points = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.WEIGHT],
      startTime: from,
      endTime: to,
    );
    return [
      for (final point in points)
        if (point.value case NumericHealthValue(:final numericValue))
          HealthWeightSample(
            id: point.uuid,
            weightKg: numericValue.toDouble(),
            recordedAt: point.dateFrom,
            sourceId: point.sourceId,
            sourceName: point.sourceName,
          ),
    ];
  }

  @override
  Future<double?> activeCalories(DateTime from, DateTime to) async {
    await _configure();
    final seconds = to.difference(from).inSeconds;
    if (seconds <= 0) return null;
    // An interval query sums across sources the way the Health app does, so
    // a watch and a phone aren't counted twice.
    final points = await _health.getHealthIntervalDataFromTypes(
      startDate: from,
      endDate: to,
      types: const [HealthDataType.ACTIVE_ENERGY_BURNED],
      interval: seconds,
    );
    if (points.isEmpty) return null;
    var total = 0.0;
    for (final point in points) {
      if (point.value case NumericHealthValue(:final numericValue)) {
        total += numericValue.toDouble();
      }
    }
    return total;
  }

  @override
  Future<Map<DateTime, double>> dailyActiveCalories(
    DateTime from,
    DateTime to,
  ) => _daily(HealthDataType.ACTIVE_ENERGY_BURNED, from, to);

  @override
  Future<Map<DateTime, double>> dailySteps(DateTime from, DateTime to) =>
      _daily(HealthDataType.STEPS, from, to);

  /// One interval query cut into days, so a year is a single call. Each
  /// bucket counts once across a watch and a phone.
  Future<Map<DateTime, double>> _daily(
    HealthDataType type,
    DateTime from,
    DateTime to,
  ) async {
    await _configure();
    if (!to.isAfter(from)) return const {};
    final points = await _health.getHealthIntervalDataFromTypes(
      startDate: from,
      endDate: to,
      types: [type],
      interval: const Duration(days: 1).inSeconds,
    );
    final totals = <DateTime, double>{};
    for (final point in points) {
      if (point.value case NumericHealthValue(:final numericValue)) {
        // Buckets are 24 hours, so across a clock change they start an hour
        // off midnight; the middle of the bucket is always the right day.
        final middle = point.dateFrom.toLocal().add(const Duration(hours: 12));
        final day = DateTime(middle.year, middle.month, middle.day);
        totals[day] = (totals[day] ?? 0) + numericValue.toDouble();
      }
    }
    return totals;
  }

  @override
  Future<List<HealthWorkout>> workouts(DateTime from, DateTime to) async {
    await _configure();
    final points = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.WORKOUT],
      startTime: from,
      endTime: to,
    );
    final workouts = [
      for (final point in points)
        if (point.value case final WorkoutHealthValue value)
          HealthWorkout(
            id: point.uuid,
            kind: WorkoutKind.fromActivityName(value.workoutActivityType.name),
            start: point.dateFrom,
            end: point.dateTo,
            kcal: _positive(value.totalEnergyBurned),
            distanceMetres: _positive(value.totalDistance),
            sourceName: point.sourceName,
          ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    return workouts;
  }

  static double? _positive(num? value) =>
      value == null || value <= 0 ? null : value.toDouble();

  @override
  Future<int?> steps(DateTime from, DateTime to) async {
    await _configure();
    return _health.getTotalStepsInInterval(from, to);
  }

  @override
  Future<bool> writeWeight(double weightKg, DateTime recordedAt) async {
    await _configure();
    return _health.writeHealthData(
      value: weightKg,
      type: HealthDataType.WEIGHT,
      unit: HealthDataUnit.KILOGRAM,
      startTime: recordedAt,
      endTime: recordedAt,
      recordingMethod: RecordingMethod.manual,
    );
  }
}
