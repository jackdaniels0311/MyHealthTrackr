import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What happened to a log the user made.
enum LogOutcome {
  /// The server has it.
  saved,

  /// The phone is offline, so it was kept on the phone to sync later.
  queued,
}

/// The kinds of log that can be saved offline and sent later.
enum PendingLogKind {
  /// A food from search or a barcode, logged with a chosen portion.
  mealItem('meal_item'),

  /// Calories (and optional macros) without a food.
  quickAdd('quick_add'),

  /// A recent food logged again with its last portion.
  recentFood('recent_food'),
  water('water'),
  weight('weight');

  const PendingLogKind(this.wireName);

  final String wireName;

  static PendingLogKind? fromWireName(Object? value) {
    for (final kind in values) {
      if (kind.wireName == value) return kind;
    }
    return null;
  }

  /// Kinds that show up as items in the food diary.
  static const Set<PendingLogKind> diaryKinds = {
    PendingLogKind.mealItem,
    PendingLogKind.quickAdd,
    PendingLogKind.recentFood,
  };
}

/// One log made while offline, waiting to be sent to the server.
///
/// [payload] is what the sync needs to send it. [display] is what the app
/// shows for it until then (name, calories, amount...).
class PendingLog {
  const PendingLog({
    required this.id,
    required this.userId,
    required this.kind,
    required this.createdAt,
    required this.payload,
    this.logDay,
    this.display = const <String, dynamic>{},
  });

  final String id;
  final int userId;
  final PendingLogKind kind;
  final DateTime createdAt;

  /// The diary day (yyyy-MM-dd) it belongs to, when it has one.
  final String? logDay;
  final Map<String, dynamic> payload;
  final Map<String, dynamic> display;

  /// A stand-in id for screens: negative so it never matches a server id,
  /// and stable for the life of the log.
  int get localId => -1 - (createdAt.microsecondsSinceEpoch % 2000000000);

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'kind': kind.wireName,
    'created_at': createdAt.toIso8601String(),
    'log_day': logDay,
    'payload': payload,
    'display': display,
  };

  static PendingLog? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id']?.toString();
    final userId = json['user_id'];
    final kind = PendingLogKind.fromWireName(json['kind']);
    final createdAt = DateTime.tryParse(json['created_at']?.toString() ?? '');
    final payload = json['payload'];
    final display = json['display'];
    if (id == null ||
        userId is! int ||
        kind == null ||
        createdAt == null ||
        payload is! Map<String, dynamic>) {
      return null;
    }
    return PendingLog(
      id: id,
      userId: userId,
      kind: kind,
      createdAt: createdAt,
      logDay: json['log_day']?.toString(),
      payload: payload,
      display: display is Map<String, dynamic>
          ? display
          : const <String, dynamic>{},
    );
  }
}

/// Logs made while offline, kept on the phone until they are synced.
///
/// Saved to SharedPreferences on every change, so nothing is lost if the
/// app is closed before it gets back online. Logs belong to the user who
/// made them and only sync while that user is signed in.
class PendingSyncQueue extends ChangeNotifier {
  PendingSyncQueue({Future<SharedPreferences>? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance();

  /// The app's queue, set up in main(). Null in tests unless a test sets it,
  /// in which case services fail as before instead of queueing.
  static PendingSyncQueue? shared;

  static const String storageKey = 'offline_queue.v1';

  final Future<SharedPreferences> _preferences;
  List<PendingLog>? _logs;
  Future<List<PendingLog>>? _loading;
  int _sequence = 0;

  /// Everything queued, oldest first. Empty until [load] finishes.
  List<PendingLog> get all => List.unmodifiable(_logs ?? const []);

  Future<void> load() async {
    await _load();
    notifyListeners();
  }

  List<PendingLog> forUser(int? userId) {
    if (userId == null) return const [];
    return all.where((log) => log.userId == userId).toList(growable: false);
  }

  int countFor(int? userId) => forUser(userId).length;

  List<PendingLog> forDay(
    int? userId,
    String logDay,
    Set<PendingLogKind> kinds,
  ) {
    return forUser(userId)
        .where((log) => log.logDay == logDay && kinds.contains(log.kind))
        .toList(growable: false);
  }

  Future<PendingLog> add({
    required int userId,
    required PendingLogKind kind,
    required Map<String, dynamic> payload,
    String? logDay,
    Map<String, dynamic> display = const <String, dynamic>{},
  }) async {
    final logs = await _load();
    final now = DateTime.now();
    final log = PendingLog(
      id: '${now.microsecondsSinceEpoch}-${_sequence++}',
      userId: userId,
      kind: kind,
      createdAt: now,
      logDay: logDay,
      // Round-trip through JSON so what is queued is exactly what is stored.
      payload: jsonDecode(jsonEncode(payload)) as Map<String, dynamic>,
      display: jsonDecode(jsonEncode(display)) as Map<String, dynamic>,
    );
    logs.add(log);
    await _save(logs);
    notifyListeners();
    return log;
  }

  Future<void> remove(String id) async {
    final logs = await _load();
    final before = logs.length;
    logs.removeWhere((log) => log.id == id);
    if (logs.length == before) return;
    await _save(logs);
    notifyListeners();
  }

  /// Drops everything queued for [userId], e.g. once their account is deleted.
  Future<void> removeUser(int userId) async {
    final logs = await _load();
    final before = logs.length;
    logs.removeWhere((log) => log.userId == userId);
    if (logs.length == before) return;
    await _save(logs);
    notifyListeners();
  }

  Future<List<PendingLog>> _load() {
    final logs = _logs;
    if (logs != null) return Future.value(logs);
    return _loading ??= _readFromStorage().then((loaded) => _logs ??= loaded);
  }

  Future<List<PendingLog>> _readFromStorage() async {
    try {
      final preferences = await _preferences;
      final raw = preferences.getString(storageKey);
      if (raw == null || raw.isEmpty) return <PendingLog>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <PendingLog>[];
      return decoded.map(PendingLog.fromJson).whereType<PendingLog>().toList();
    } catch (error) {
      debugPrint('Failed to read offline logs: $error');
      return <PendingLog>[];
    }
  }

  Future<void> _save(List<PendingLog> logs) async {
    final preferences = await _preferences;
    await preferences.setString(
      storageKey,
      jsonEncode(logs.map((log) => log.toJson()).toList()),
    );
  }
}

/// The diary day key used by the queue and the API (yyyy-MM-dd, local time).
String pendingLogDay(DateTime value) {
  value = value.toLocal();
  final year = value.year.toString().padLeft(4, '0');
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}
