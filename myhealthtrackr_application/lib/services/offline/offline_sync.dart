import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/offline/connectivity_status.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';

/// Sends logs made offline once the server can be reached again.
///
/// A sync runs when the app starts or comes back to the foreground, when a
/// request reaches the server after the phone was offline, every
/// [retryInterval] while logs are waiting, and when the user taps the
/// pending indicator. Logs are sent oldest first; the first one that can't
/// reach the server stops the run so the order is kept.
class OfflineSync extends ChangeNotifier with WidgetsBindingObserver {
  OfflineSync({
    required this.queue,
    required this.auth,
    ConnectivityStatus? connectivity,
    MealLoggingService? mealLoggingService,
    WaterService? waterService,
    WeightHistoryService? weightHistoryService,
    FoodService? foodService,
    this.retryInterval = const Duration(seconds: 30),
  }) : connectivity = connectivity ?? ConnectivityStatus.instance,
       _mealLoggingService = mealLoggingService ?? const MealLoggingService(),
       _waterService = waterService ?? const WaterService(),
       _weightHistoryService =
           weightHistoryService ?? const WeightHistoryService(),
       _foodService = foodService ?? const FoodService();

  /// The app's sync, set up in main(). Null in tests unless a test sets it.
  static OfflineSync? shared;

  final PendingSyncQueue queue;
  final AuthController auth;
  final ConnectivityStatus connectivity;
  final Duration retryInterval;
  final MealLoggingService _mealLoggingService;
  final WaterService _waterService;
  final WeightHistoryService _weightHistoryService;
  final FoodService _foodService;

  Timer? _retryTimer;
  Future<int>? _running;
  bool _started = false;
  int _syncedRevision = 0;
  String? _lastError;
  DateTime? _lastPrefetch;

  bool get isSyncing => _running != null;

  /// Goes up each time a sync sends at least one log, so screens showing
  /// pending logs know to reload.
  int get syncedRevision => _syncedRevision;

  /// Set when the server turned a log down, so it was dropped.
  String? get lastError => _lastError;

  int get pendingCount => queue.countFor(auth.session?.userId);

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    connectivity.addListener(_onConnectivityChanged);
    queue.addListener(_onQueueChanged);
    auth.addListener(_onAuthChanged);
    _retryTimer = Timer.periodic(retryInterval, (_) {
      if (pendingCount > 0) unawaited(syncNow());
    });
    unawaited(syncNow());
  }

  @override
  void dispose() {
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      connectivity.removeListener(_onConnectivityChanged);
      queue.removeListener(_onQueueChanged);
      auth.removeListener(_onAuthChanged);
    }
    _retryTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(syncNow());
  }

  void _onConnectivityChanged() {
    if (!connectivity.isOffline && pendingCount > 0) unawaited(syncNow());
    notifyListeners();
  }

  void _onQueueChanged() => notifyListeners();

  void _onAuthChanged() {
    if (auth.isAuthenticated) unawaited(syncNow());
    notifyListeners();
  }

  /// Sends what is waiting. Returns how many logs reached the server.
  Future<int> syncNow() {
    return _running ??= _sync().whenComplete(() {
      _running = null;
      notifyListeners();
    });
  }

  Future<int> _sync() async {
    if (!auth.isAuthenticated) return 0;
    await queue.load();
    final userId = auth.session?.userId;
    final logs = queue.forUser(userId);
    if (logs.isEmpty) {
      await _prefetchIfDue();
      return 0;
    }
    notifyListeners();

    var sent = 0;
    for (final log in logs) {
      try {
        await auth.withAuthenticatedSession((session) => _send(session, log));
        await queue.remove(log.id);
        sent++;
      } on ApiFailure catch (error) {
        final status = error.statusCode ?? 0;
        if (error.isNetworkError || status >= 500 || status == 429) {
          // Try again later, keeping the order.
          break;
        }
        // The server turned it down (for example a day that no longer
        // validates). Retrying won't help, so drop it and say so.
        debugPrint('Dropped offline log ${log.id}: ${error.message}');
        await queue.remove(log.id);
        _lastError = "One log made offline couldn't be saved: ${error.message}";
      } on AuthFailure {
        // Signed out; the logs stay for when this user signs in again.
        break;
      }
    }

    if (sent > 0) {
      _syncedRevision++;
      unawaited(_prefetchIfDue(force: true));
    }
    return sent;
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  Future<void> _send(AuthSession session, PendingLog log) {
    switch (log.kind) {
      case PendingLogKind.mealItem:
      case PendingLogKind.quickAdd:
      case PendingLogKind.recentFood:
        return _mealLoggingService.sendPendingLog(session: session, log: log);
      case PendingLogKind.water:
        return _waterService.sendPendingLog(session: session, log: log);
      case PendingLogKind.weight:
        return _weightHistoryService.sendPendingLog(session: session, log: log);
    }
  }

  /// Loads the recent foods lists while online, so they are saved for
  /// offline use even if the user hasn't opened them today. At most every
  /// 30 minutes.
  Future<void> _prefetchIfDue({bool force = false}) async {
    final last = _lastPrefetch;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 30)) {
      return;
    }
    _lastPrefetch = DateTime.now();
    try {
      await auth.withAuthenticatedSession((session) async {
        for (final mealType in <String?>[
          null,
          ...MealLoggingService.mealTypes,
        ]) {
          await _foodService.searchFoods(
            '',
            session: session,
            mealType: mealType,
          );
        }
      });
    } catch (error) {
      // Best effort: offline, or the server is busy. Try again later.
      _lastPrefetch = null;
    }
  }
}
