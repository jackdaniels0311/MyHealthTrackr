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
  ];
  static const _readAccess = [
    HealthDataAccess.READ_WRITE,
    HealthDataAccess.READ,
    HealthDataAccess.READ,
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
          await _health.hasPermissions(_readTypes, permissions: _readAccess);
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
    return _health.requestAuthorization(_readTypes, permissions: _readAccess);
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
