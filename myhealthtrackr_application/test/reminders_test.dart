import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/notifications_page.dart';
import 'package:myhealthtrackr/pages/reminders_page.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_scheduler.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeScheduler implements ReminderScheduler {
  final Map<int, DateTime> pending = {};
  bool granted = true;
  int permissionRequests = 0;

  @override
  Future<void> initialize({
    required void Function(String? payload) onOpened,
  }) async {}

  @override
  Future<bool?> permissionGranted() async => granted;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    granted = true;
    return granted;
  }

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
  }) async {
    pending[id] = at;
  }

  @override
  Future<void> cancelAll() async => pending.clear();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ReminderSetting on(ReminderKind kind, int hour, {int weekday = 1}) =>
      ReminderSetting(
        kind: kind,
        enabled: true,
        time: TimeOfDay(hour: hour, minute: 0),
        weekday: weekday,
      );

  group('planReminders', () {
    // Wednesday 10 December 2026, 10:30.
    final now = DateTime(2026, 12, 10, 10, 30);

    test('queues each enabled daily reminder for the coming days', () {
      final planned = ReminderService.planReminders(
        settings: [on(ReminderKind.lunch, 13)],
        now: now,
        doneToday: const {},
        days: 3,
      );
      expect(planned.map((r) => r.at), [
        DateTime(2026, 12, 10, 13),
        DateTime(2026, 12, 11, 13),
        DateTime(2026, 12, 12, 13),
      ]);
    });

    test('skips a time that has already passed today', () {
      final planned = ReminderService.planReminders(
        settings: [on(ReminderKind.breakfast, 9)],
        now: now,
        doneToday: const {},
        days: 2,
      );
      expect(planned.single.at, DateTime(2026, 12, 11, 9));
    });

    test('skips today when the user has already done it', () {
      final planned = ReminderService.planReminders(
        settings: [on(ReminderKind.lunch, 13), on(ReminderKind.dinner, 19)],
        now: now,
        doneToday: const {ReminderKind.lunch},
        days: 1,
      );
      expect(planned.map((r) => r.kind), [ReminderKind.dinner]);
    });

    test('weekly weigh-in only falls on its weekday', () {
      final planned = ReminderService.planReminders(
        settings: [on(ReminderKind.weighIn, 8, weekday: DateTime.monday)],
        now: now,
        doneToday: const {},
        days: 10,
      );
      expect(planned.map((r) => r.at), [DateTime(2026, 12, 14, 8)]);
    });

    test('ignores reminders that are off and keeps ids unique', () {
      final planned = ReminderService.planReminders(
        settings: [
          for (final kind in ReminderKind.values)
            ReminderSetting.defaultFor(kind).copyWith(enabled: true),
          ReminderSetting.defaultFor(ReminderKind.water),
        ].where((s) => s.kind != ReminderKind.water).toList(),
        now: now,
        doneToday: const {},
        days: ReminderService.daysAhead,
      );
      expect(planned.any((r) => r.kind == ReminderKind.water), isFalse);
      expect(planned.map((r) => r.id).toSet().length, planned.length);
      expect(planned.length, lessThan(64));
    });

    test('water can go off up to three times a day', () {
      final water = on(ReminderKind.water, 10).withTimes(const [
        TimeOfDay(hour: 16, minute: 0),
        TimeOfDay(hour: 10, minute: 0),
        TimeOfDay(hour: 13, minute: 0),
      ]);
      final planned = ReminderService.planReminders(
        settings: [water],
        now: now,
        doneToday: const {},
        days: 2,
      );
      // 10:00 today has passed; the rest are queued with their own ids.
      expect(planned.map((r) => r.at), [
        DateTime(2026, 12, 10, 13),
        DateTime(2026, 12, 10, 16),
        DateTime(2026, 12, 11, 10),
        DateTime(2026, 12, 11, 13),
        DateTime(2026, 12, 11, 16),
      ]);
      expect(planned.map((r) => r.slot), [1, 2, 0, 1, 2]);
      expect(planned.map((r) => r.id).toSet().length, planned.length);
      final ids = {
        for (final r in planned)
          AppNotification.idFor(r.kind, r.at, slot: r.slot),
      };
      expect(ids.length, planned.length);
    });

    test('hitting the water goal skips all of today\'s water times', () {
      final water = on(ReminderKind.water, 13).withTimes(const [
        TimeOfDay(hour: 13, minute: 0),
        TimeOfDay(hour: 16, minute: 0),
      ]);
      final planned = ReminderService.planReminders(
        settings: [water],
        now: now,
        doneToday: const {ReminderKind.water},
        days: 1,
      );
      expect(planned, isEmpty);
    });

    test('everything on stays under the iOS limit of 64', () {
      final planned = ReminderService.planReminders(
        settings:
            [
                  for (final kind in ReminderKind.values)
                    ReminderSetting.defaultFor(kind).copyWith(enabled: true),
                ]
                .map(
                  (s) => s.kind == ReminderKind.water
                      ? s.withTimes(const [
                          TimeOfDay(hour: 10, minute: 0),
                          TimeOfDay(hour: 14, minute: 0),
                          TimeOfDay(hour: 18, minute: 0),
                        ])
                      : s,
                )
                .toList(),
        now: DateTime(2026, 12, 10, 0, 1),
        doneToday: const {},
        days: ReminderService.daysAhead,
      );
      expect(planned.length, lessThanOrEqualTo(64));
      expect(planned.map((r) => r.id).toSet().length, planned.length);
    });
  });

  group('ReminderSetting times', () {
    test('withTimes sorts, drops duplicates and keeps at most three', () {
      final water = ReminderSetting.defaultFor(ReminderKind.water)
          .withTimes(const [
            TimeOfDay(hour: 18, minute: 0),
            TimeOfDay(hour: 9, minute: 0),
            TimeOfDay(hour: 18, minute: 0),
            TimeOfDay(hour: 12, minute: 0),
            TimeOfDay(hour: 20, minute: 0),
          ]);
      expect(water.times, const [
        TimeOfDay(hour: 9, minute: 0),
        TimeOfDay(hour: 12, minute: 0),
        TimeOfDay(hour: 18, minute: 0),
      ]);
    });

    test('meals only ever have one time', () {
      final lunch = ReminderSetting.defaultFor(ReminderKind.lunch).withTimes(
        const [TimeOfDay(hour: 12, minute: 0), TimeOfDay(hour: 14, minute: 0)],
      );
      expect(lunch.times, const [TimeOfDay(hour: 12, minute: 0)]);
    });

    test('extra water times survive saving', () {
      final water = ReminderSetting.defaultFor(ReminderKind.water)
          .copyWith(enabled: true)
          .withTimes(const [
            TimeOfDay(hour: 11, minute: 15),
            TimeOfDay(hour: 15, minute: 30),
          ]);
      final restored = ReminderSetting.fromJson(water.toJson())!;
      expect(restored.enabled, isTrue);
      expect(restored.times, water.times);
    });

    test('settings saved before extra times still load', () {
      final restored = ReminderSetting.fromJson({
        'kind': 'water',
        'enabled': true,
        'hour': 15,
        'minute': 0,
        'weekday': 1,
      })!;
      expect(restored.times, const [TimeOfDay(hour: 15, minute: 0)]);
    });

    test('changing the first time keeps the others', () {
      final water = ReminderSetting.defaultFor(ReminderKind.water).withTimes(
        const [TimeOfDay(hour: 10, minute: 0), TimeOfDay(hour: 16, minute: 0)],
      );
      final moved = water.copyWith(time: const TimeOfDay(hour: 11, minute: 0));
      expect(moved.times, const [
        TimeOfDay(hour: 11, minute: 0),
        TimeOfDay(hour: 16, minute: 0),
      ]);
    });
  });

  group('ReminderService', () {
    test('fired reminders move to the notifications list as unread', () async {
      var now = DateTime(2026, 12, 10, 12, 0);
      final scheduler = FakeScheduler();
      final service = ReminderService(scheduler: scheduler, clock: () => now);
      await service.activate();
      await service.updateSetting(on(ReminderKind.lunch, 13));
      expect(scheduler.pending, isNotEmpty);
      expect(service.notifications, isEmpty);
      expect(service.upcoming.first.at, DateTime(2026, 12, 10, 13));

      now = DateTime(2026, 12, 10, 13, 5);
      await service.refresh();
      expect(service.notifications.single.kind, ReminderKind.lunch);
      expect(service.unreadCount, 1);

      await service.markAllRead();
      expect(service.unreadCount, 0);
    });

    test('settings and notifications survive a restart', () async {
      var now = DateTime(2026, 12, 10, 12, 0);
      final first = ReminderService(
        scheduler: FakeScheduler(),
        clock: () => now,
      );
      await first.activate();
      await first.updateSetting(on(ReminderKind.dinner, 19));
      now = DateTime(2026, 12, 10, 20, 0);
      await first.refresh();

      final second = ReminderService(
        scheduler: FakeScheduler(),
        clock: () => now,
      );
      await second.initialize();
      expect(second.settingFor(ReminderKind.dinner).enabled, isTrue);
      expect(second.notifications.single.kind, ReminderKind.dinner);
    });

    test('signing out cancels everything queued', () async {
      final scheduler = FakeScheduler();
      final service = ReminderService(
        scheduler: scheduler,
        clock: () => DateTime(2026, 12, 10, 12),
      );
      await service.activate();
      await service.updateSetting(on(ReminderKind.water, 15));
      expect(scheduler.pending, isNotEmpty);

      await service.deactivate();
      expect(scheduler.pending, isEmpty);
      expect(service.upcoming, isEmpty);
    });

    test('logging today drops today\'s reminder', () async {
      final scheduler = FakeScheduler();
      final service = ReminderService(
        scheduler: scheduler,
        clock: () => DateTime(2026, 12, 10, 12),
      );
      await service.activate();
      await service.updateSetting(on(ReminderKind.lunch, 13));
      expect(service.upcoming.first.at.day, 10);

      await service.updateTodayProgress({ReminderKind.lunch});
      expect(service.upcoming.first.at.day, 11);
    });
  });

  group('UI', () {
    Future<ReminderService> serviceWithOneUnread() async {
      var now = DateTime.now().subtract(const Duration(hours: 1));
      final service = ReminderService(
        scheduler: FakeScheduler(),
        clock: () => now,
      );
      await service.activate();
      final at = now.add(const Duration(minutes: 30));
      await service.updateSetting(
        ReminderSetting(
          kind: ReminderKind.breakfast,
          enabled: true,
          time: TimeOfDay(hour: at.hour, minute: at.minute),
        ),
      );
      now = DateTime.now();
      await service.refresh();
      return service;
    }

    testWidgets('bell shows the unread count', (tester) async {
      final service = await tester.runAsync(serviceWithOneUnread);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationBellButton(service: service, onPressed: () {}),
          ),
        ),
      );
      expect(find.text('1'), findsOneWidget);

      await tester.runAsync(service!.markAllRead);
      await tester.pump();
      expect(find.text('1'), findsNothing);
    });

    testWidgets('notifications page lists new notifications', (tester) async {
      final service = await tester.runAsync(serviceWithOneUnread);
      await tester.pumpWidget(
        MaterialApp(home: NotificationsPage(service: service)),
      );
      await tester.pump();
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('Log your breakfast'), findsWidgets);
      expect(
        find.byKey(const ValueKey('notifications-mark-all-read')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('notifications-mark-all-read')),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pump();
      expect(find.text('Earlier'), findsOneWidget);
    });

    testWidgets('empty page offers to set up reminders', (tester) async {
      final service = ReminderService(scheduler: FakeScheduler());
      await tester.runAsync(service.initialize);
      await tester.pumpWidget(
        MaterialApp(home: NotificationsPage(service: service)),
      );
      await tester.pump();
      expect(find.text('No notifications yet'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('notifications-set-up-reminders')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RemindersPage), findsOneWidget);
    });

    testWidgets('turning a reminder on asks for permission', (tester) async {
      final scheduler = FakeScheduler()..granted = false;
      final service = ReminderService(scheduler: scheduler);
      await tester.runAsync(service.initialize);
      await tester.pumpWidget(
        MaterialApp(home: RemindersPage(service: service)),
      );
      await tester.tap(find.byKey(const ValueKey('reminder-switch-lunch')));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pump();
      expect(service.settingFor(ReminderKind.lunch).enabled, isTrue);
      expect(scheduler.permissionRequests, 1);
    });

    testWidgets('pencil opens the time picker', (tester) async {
      final service = ReminderService(scheduler: FakeScheduler());
      await tester.runAsync(service.initialize);
      await tester.pumpWidget(
        MaterialApp(home: RemindersPage(service: service)),
      );
      await tester.tap(find.byKey(const ValueKey('reminder-edit-lunch')));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
    });

    testWidgets('water pencil adds a second time', (tester) async {
      final service = ReminderService(scheduler: FakeScheduler());
      await tester.runAsync(service.initialize);
      await tester.pumpWidget(
        MaterialApp(home: RemindersPage(service: service)),
      );
      await tester.tap(find.byKey(const ValueKey('reminder-edit-water')));
      await tester.pumpAndSettle();
      expect(find.text('Water reminders'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reminder-time-remove-0')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('reminder-times-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reminder-time-1')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reminder-times-save')));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      final water = service.settingFor(ReminderKind.water);
      expect(water.times, const [
        TimeOfDay(hour: 15, minute: 0),
        TimeOfDay(hour: 18, minute: 0),
      ]);
      expect(water.enabled, isTrue);
    });
  });
}
