import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Where reminders are delivered from.
///
/// Today that is the phone itself ([LocalReminderScheduler]), because push
/// through APNs needs a paid Apple Developer account. A server-driven
/// scheduler (Firebase Cloud Messaging) can implement this same interface
/// later without changing the reminder settings or the Notifications page.
abstract class ReminderScheduler {
  /// Sets the scheduler up. [onOpened] is called with a notification's
  /// payload when the user taps it, including when the tap launched the app.
  Future<void> initialize({required void Function(String? payload) onOpened});

  /// Whether the user currently allows notifications. Null when unknown.
  Future<bool?> permissionGranted();

  /// Asks the user to allow notifications. Returns whether they are allowed.
  Future<bool> requestPermission();

  /// Opens the system settings page for this app's notifications.
  Future<void> openSettings();

  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
  });

  Future<void> cancelAll();
}

/// Schedules reminders as local notifications on the device.
class LocalReminderScheduler implements ReminderScheduler {
  LocalReminderScheduler({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;

  static const _androidChannel = AndroidNotificationDetails(
    'reminders',
    'Reminders',
    channelDescription: 'Nudges to log meals, water and your weight.',
    importance: Importance.high,
    priority: Priority.high,
  );

  static const _details = NotificationDetails(
    android: _androidChannel,
    iOS: DarwinNotificationDetails(threadIdentifier: 'reminders'),
  );

  @override
  Future<void> initialize({
    required void Function(String? payload) onOpened,
  }) async {
    if (_ready || kIsWeb) return;
    tz_data.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Unknown zone name: fall back to UTC offsets, which still fire at the
      // right wall-clock time until the clocks change.
    }

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // Permission is asked for when the user turns a reminder on, not at
        // launch.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) =>
          onOpened(response.payload),
    );
    _ready = true;

    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      onOpened(launch?.notificationResponse?.payload);
    }
  }

  @override
  Future<bool?> permissionGranted() async {
    if (!_ready) return null;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      final options = await ios.checkPermissions();
      return options?.isEnabled;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) return android.areNotificationsEnabled();
    return null;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    return false;
  }

  @override
  Future<void> openSettings() async {
    if (!_ready) return;
    await _plugin.openAppNotificationSettings();
  }

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
  }) async {
    if (!_ready) return;
    await _plugin.zonedSchedule(
      id: id,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
      payload: payload,
    );
  }

  @override
  Future<void> cancelAll() async {
    if (!_ready) return;
    await _plugin.cancelAllPendingNotifications();
  }
}
