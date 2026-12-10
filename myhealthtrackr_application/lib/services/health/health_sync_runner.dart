import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';

/// Connects [HealthSyncService] to the signed-in user's weight history.
class HealthSyncRunner {
  const HealthSyncRunner({
    required this.auth,
    this.weights = const WeightHistoryService(),
    this.service,
  });

  final AuthController auth;
  final WeightHistoryService weights;

  /// Defaults to [HealthSyncService.instance].
  final HealthSyncService? service;

  HealthSyncService get _service => service ?? HealthSyncService.instance;

  Future<List<KnownWeight>> _knownWeights() async {
    final entries = await auth.withAuthenticatedSession(
      (session) => weights.fetchWeightEntries(session: session),
    );
    return [
      for (final entry in entries)
        (weightKg: entry.weightKg, recordedAt: entry.recordedAt),
    ];
  }

  Future<void> _logWeight(double weightKg, DateTime recordedAt) async {
    await auth.withAuthenticatedSession(
      (session) => weights.logCurrentWeight(
        session: session,
        weightKg: weightKg,
        recordedAt: recordedAt,
      ),
    );
  }

  Future<HealthSyncResult> syncNow() =>
      _service.syncNow(knownWeights: _knownWeights, logWeight: _logWeight);

  Future<HealthSyncResult?> syncIfDue() =>
      _service.syncIfDue(knownWeights: _knownWeights, logWeight: _logWeight);
}
