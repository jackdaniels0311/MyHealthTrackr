import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Owns the user's reminder settings, the reminders queued on the phone and
/// the list shown on the Notifications page.
///
/// Reminders are queued a few days ahead as one-off notifications rather than
/// as a repeating alarm, so that today's reminder can be dropped once the
/// user has already done the thing (logged lunch, hit their water goal, and
/// so on). Each time the app opens, reminders that have fired since the last
/// visit move onto the Notifications page and the queue is topped up.
class ReminderService extends ChangeNotifier {
  ReminderService({
    required ReminderScheduler scheduler,
    DateTime Function()? clock,
  }) : _scheduler = scheduler,
       _clock = clock ?? DateTime.now;

  /// The app-wide instance. Tests can replace it.
  static ReminderService instance = ReminderService(
    scheduler: LocalReminderScheduler(),
  );

  /// Days of reminders kept queued on the phone. iOS keeps at most 64: with
  /// every reminder on (three meals, three water times and a weekly
  /// weigh-in) eight days is 50 at most.
  static const int daysAhead = 8;

  /// Notifications older than this drop off the Notifications page.
  static const Duration keepFor = Duration(days: 14);

  static const _settingsKey = 'reminders.settings.v1';
  static const _scheduledKey = 'reminders.scheduled.v1';
  static const _inboxKey = 'reminders.inbox.v1';

  final ReminderScheduler _scheduler;
  final DateTime Function() _clock;

  Map<ReminderKind, ReminderSetting> _settings = {
    for (final kind in ReminderKind.values)
      kind: ReminderSetting.defaultFor(kind),
  };
  List<ScheduledReminder> _scheduled = const [];
  List<AppNotification> _inbox = const [];
  Set<ReminderKind> _doneToday = const {};
  DateTime? _doneTodayDate;
  bool? _permissionGranted;
  bool _active = false;
  bool _loaded = false;
  Future<void>? _loading;
  Future<void> _pending = Future.value();

  /// Called with the reminder kind when the user taps a notification.
  void Function(ReminderKind? kind)? onNotificationOpened;
  ReminderKind? _openedBeforeListener;
  bool _openedPendingDelivery = false;

  List<ReminderSetting> get settings => [
    for (final kind in ReminderKind.values) _settings[kind]!,
  ];

  ReminderSetting settingFor(ReminderKind kind) => _settings[kind]!;

  bool get anyEnabled => _settings.values.any((setting) => setting.enabled);

  /// Newest first.
  List<AppNotification> get notifications => _inbox;

  int get unreadCount => _inbox.where((item) => !item.read).length;

  /// Upcoming reminders, soonest first.
  List<ScheduledReminder> get upcoming => _scheduled
      .where((reminder) => reminder.at.isAfter(_clock()))
      .toList(growable: false);

  /// Whether notifications are allowed on this phone. Null until checked.
  bool? get permissionGranted => _permissionGranted;

  /// Loads saved state and sets up the scheduler. Safe to call more than once.
  Future<void> initialize() => _loading ??= _initialize();

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _settings = {
      for (final kind in ReminderKind.values)
        kind: ReminderSetting.defaultFor(kind),
    };
    for (final raw in _decodeList(prefs.getString(_settingsKey))) {
      final setting = ReminderSetting.fromJson(raw);
      if (setting != null) _settings[setting.kind] = setting;
    }
    _scheduled =
        _decodeList(prefs.getString(_scheduledKey))
            .map(ScheduledReminder.fromJson)
            .whereType<ScheduledReminder>()
            .toList()
          ..sort((a, b) => a.at.compareTo(b.at));
    _inbox =
        _decodeList(
            prefs.getString(_inboxKey),
          ).map(AppNotification.fromJson).whereType<AppNotification>().toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    _loaded = true;

    try {
      await _scheduler.initialize(onOpened: _handleOpened);
      _permissionGranted = await _scheduler.permissionGranted();
    } catch (error) {
      debugPrint('Reminders unavailable: $error');
    }
    _collectDelivered();
    notifyListeners();
  }

  /// Turns reminders on for a signed-in user and tops up the queue.
  Future<void> activate() async {
    _active = true;
    await refresh();
  }

  /// Stops all reminders, for example when the user signs out. Settings and
  /// the Notifications page are kept for next time.
  Future<void> deactivate() async {
    _active = false;
    await initialize();
    await _serialised(() async {
      _collectDelivered();
      _scheduled = const [];
      await _cancelAllQuietly();
      await _save();
    });
    notifyListeners();
  }

  /// Tells the service what the user has already done today, so today's
  /// reminders for those things are skipped.
  Future<void> updateTodayProgress(Set<ReminderKind> done) async {
    final today = _dateOnly(_clock());
    final unchanged =
        _doneTodayDate == today &&
        done.length == _doneToday.length &&
        done.containsAll(_doneToday);
    if (unchanged) return;
    _doneToday = Set.unmodifiable(done);
    _doneTodayDate = today;
    await refresh();
  }

  /// Moves fired reminders onto the Notifications page and re-queues the
  /// next [daysAhead] days.
  Future<void> refresh() async {
    await initialize();
    await _serialised(() async {
      _collectDelivered();
      try {
        _permissionGranted = await _scheduler.permissionGranted();
      } catch (_) {}
      await _reschedule();
      await _save();
    });
    notifyListeners();
  }

  Future<void> updateSetting(ReminderSetting setting) async {
    await initialize();
    _settings[setting.kind] = setting;
    notifyListeners();
    await refresh();
  }

  /// Asks for notification permission. Returns whether it is granted.
  Future<bool> requestPermission() async {
    await initialize();
    var granted = false;
    try {
      granted = await _scheduler.requestPermission();
    } catch (_) {}
    _permissionGranted = granted;
    notifyListeners();
    return granted;
  }

  Future<void> openSystemSettings() async {
    try {
      await _scheduler.openSettings();
    } catch (_) {}
  }

  Future<void> markRead(String id) async {
    _inbox = [
      for (final item in _inbox)
        item.id == id ? item.copyWith(read: true) : item,
    ];
    notifyListeners();
    await _serialised(_save);
  }

  Future<void> markAllRead() async {
    if (unreadCount == 0) return;
    _inbox = [for (final item in _inbox) item.copyWith(read: true)];
    notifyListeners();
    await _serialised(_save);
  }

  Future<void> remove(String id) async {
    _inbox = _inbox.where((item) => item.id != id).toList(growable: false);
    notifyListeners();
    await _serialised(_save);
  }

  Future<void> clearAll() async {
    _inbox = const [];
    notifyListeners();
    await _serialised(_save);
  }

  /// Hands over a notification tap that happened before anyone listened,
  /// such as the tap that launched the app.
  ReminderKind? takeLaunchNotification() {
    if (!_openedPendingDelivery) return null;
    _openedPendingDelivery = false;
    return _openedBeforeListener;
  }

  void _handleOpened(String? payload) {
    final kind = ReminderKindInfo.fromName(payload);
    if (_loaded) {
      _collectDelivered();
      if (kind != null) {
        // The tapped reminder has been seen.
        final latest = _inbox.where((item) => item.kind == kind).firstOrNull;
        if (latest != null) {
          _inbox = [
            for (final item in _inbox)
              item.id == latest.id ? item.copyWith(read: true) : item,
          ];
        }
      }
      unawaited(_serialised(_save));
      notifyListeners();
    }
    final listener = onNotificationOpened;
    if (listener != null) {
      listener(kind);
    } else {
      _openedBeforeListener = kind;
      _openedPendingDelivery = true;
    }
  }

  /// Moves reminders whose time has passed onto the Notifications page.
  void _collectDelivered() {
    final now = _clock();
    final fired = _scheduled.where((reminder) => !reminder.at.isAfter(now));
    if (fired.isNotEmpty) {
      final known = {for (final item in _inbox) item.id};
      final added = [
        for (final reminder in fired)
          if (!known.contains(
            AppNotification.idFor(
              reminder.kind,
              reminder.at,
              slot: reminder.slot,
            ),
          ))
            AppNotification.fromReminder(reminder),
      ];
      _inbox = [...added, ..._inbox];
      _scheduled = _scheduled
          .where((reminder) => reminder.at.isAfter(now))
          .toList(growable: false);
    }
    final cutoff = now.subtract(keepFor);
    _inbox = _inbox.where((item) => item.at.isAfter(cutoff)).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
  }

  Future<void> _reschedule() async {
    await _cancelAllQuietly();
    if (!_active) {
      _scheduled = const [];
      return;
    }

    final planned = planReminders(
      settings: settings,
      now: _clock(),
      doneToday: _doneTodayDate == _dateOnly(_clock()) ? _doneToday : const {},
      days: daysAhead,
    );

    final scheduled = <ScheduledReminder>[];
    for (final reminder in planned) {
      try {
        await _scheduler.schedule(
          id: reminder.id,
          at: reminder.at,
          title: reminder.kind.title,
          body: reminder.kind.body,
          payload: reminder.kind.name,
        );
        scheduled.add(reminder);
      } catch (error) {
        debugPrint('Could not schedule ${reminder.kind.name}: $error');
      }
    }
    _scheduled = scheduled;
  }

  /// Works out which reminders should be queued from [now] onwards.
  @visibleForTesting
  static List<ScheduledReminder> planReminders({
    required List<ReminderSetting> settings,
    required DateTime now,
    required Set<ReminderKind> doneToday,
    required int days,
  }) {
    final today = _dateOnly(now);
    final planned = <ScheduledReminder>[];
    for (final setting in settings) {
      if (!setting.enabled) continue;
      for (var offset = 0; offset < days; offset++) {
        final day = DateTime(today.year, today.month, today.day + offset);
        if (setting.kind.isWeekly && day.weekday != setting.weekday) continue;
        if (offset == 0 && doneToday.contains(setting.kind)) continue;
        for (final (slot, time) in setting.times.indexed) {
          final at = DateTime(
            day.year,
            day.month,
            day.day,
            time.hour,
            time.minute,
          );
          if (!at.isAfter(now)) continue;
          planned.add(
            ScheduledReminder(
              id: _notificationId(setting.kind, day, slot),
              kind: setting.kind,
              at: at,
              slot: slot,
            ),
          );
        }
      }
    }
    planned.sort((a, b) => a.at.compareTo(b.at));
    return planned;
  }

  /// A stable id per reminder and day, so re-queuing replaces rather than
  /// duplicates.
  static int _notificationId(ReminderKind kind, DateTime day, int slot) {
    final dayNumber =
        DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    return slot * 1000000 + (kind.index + 1) * 100000 + dayNumber % 100000;
  }

  Future<void> _cancelAllQuietly() async {
    try {
      await _scheduler.cancelAll();
    } catch (_) {}
  }

  Future<void> _save() async {
    if (!_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _settingsKey,
      jsonEncode([for (final setting in settings) setting.toJson()]),
    );
    await prefs.setString(
      _scheduledKey,
      jsonEncode([for (final reminder in _scheduled) reminder.toJson()]),
    );
    await prefs.setString(
      _inboxKey,
      jsonEncode([for (final item in _inbox) item.toJson()]),
    );
  }

  /// Runs [action] after any earlier one finishes, so two refreshes never
  /// interleave their cancel and schedule calls.
  Future<void> _serialised(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((_) {});
    return next;
  }

  static List<Object?> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}
