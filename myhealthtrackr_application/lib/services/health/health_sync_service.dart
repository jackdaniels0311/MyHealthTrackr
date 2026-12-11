import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/manual_workouts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A weight already in MyHealthTrackr, for spotting duplicates.
typedef KnownWeight = ({double weightKg, DateTime recordedAt});

/// What one sync did.
@immutable
class HealthSyncResult {
  const HealthSyncResult({required this.importedWeights});

  final int importedWeights;
}

/// One day of activity from the health app.
@immutable
class ActivityDay {
  const ActivityDay({
    required this.date,
    this.activeKcal,
    this.steps,
    this.workouts = const [],
  });

  /// Midnight, local time.
  final DateTime date;
  final double? activeKcal;
  final int? steps;
  final List<HealthWorkout> workouts;

  Duration get workoutTime =>
      workouts.fold(Duration.zero, (total, w) => total + w.duration);
}

/// Keeps weight in step with Apple Health or Health Connect, and reads
/// today's active calories, steps and workouts.
///
/// Weight goes both ways: weigh-ins from other apps and scales come in, and
/// weights logged here go out. Weights this app wrote are recognised by
/// their source and never come back in.
class HealthSyncService extends ChangeNotifier {
  HealthSyncService({
    required HealthStore store,
    DateTime Function()? clock,
    ManualWorkoutsService? manual,
  }) : _store = store,
       _clock = clock ?? DateTime.now,
       _manualOverride = manual;

  /// The app-wide instance. Tests can replace it.
  static HealthSyncService instance = HealthSyncService(
    store: PluginHealthStore(),
  );

  /// How far back the first sync looks.
  static const Duration firstSyncWindow = Duration(days: 30);

  /// Later syncs look back this far past the last one, to catch readings a
  /// scale uploaded late.
  static const Duration overlap = Duration(days: 2);

  /// Home syncs at most this often.
  static const Duration autoSyncEvery = Duration(minutes: 15);

  /// A Health reading within this of an existing entry, at the same weight,
  /// counts as the same weigh-in.
  static const Duration sameWeighInWindow = Duration(minutes: 10);

  /// Bundle and package ids this app writes to the health store under.
  static const ownSourceIds = {
    'com.jackdaniels.MyHealthTrackr',
    'com.example.MyHealthTrackr.myhealthtrackr_application',
  };

  static const _prefsKey = 'health_sync.v1';

  /// Bumped when the app starts reading a new kind of data, so people who
  /// turned sync on earlier are asked once for the extra access.
  /// 1: weight and active calories. 2: adds steps. 3: adds workouts.
  static const accessVersion = 3;
  static const _maxRememberedIds = 400;

  final HealthStore _store;
  final DateTime Function() _clock;
  final ManualWorkoutsService? _manualOverride;

  /// Workouts logged by hand, added to what the health app recorded.
  ManualWorkoutsService get manual =>
      _manualOverride ?? ManualWorkoutsService.instance;

  bool _loaded = false;
  Future<void>? _loading;
  bool _enabled = false;
  DateTime? _lastSyncedAt;
  List<String> _importedIds = [];
  HealthAvailability? _availability;
  int _grantedAccessVersion = 0;
  double? _activeKcal;
  int? _steps;
  List<HealthWorkout>? _workouts;
  DateTime? _todayDay;
  bool _syncing = false;
  Future<HealthSyncResult>? _inFlight;
  String? _lastError;

  HealthPlatform get platform => _store.platform;
  bool get enabled => _enabled;
  bool get syncing => _syncing;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  HealthAvailability? get availability => _availability;
  String? get lastError => _lastError;

  /// Today's active calories from the health app plus workouts logged by
  /// hand. Null when neither has anything for today.
  double? get activeCaloriesToday {
    final health = healthActiveCaloriesToday;
    final logged = manual.caloriesOn(_clock());
    if (health == null && logged == null) return null;
    return (health ?? 0) + (logged ?? 0);
  }

  /// Today's active calories from the health app alone, or null when sync
  /// is off, nothing was recorded, or the last reading was from an earlier
  /// day.
  double? get healthActiveCaloriesToday => _isToday ? _activeKcal : null;

  /// Today's steps, with the same rules as [activeCaloriesToday].
  int? get stepsToday => _isToday ? _steps : null;

  /// Today's workouts from the health app and logged by hand, oldest
  /// first.
  List<HealthWorkout> get workoutsToday =>
      _merge(healthWorkoutsToday, manual.onDay(_clock()));

  /// Today's workouts from the health app alone. Empty when there are none
  /// or sync is off.
  List<HealthWorkout> get healthWorkoutsToday =>
      _isToday ? (_workouts ?? const []) : const [];

  static List<HealthWorkout> _merge(
    List<HealthWorkout> health,
    List<HealthWorkout> logged,
  ) {
    if (logged.isEmpty) return health;
    if (health.isEmpty) return logged;
    return List.unmodifiable(
      [...health, ...logged]..sort((a, b) => a.start.compareTo(b.start)),
    );
  }

  bool get _isToday {
    final day = _todayDay;
    return _enabled && day != null && _isSameDay(day, _clock());
  }

  Future<void> initialize() => _loading ??= _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        _enabled = json['enabled'] == true;
        // Sync turned on before versions were saved had version 1 access.
        _grantedAccessVersion =
            (json['access_version'] as num?)?.toInt() ?? (_enabled ? 1 : 0);
        _lastSyncedAt = DateTime.tryParse(
          '${json['last_synced_at']}',
        )?.toLocal();
        _importedIds = [
          for (final id in json['imported_ids'] as List? ?? const []) '$id',
        ];
      } catch (_) {
        // A damaged setting just means starting over with sync off.
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({
        'enabled': _enabled,
        'access_version': _grantedAccessVersion,
        'last_synced_at': _lastSyncedAt?.toUtc().toIso8601String(),
        'imported_ids': _importedIds,
      }),
    );
  }

  Future<HealthAvailability> checkAvailability() async {
    try {
      _availability = await _store.availability();
    } catch (_) {
      _availability = HealthAvailability.unsupported;
    }
    notifyListeners();
    return _availability!;
  }

  Future<void> openInstall() => _store.openInstall();

  /// Asks for access and turns sync on. False when the health app isn't
  /// available or the user backed out of the permission sheet.
  Future<bool> turnOn() async {
    await initialize();
    final availability = await checkAvailability();
    if (availability != HealthAvailability.available) return false;
    final bool granted;
    try {
      granted = await _store.requestAccess();
    } catch (_) {
      return false;
    }
    if (!granted) return false;
    _enabled = true;
    _grantedAccessVersion = accessVersion;
    _lastError = null;
    await _save();
    notifyListeners();
    return true;
  }

  Future<void> turnOff() async {
    await initialize();
    _enabled = false;
    _activeKcal = null;
    _steps = null;
    _workouts = null;
    _todayDay = null;
    await _save();
    notifyListeners();
  }

  /// Brings in new weigh-ins and refreshes today's active calories.
  ///
  /// [knownWeights] returns the weights already logged, and [logWeight]
  /// saves one, so this class doesn't need to know about the API.
  Future<HealthSyncResult> syncNow({
    required Future<List<KnownWeight>> Function() knownWeights,
    required Future<void> Function(double weightKg, DateTime recordedAt)
    logWeight,
  }) {
    return _inFlight ??= _sync(
      knownWeights: knownWeights,
      logWeight: logWeight,
    ).whenComplete(() => _inFlight = null);
  }

  /// [syncNow], but only when sync is on and the last one was a while ago.
  /// Never throws. Null when it didn't run.
  Future<HealthSyncResult?> syncIfDue({
    required Future<List<KnownWeight>> Function() knownWeights,
    required Future<void> Function(double weightKg, DateTime recordedAt)
    logWeight,
  }) async {
    await initialize();
    if (!_enabled) return null;
    final last = _lastSyncedAt;
    final now = _clock();
    if (last != null &&
        now.difference(last) < autoSyncEvery &&
        activeCaloriesToday != null) {
      return null;
    }
    try {
      return await syncNow(knownWeights: knownWeights, logWeight: logWeight);
    } catch (_) {
      return null;
    }
  }

  Future<HealthSyncResult> _sync({
    required Future<List<KnownWeight>> Function() knownWeights,
    required Future<void> Function(double weightKg, DateTime recordedAt)
    logWeight,
  }) async {
    await initialize();
    if (!_enabled) return const HealthSyncResult(importedWeights: 0);
    _syncing = true;
    _lastError = null;
    notifyListeners();
    try {
      await _askForNewAccess();
      final now = _clock();
      final last = _lastSyncedAt;
      final from = last == null
          ? now.subtract(firstSyncWindow)
          : last.subtract(overlap);

      final samples = await _store.readWeights(from, now);
      final fresh = samples
          .where((sample) => !_isOwn(sample))
          .where((sample) => !_importedIds.contains(sample.id))
          .toList();

      var imported = 0;
      if (fresh.isNotEmpty) {
        final known = [...await knownWeights()];
        fresh.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
        for (final sample in fresh) {
          if (!_alreadyLogged(sample, known)) {
            await logWeight(_roundKg(sample.weightKg), sample.recordedAt);
            known.add((
              weightKg: sample.weightKg,
              recordedAt: sample.recordedAt,
            ));
            imported++;
          }
          _rememberImported(sample.id);
          // Save as we go, so a failure halfway doesn't import twice.
          await _save();
        }
      }

      await _refreshToday(now);
      _lastSyncedAt = now;
      await _save();
      return HealthSyncResult(importedWeights: imported);
    } catch (error) {
      _lastError = 'Couldn\'t sync with ${platform.label}. Try again later.';
      rethrow;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  /// Shows the permission sheet once for data types added since the user
  /// turned sync on. Sync carries on whatever they choose.
  Future<void> _askForNewAccess() async {
    if (_grantedAccessVersion >= accessVersion) return;
    try {
      await _store.requestAccess();
    } catch (_) {}
    _grantedAccessVersion = accessVersion;
    await _save();
  }

  Future<void> _refreshToday(DateTime now) async {
    final midnight = DateTime(now.year, now.month, now.day);
    double? active;
    int? steps;
    List<HealthWorkout>? workouts;
    try {
      active = await _store.activeCalories(midnight, now) ?? 0;
    } catch (_) {}
    try {
      steps = await _store.steps(midnight, now) ?? 0;
    } catch (_) {}
    try {
      workouts = List.unmodifiable(await _store.workouts(midnight, now));
    } catch (_) {}
    // Weight still synced if these failed; Home keeps the last figures.
    if (active == null && steps == null && workouts == null) return;
    if (_todayDay == null || !_isSameDay(_todayDay!, now)) {
      _activeKcal = null;
      _steps = null;
      _workouts = null;
    }
    _activeKcal = active ?? _activeKcal;
    _steps = steps ?? _steps;
    _workouts = workouts ?? _workouts;
    _todayDay = now;
  }

  /// The last [days] days of activity, oldest first, ending today, with
  /// workouts logged by hand added in. With sync off only those are there.
  /// Today's health figures also refresh what Home shows.
  Future<List<ActivityDay>> fetchRecentActivity({int days = 7}) async {
    await initialize();
    await manual.initialize();
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(today.year, today.month, today.day - (days - 1));
    final dates = [
      for (var i = 0; i < days; i++)
        DateTime(first.year, first.month, first.day + i),
    ];

    if (!_enabled) {
      return List.unmodifiable([
        for (final day in dates)
          ActivityDay(
            date: day,
            activeKcal: manual.caloriesOn(day),
            workouts: manual.onDay(day),
          ),
      ]);
    }

    Future<T> orElse<T>(Future<T> Function() load, T fallback) async {
      try {
        return await load();
      } catch (_) {
        return fallback;
      }
    }

    final results = await Future.wait([
      orElse(() => _store.dailyActiveCalories(first, now), const {}),
      orElse(() => _store.dailySteps(first, now), const {}),
    ]);
    final kcal = results[0];
    final steps = results[1];
    final workouts = await orElse(
      () => _store.workouts(first, now),
      const <HealthWorkout>[],
    );

    final byDay = <DateTime, List<HealthWorkout>>{};
    for (final workout in workouts) {
      final start = workout.start.toLocal();
      byDay
          .putIfAbsent(DateTime(start.year, start.month, start.day), () => [])
          .add(workout);
    }

    _activeKcal = kcal[today] ?? 0;
    _steps = steps[today]?.round() ?? 0;
    _workouts = List.unmodifiable(byDay[today] ?? const []);
    _todayDay = now;
    notifyListeners();

    return List.unmodifiable([
      for (final day in dates)
        if ((kcal[day], manual.caloriesOn(day)) case (
          final health,
          final logged,
        ))
          ActivityDay(
            date: day,
            activeKcal: health == null && logged == null
                ? null
                : (health ?? 0) + (logged ?? 0),
            steps: steps[day]?.round(),
            workouts: _merge(
              List.unmodifiable(byDay[day] ?? const []),
              manual.onDay(day),
            ),
          ),
    ]);
  }

  /// Sends a weight logged in the app to the health app. Never throws: the
  /// weight is already saved here, and Health is a copy.
  Future<void> exportWeight(double weightKg, DateTime recordedAt) async {
    await initialize();
    if (!_enabled) return;
    try {
      await _store.writeWeight(weightKg, recordedAt);
    } catch (_) {}
  }

  bool _isOwn(HealthWeightSample sample) =>
      ownSourceIds.contains(sample.sourceId) ||
      sample.sourceName == 'MyHealthTrackr';

  static bool _alreadyLogged(
    HealthWeightSample sample,
    List<KnownWeight> known,
  ) {
    for (final entry in known) {
      final sameWeight =
          (entry.weightKg - _roundKg(sample.weightKg)).abs() < 0.06;
      final gap = entry.recordedAt.difference(sample.recordedAt).abs();
      if (sameWeight && gap <= sameWeighInWindow) return true;
    }
    return false;
  }

  void _rememberImported(String id) {
    if (id.isEmpty) return;
    _importedIds = [..._importedIds, id];
    if (_importedIds.length > _maxRememberedIds) {
      _importedIds = _importedIds.sublist(
        _importedIds.length - _maxRememberedIds,
      );
    }
  }

  /// Scales report weights like 81.64999; the app works in tenths.
  static double _roundKg(double kg) => (kg * 10).roundToDouble() / 10;

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @visibleForTesting
  bool get isLoaded => _loaded;
}
