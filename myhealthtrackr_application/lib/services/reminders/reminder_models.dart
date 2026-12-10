import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';

/// The things the app can remind the user to do.
///
/// New kinds go at the end: the order feeds notification ids.
enum ReminderKind {
  breakfast,
  lunch,
  dinner,
  water,
  weighIn,
  water2,
  water3,
  weeklySummary,
}

extension ReminderKindInfo on ReminderKind {
  String get label => switch (this) {
    ReminderKind.breakfast => 'Breakfast',
    ReminderKind.lunch => 'Lunch',
    ReminderKind.dinner => 'Dinner',
    ReminderKind.water => 'Water',
    ReminderKind.weighIn => 'Weigh-in',
    ReminderKind.water2 => 'Second water',
    ReminderKind.water3 => 'Third water',
    ReminderKind.weeklySummary => 'Weekly summary',
  };

  /// The water reminders, in order. Up to three can be on at once.
  static const List<ReminderKind> waterKinds = [
    ReminderKind.water,
    ReminderKind.water2,
    ReminderKind.water3,
  ];

  bool get isWater => waterKinds.contains(this);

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
    ReminderKind.water ||
    ReminderKind.water2 ||
    ReminderKind.water3 => 'Time for some water',
    ReminderKind.weighIn => 'Weekly weigh-in',
    ReminderKind.weeklySummary => 'Your week is ready',
  };

  String get body => switch (this) {
    ReminderKind.breakfast =>
      'Add what you had this morning to keep today on track.',
    ReminderKind.lunch =>
      "Haven't logged lunch yet? Add it now while it's fresh.",
    ReminderKind.dinner => 'Add dinner to finish off today\'s diary.',
    ReminderKind.water || ReminderKind.water2 || ReminderKind.water3 =>
      "You're still short of today's water goal. Log a glass.",
    ReminderKind.weighIn =>
      'Step on the scale and log your weight to keep your trend up to date.',
    ReminderKind.weeklySummary =>
      'See your averages, streak and weight change for the week.',
  };

  IconData get icon => switch (this) {
    ReminderKind.breakfast => AppIcons.wbSunnyOutlined,
    ReminderKind.lunch => AppIcons.lunchDiningOutlined,
    ReminderKind.dinner => AppIcons.dinnerDiningOutlined,
    ReminderKind.water ||
    ReminderKind.water2 ||
    ReminderKind.water3 => AppIcons.waterDropRounded,
    ReminderKind.weighIn => AppIcons.monitorWeightOutlined,
    ReminderKind.weeklySummary => AppIcons.insightsRounded,
  };

  Color get colour => switch (this) {
    ReminderKind.breakfast => AppColours.mealBreakfast,
    ReminderKind.lunch => AppColours.mealLunch,
    ReminderKind.dinner => AppColours.mealDinner,
    ReminderKind.water ||
    ReminderKind.water2 ||
    ReminderKind.water3 => AppColours.accentHydration,
    ReminderKind.weighIn => AppColours.accentPink,
    ReminderKind.weeklySummary => AppColours.primary,
  };

  /// Weekly reminders fire on one weekday; the rest fire every day.
  bool get isWeekly =>
      this == ReminderKind.weighIn || this == ReminderKind.weeklySummary;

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
  });

  final ReminderKind kind;
  final bool enabled;
  final TimeOfDay time;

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
    ReminderKind.water2 => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 11, minute: 0),
    ),
    ReminderKind.water3 => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 18, minute: 0),
    ),
    ReminderKind.weighIn => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 8, minute: 0),
      weekday: DateTime.monday,
    ),
    ReminderKind.weeklySummary => ReminderSetting(
      kind: kind,
      enabled: false,
      time: const TimeOfDay(hour: 19, minute: 0),
      weekday: DateTime.sunday,
    ),
  };

  ReminderSetting copyWith({bool? enabled, TimeOfDay? time, int? weekday}) {
    return ReminderSetting(
      kind: kind,
      enabled: enabled ?? this.enabled,
      time: time ?? this.time,
      weekday: weekday ?? this.weekday,
    );
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'enabled': enabled,
    'hour': time.hour,
    'minute': time.minute,
    'weekday': weekday,
  };

  static ReminderSetting? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ReminderKindInfo.fromName(json['kind'] as String?);
    if (kind == null) return null;
    final fallback = defaultFor(kind);
    final hour = json['hour'];
    final minute = json['minute'];
    final weekday = json['weekday'];
    return ReminderSetting(
      kind: kind,
      enabled: json['enabled'] == true,
      time: hour is int && minute is int
          ? TimeOfDay(hour: hour.clamp(0, 23), minute: minute.clamp(0, 59))
          : fallback.time,
      weekday: weekday is int && weekday >= 1 && weekday <= 7
          ? weekday
          : fallback.weekday,
    );
  }
}

/// A reminder that has been handed to the phone to show at [at].
@immutable
class ScheduledReminder {
  const ScheduledReminder({
    required this.id,
    required this.kind,
    required this.at,
  });

  final int id;
  final ReminderKind kind;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'at': at.toIso8601String(),
  };

  static ScheduledReminder? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ReminderKindInfo.fromName(json['kind'] as String?);
    final at = DateTime.tryParse(json['at'] as String? ?? '');
    final id = json['id'];
    if (kind == null || at == null || id is! int) return null;
    return ScheduledReminder(id: id, kind: kind, at: at);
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
      id: idFor(reminder.kind, reminder.at),
      kind: reminder.kind,
      title: reminder.kind.title,
      body: reminder.kind.body,
      at: reminder.at,
    );
  }

  static String idFor(ReminderKind kind, DateTime at) =>
      '${kind.name}-${at.year}-${at.month}-${at.day}';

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
