import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';

/// The things the app can remind the user to do.
enum ReminderKind { breakfast, lunch, dinner, water, weighIn }

extension ReminderKindInfo on ReminderKind {
  String get label => switch (this) {
    ReminderKind.breakfast => 'Breakfast',
    ReminderKind.lunch => 'Lunch',
    ReminderKind.dinner => 'Dinner',
    ReminderKind.water => 'Water',
    ReminderKind.weighIn => 'Weigh-in',
  };

  /// The diary meal type this reminder is about, if it is a meal.
  String? get mealType => switch (this) {
    ReminderKind.breakfast => 'Breakfast',
    ReminderKind.lunch => 'Lunch',
    ReminderKind.dinner => 'Dinner',
    _ => null,
  };

  String get title => switch (this) {
    ReminderKind.breakfast => 'Log your breakfast',
    ReminderKind.lunch => 'Lunch check-in',
    ReminderKind.dinner => 'Log your dinner',
    ReminderKind.water => 'Time for some water',
    ReminderKind.weighIn => 'Weekly weigh-in',
  };

  String get body => switch (this) {
    ReminderKind.breakfast =>
      'Add what you had this morning to keep today on track.',
    ReminderKind.lunch =>
      "Haven't logged lunch yet? Add it now while it's fresh.",
    ReminderKind.dinner => 'Add dinner to finish off today\'s diary.',
    ReminderKind.water =>
      "You're still short of today's water goal. Log a glass.",
    ReminderKind.weighIn =>
      'Step on the scale and log your weight to keep your trend up to date.',
  };

  IconData get icon => switch (this) {
    ReminderKind.breakfast => AppIcons.wbSunnyOutlined,
    ReminderKind.lunch => AppIcons.lunchDiningOutlined,
    ReminderKind.dinner => AppIcons.dinnerDiningOutlined,
    ReminderKind.water => AppIcons.waterDropRounded,
    ReminderKind.weighIn => AppIcons.monitorWeightOutlined,
  };

  Color get colour => switch (this) {
    ReminderKind.breakfast => AppColours.mealBreakfast,
    ReminderKind.lunch => AppColours.mealLunch,
    ReminderKind.dinner => AppColours.mealDinner,
    ReminderKind.water => AppColours.accentHydration,
    ReminderKind.weighIn => AppColours.accentPink,
  };

  /// Weekly reminders fire on one weekday; the rest fire every day.
  bool get isWeekly => this == ReminderKind.weighIn;

  /// How many times a day this reminder can go off. Water can be spread
  /// across the day; everything else goes off once.
  int get maxTimesPerDay => this == ReminderKind.water ? 3 : 1;

  static ReminderKind? fromName(String? name) {
    for (final kind in ReminderKind.values) {
      if (kind.name == name) return kind;
    }
    return null;
  }
}

/// One reminder's on/off state and time of day.
@immutable
class ReminderSetting {
  const ReminderSetting({
    required this.kind,
    required this.enabled,
    required this.time,
    this.weekday = DateTime.monday,
    this.extraTimes = const [],
  });

  final ReminderKind kind;
  final bool enabled;

  /// The first time of day it goes off.
  final TimeOfDay time;

  /// Later times on the same day, earliest first. Only reminders whose
  /// [ReminderKindInfo.maxTimesPerDay] is above one have any.
  final List<TimeOfDay> extraTimes;

  /// Every time of day it goes off, earliest first.
  List<TimeOfDay> get times => [time, ...extraTimes];

  /// Sets every time of day at once. Duplicates are dropped, the rest are
  /// sorted, and anything past [ReminderKindInfo.maxTimesPerDay] is ignored.
  /// [times] must not be empty.
  ReminderSetting withTimes(List<TimeOfDay> times) {
    final sorted = sortedUniqueTimes(times).take(kind.maxTimesPerDay).toList();
    return ReminderSetting(
      kind: kind,
      enabled: enabled,
      time: sorted.first,
      weekday: weekday,
      extraTimes: List.unmodifiable(sorted.skip(1)),
    );
  }

  static List<TimeOfDay> sortedUniqueTimes(Iterable<TimeOfDay> times) {
    final byMinute = <int, TimeOfDay>{
      for (final time in times) time.hour * 60 + time.minute: time,
    };
    final keys = byMinute.keys.toList()..sort();
    return [for (final key in keys) byMinute[key]!];
  }

  /// [DateTime.monday] to [DateTime.sunday]. Only used by weekly reminders.
  final int weekday;

  static ReminderSetting defaultFor(ReminderKind kind) => switch (kind) {
    ReminderKind.breakfast => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 9, minute: 0),
    ),
    ReminderKind.lunch => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 13, minute: 0),
    ),
    ReminderKind.dinner => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 19, minute: 0),
    ),
    ReminderKind.water => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 15, minute: 0),
    ),
    ReminderKind.weighIn => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 8, minute: 0),
      weekday: DateTime.monday,
    ),
  };

  /// [time] replaces the first time of day; any later ones are kept.
  ReminderSetting copyWith({bool? enabled, TimeOfDay? time, int? weekday}) {
    final updated = ReminderSetting(
      kind: kind,
      enabled: enabled ?? this.enabled,
      time: this.time,
      weekday: weekday ?? this.weekday,
      extraTimes: extraTimes,
    );
    return time == null ? updated : updated.withTimes([time, ...extraTimes]);
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'enabled': enabled,
    'hour': time.hour,
    'minute': time.minute,
    'weekday': weekday,
    if (extraTimes.isNotEmpty)
      'extra_times': [
        for (final extra in extraTimes)
          {'hour': extra.hour, 'minute': extra.minute},
      ],
  };

  static ReminderSetting? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ReminderKindInfo.fromName(json['kind'] as String?);
    if (kind == null) return null;
    final fallback = defaultFor(kind);
    final hour = json['hour'];
    final minute = json['minute'];
    final weekday = json['weekday'];
    final extras = <TimeOfDay>[
      if (json['extra_times'] case final List list)
        for (final item in list)
          if (item case {'hour': final int h, 'minute': final int m})
            TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59)),
    ];
    final setting = ReminderSetting(
      kind: kind,
      enabled: json['enabled'] == true,
      time: hour is int && minute is int
          ? TimeOfDay(hour: hour.clamp(0, 23), minute: minute.clamp(0, 59))
          : fallback.time,
      weekday: weekday is int && weekday >= 1 && weekday <= 7
          ? weekday
          : fallback.weekday,
    );
    return extras.isEmpty
        ? setting
        : setting.withTimes([...setting.times, ...extras]);
  }
}

/// A reminder that has been handed to the phone to show at [at].
@immutable
class ScheduledReminder {
  const ScheduledReminder({
    required this.id,
    required this.kind,
    required this.at,
    this.slot = 0,
  });

  final int id;
  final ReminderKind kind;
  final DateTime at;

  /// Which of the day's times this is, from 0. Only water has more than one.
  final int slot;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'at': at.toIso8601String(),
    if (slot > 0) 'slot': slot,
  };

  static ScheduledReminder? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ReminderKindInfo.fromName(json['kind'] as String?);
    final at = DateTime.tryParse(json['at'] as String? ?? '');
    final id = json['id'];
    if (kind == null || at == null || id is! int) return null;
    final slot = json['slot'];
    return ScheduledReminder(
      id: id,
      kind: kind,
      at: at,
      slot: slot is int && slot > 0 ? slot : 0,
    );
  }
}

/// One entry on the Notifications page.
@immutable
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.at,
    this.read = false,
  });

  /// Stable per reminder and day, so the same reminder is never listed twice.
  final String id;
  final ReminderKind kind;
  final String title;
  final String body;
  final DateTime at;
  final bool read;

  factory AppNotification.fromReminder(ScheduledReminder reminder) {
    return AppNotification(
      id: idFor(reminder.kind, reminder.at, slot: reminder.slot),
      kind: reminder.kind,
      title: reminder.kind.title,
      body: reminder.kind.body,
      at: reminder.at,
    );
  }

  static String idFor(ReminderKind kind, DateTime at, {int slot = 0}) =>
      '${kind.name}-${at.year}-${at.month}-${at.day}'
      '${slot > 0 ? '-$slot' : ''}';

  AppNotification copyWith({bool? read}) => AppNotification(
    id: id,
    kind: kind,
    title: title,
    body: body,
    at: at,
    read: read ?? this.read,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'body': body,
    'at': at.toIso8601String(),
    'read': read,
  };

  static AppNotification? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ReminderKindInfo.fromName(json['kind'] as String?);
    final at = DateTime.tryParse(json['at'] as String? ?? '');
    final id = json['id'];
    if (kind == null || at == null || id is! String) return null;
    return AppNotification(
      id: id,
      kind: kind,
      title: json['title'] as String? ?? kind.title,
      body: json['body'] as String? ?? kind.body,
      at: at,
      read: json['read'] == true,
    );
  }
}
