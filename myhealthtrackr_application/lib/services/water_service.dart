import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';

/// One drink logged against a diary day.
class WaterEntryData {
  const WaterEntryData({
    required this.id,
    required this.amountMl,
    required this.logDay,
    required this.loggedAt,
    this.isPending = false,
  });

  final int id;
  final int amountMl;
  final DateTime logDay;
  final DateTime loggedAt;

  /// Logged offline and not synced yet (its [id] is negative).
  final bool isPending;

  static WaterEntryData? fromPendingLog(PendingLog log) {
    final amountMl = _readNullableInt(log.display['amount_ml']);
    final logDay = _readNullableDateTime(log.logDay);
    final loggedAt = _readNullableDateTime(log.display['logged_at']);
    if (amountMl == null || logDay == null || loggedAt == null) return null;
    return WaterEntryData(
      id: log.localId,
      amountMl: amountMl,
      logDay: logDay,
      loggedAt: loggedAt.toLocal(),
      isPending: true,
    );
  }

  factory WaterEntryData.fromApi(Map<String, dynamic> json) {
    final id = _readNullableInt(json['water_entry_id']);
    final amountMl = _readNullableInt(json['amount_ml']);
    final logDay = _readNullableDateTime(json['log_day']);
    final loggedAt = _readNullableDateTime(json['logged_at']);
    if (id == null || amountMl == null || logDay == null || loggedAt == null) {
      throw const ApiFailure('The server returned an invalid water entry.');
    }
    return WaterEntryData(
      id: id,
      amountMl: amountMl,
      logDay: logDay,
      loggedAt: loggedAt.toLocal(),
    );
  }
}

/// A day's water entries and progress against the hydration target.
class WaterDayData {
  const WaterDayData({
    required this.date,
    required this.entries,
    this.targetMl,
  });

  factory WaterDayData.empty(DateTime date, {int? targetMl}) =>
      WaterDayData(date: date, entries: const [], targetMl: targetMl);

  final DateTime date;
  final List<WaterEntryData> entries;
  final int? targetMl;

  /// Uses [fallbackMl] (the app's own calculated hydration target) when the
  /// server has no target stored.
  WaterDayData withFallbackTarget(double? fallbackMl) {
    final fallback = fallbackMl?.round();
    if (targetMl != null || fallback == null || fallback <= 0) return this;
    return WaterDayData(date: date, entries: entries, targetMl: fallback);
  }

  int get totalMl => entries.fold(0, (sum, entry) => sum + entry.amountMl);

  int? get remainingMl {
    final target = targetMl;
    if (target == null) return null;
    return (target - totalMl).clamp(0, target);
  }

  /// 0 to 1, or null when there is no target to measure against.
  double? get progress {
    final target = targetMl;
    if (target == null || target <= 0) return null;
    return (totalMl / target).clamp(0.0, 1.0);
  }

  bool get targetReached {
    final target = targetMl;
    return target != null && target > 0 && totalMl >= target;
  }
}

class WaterService {
  const WaterService({ApiClient? apiClient, PendingSyncQueue? queue})
    : _apiClient = apiClient ?? const ApiClient(),
      _queueOverride = queue;

  /// One-tap amounts offered wherever water can be logged.
  static const List<int> quickAddAmountsMl = <int>[250, 330, 500];
  static const int maxAmountMl = 5000;

  final ApiClient _apiClient;
  final PendingSyncQueue? _queueOverride;

  PendingSyncQueue? get _queue => _queueOverride ?? PendingSyncQueue.shared;

  /// The day's water from the server (or its saved copy when offline), plus
  /// any drinks logged offline that are waiting to sync.
  Future<WaterDayData> fetchDay({
    required AuthSession session,
    required DateTime date,
  }) async {
    WaterDayData day;
    try {
      day = await _fetchDayFromServer(session: session, date: date);
    } on ApiFailure catch (error) {
      // Offline on a new day before a copy was saved: start from empty.
      if (!error.isNetworkError ||
          _queue == null ||
          formatLogDay(date) != formatLogDay(DateTime.now())) {
        rethrow;
      }
      day = WaterDayData.empty(date);
    }
    final pending = _queue?.forDay(session.userId, formatLogDay(date), const {
      PendingLogKind.water,
    });
    if (pending == null || pending.isEmpty) return day;
    final pendingEntries = <WaterEntryData>[
      for (final log in pending) ?WaterEntryData.fromPendingLog(log),
    ];
    return WaterDayData(
      date: day.date,
      entries: [...day.entries, ...pendingEntries],
      targetMl: day.targetMl,
    );
  }

  Future<WaterDayData> _fetchDayFromServer({
    required AuthSession session,
    required DateTime date,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    final json = await _apiClient.getJson(
      AppConfig.userWaterSummaryUri(userId, logDay: formatLogDay(date)),
      session: session,
    );
    if (json == null) {
      throw const ApiFailure('The server returned an empty water summary.');
    }
    final entriesJson = json['entries'];
    final entries = entriesJson is List
        ? entriesJson
              .whereType<Map<String, dynamic>>()
              .map(WaterEntryData.fromApi)
              .toList(growable: false)
        : const <WaterEntryData>[];
    return WaterDayData(
      date: date,
      entries: entries,
      targetMl: _readNullableInt(json['target_ml']),
    );
  }

  /// Logs a drink. Offline, it is kept on the phone and the returned entry
  /// is marked [WaterEntryData.isPending].
  Future<WaterEntryData> addEntry({
    required AuthSession session,
    required int amountMl,
    required DateTime date,
  }) async {
    _validateAmount(amountMl);
    final loggedAt = _loggedAtFor(date);
    final body = <String, dynamic>{
      'amount_ml': amountMl,
      'log_day': formatLogDay(date),
      'logged_at': loggedAt.toUtc().toIso8601String(),
    };
    try {
      final userId = await _fetchCurrentUserId(session: session);
      return await _postEntry(session: session, userId: userId, body: body);
    } on ApiFailure catch (error) {
      final queue = _queue;
      final userId = session.userId;
      if (!error.isNetworkError || queue == null || userId == null) rethrow;
      final log = await queue.add(
        userId: userId,
        kind: PendingLogKind.water,
        logDay: formatLogDay(date),
        payload: {'body': body},
        display: {
          'amount_ml': amountMl,
          'logged_at': loggedAt.toIso8601String(),
        },
      );
      return WaterEntryData.fromPendingLog(log)!;
    }
  }

  /// Sends a drink that was logged offline.
  Future<void> sendPendingLog({
    required AuthSession session,
    required PendingLog log,
  }) async {
    final body = log.payload['body'];
    if (log.kind != PendingLogKind.water || body is! Map<String, dynamic>) {
      throw const ApiFailure('This offline log is incomplete.');
    }
    await _postEntry(session: session, userId: log.userId, body: body);
  }

  Future<WaterEntryData> _postEntry({
    required AuthSession session,
    required int userId,
    required Map<String, dynamic> body,
  }) async {
    final response = await _apiClient.postJson(
      AppConfig.userWaterEntriesUri(userId),
      session: session,
      body: body,
    );
    if (response == null) {
      throw const ApiFailure('The server returned an empty water entry.');
    }
    return WaterEntryData.fromApi(response);
  }

  Future<WaterEntryData> updateEntry({
    required AuthSession session,
    required int waterEntryId,
    required int amountMl,
  }) async {
    _validateAmount(amountMl);
    final userId = await _fetchCurrentUserId(session: session);
    final response = await _apiClient.putJson(
      AppConfig.userWaterEntryUri(userId, waterEntryId),
      session: session,
      body: {'amount_ml': amountMl},
    );
    if (response == null) {
      throw const ApiFailure('The server returned an empty water entry.');
    }
    return WaterEntryData.fromApi(response);
  }

  Future<void> deleteEntry({
    required AuthSession session,
    required int waterEntryId,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    await _apiClient.delete(
      AppConfig.userWaterEntryUri(userId, waterEntryId),
      session: session,
    );
  }

  static String formatLogDay(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static String formatAmount(int amountMl) {
    if (amountMl >= 1000) {
      final litres = amountMl / 1000;
      final text = litres == litres.roundToDouble()
          ? litres.toStringAsFixed(0)
          : litres.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
      return '$text L';
    }
    return '$amountMl ml';
  }

  /// Now when logging today; midday on any other diary day.
  static DateTime _loggedAtFor(DateTime date) {
    final now = DateTime.now();
    if (now.year == date.year &&
        now.month == date.month &&
        now.day == date.day) {
      return now;
    }
    return DateTime(date.year, date.month, date.day, 12);
  }

  static void _validateAmount(int amountMl) {
    if (amountMl <= 0) {
      throw const ApiFailure('Please enter a water amount greater than zero.');
    }
    if (amountMl > maxAmountMl) {
      throw const ApiFailure('Please log at most 5000 ml at a time.');
    }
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
    double number => number.round(),
    String number => int.tryParse(number),
    _ => null,
  };
}

DateTime? _readNullableDateTime(Object? value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty) return null;
  return DateTime.tryParse(text);
}
