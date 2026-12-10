import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';

class WeightEntryData {
  const WeightEntryData({
    required this.id,
    required this.userId,
    required this.weightKg,
    required this.recordedAt,
    this.createdAt,
    this.isPending = false,
  });

  /// Logged offline and not synced yet (its [id] is negative).
  final bool isPending;

  static WeightEntryData? fromPendingLog(PendingLog log) {
    final weightKg = _readNullableDouble(log.display['weight_kg']);
    final recordedAt = _readNullableDateTime(log.display['recorded_at']);
    if (weightKg == null || recordedAt == null) return null;
    return WeightEntryData(
      id: log.localId,
      userId: log.userId,
      weightKg: weightKg,
      recordedAt: recordedAt,
      createdAt: log.createdAt,
      isPending: true,
    );
  }

  final int id;
  final int userId;
  final double weightKg;
  final DateTime recordedAt;
  final DateTime? createdAt;

  factory WeightEntryData.fromApi(Map<String, dynamic> json) {
    final id = _readNullableInt(json['weight_entry_id']);
    final userId = _readNullableInt(json['user_id']);
    final weightKg = _readNullableDouble(json['weight_kg']);
    final recordedAt = _readNullableDateTime(json['recorded_at']);
    if (id == null ||
        userId == null ||
        weightKg == null ||
        recordedAt == null) {
      throw const ApiFailure('The server returned an invalid weight entry.');
    }

    return WeightEntryData(
      id: id,
      userId: userId,
      weightKg: weightKg,
      recordedAt: recordedAt,
      createdAt: _readNullableDateTime(json['created_at']),
    );
  }
}

class WeightHistoryService {
  const WeightHistoryService({ApiClient? apiClient, PendingSyncQueue? queue})
    : _apiClient = apiClient ?? const ApiClient(),
      _queueOverride = queue;

  final ApiClient _apiClient;
  final PendingSyncQueue? _queueOverride;

  PendingSyncQueue? get _queue => _queueOverride ?? PendingSyncQueue.shared;

  /// Weight history from the server (or its saved copy when offline), plus
  /// any weights logged offline that are waiting to sync. Oldest first.
  Future<List<WeightEntryData>> fetchWeightEntries({
    required AuthSession session,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    final entriesJson = await _apiClient.getJsonList(
      AppConfig.userWeightEntriesUri(userId),
      session: session,
    );

    final pending =
        _queue
            ?.forUser(session.userId)
            .where((log) => log.kind == PendingLogKind.weight)
            .toList() ??
        const <PendingLog>[];
    final entries = <WeightEntryData>[
      ...entriesJson.map(WeightEntryData.fromApi),
      for (final log in pending) ?WeightEntryData.fromPendingLog(log),
    ]..sort((left, right) => left.recordedAt.compareTo(right.recordedAt));
    return List.unmodifiable(entries);
  }

  /// Logs a weight. Offline, it is kept on the phone and the returned entry
  /// is marked [WeightEntryData.isPending].
  Future<WeightEntryData> logCurrentWeight({
    required AuthSession session,
    required double weightKg,
    DateTime? recordedAt,
  }) async {
    final body = <String, dynamic>{
      'weight_kg': weightKg,
      if (recordedAt != null)
        'recorded_at': recordedAt.toUtc().toIso8601String(),
    };
    try {
      final userId = await _fetchCurrentUserId(session: session);
      return await _postEntry(session: session, userId: userId, body: body);
    } on ApiFailure catch (error) {
      final queue = _queue;
      final userId = session.userId;
      if (!error.isNetworkError || queue == null || userId == null) rethrow;
      // Pin the time now, so a late sync doesn't record it as later.
      final recorded = recordedAt ?? DateTime.now();
      final log = await queue.add(
        userId: userId,
        kind: PendingLogKind.weight,
        payload: {
          'body': {...body, 'recorded_at': recorded.toUtc().toIso8601String()},
        },
        display: {
          'weight_kg': weightKg,
          'recorded_at': recorded.toUtc().toIso8601String(),
        },
      );
      return WeightEntryData.fromPendingLog(log)!;
    }
  }

  /// Sends a weight that was logged offline.
  Future<void> sendPendingLog({
    required AuthSession session,
    required PendingLog log,
  }) async {
    final body = log.payload['body'];
    if (log.kind != PendingLogKind.weight || body is! Map<String, dynamic>) {
      throw const ApiFailure('This offline log is incomplete.');
    }
    await _postEntry(session: session, userId: log.userId, body: body);
  }

  Future<WeightEntryData> _postEntry({
    required AuthSession session,
    required int userId,
    required Map<String, dynamic> body,
  }) async {
    final response = await _apiClient.postJson(
      AppConfig.userWeightEntriesUri(userId),
      session: session,
      body: body,
    );
    if (response == null) {
      throw const ApiFailure(
        'The server returned an empty weight entry response.',
      );
    }
    return WeightEntryData.fromApi(response);
  }

  Future<WeightEntryData> updateWeightEntry({
    required AuthSession session,
    required int weightEntryId,
    required double weightKg,
    DateTime? recordedAt,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    final response = await _apiClient.putJson(
      AppConfig.userWeightEntryUri(userId, weightEntryId),
      session: session,
      body: {
        'weight_kg': weightKg,
        if (recordedAt != null)
          'recorded_at': recordedAt.toUtc().toIso8601String(),
      },
    );
    if (response == null) {
      throw const ApiFailure(
        'The server returned an empty weight entry response.',
      );
    }
    return WeightEntryData.fromApi(response);
  }

  Future<void> deleteWeightEntry({
    required AuthSession session,
    required int weightEntryId,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    await _apiClient.delete(
      AppConfig.userWeightEntryUri(userId, weightEntryId),
      session: session,
    );
  }

  Future<int> _fetchCurrentUserId({required AuthSession session}) async {
    final userJson = await _apiClient.getJson(
      AppConfig.userMeUri(),
      session: session,
    );
    final userId = _readNullableInt(userJson?['id']);
    if (userId == null || userId <= 0) {
      throw const ApiFailure('The server returned an invalid user id.');
    }
    return userId;
  }
}

int? _readNullableInt(Object? value) {
  return switch (value) {
    int number => number,
    String number => int.tryParse(number),
    _ => null,
  };
}

double? _readNullableDouble(Object? value) {
  return switch (value) {
    int number => number.toDouble(),
    double number => number,
    String number => double.tryParse(number),
    _ => null,
  };
}

DateTime? _readNullableDateTime(Object? value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty) return null;
  return DateTime.tryParse(text);
}
