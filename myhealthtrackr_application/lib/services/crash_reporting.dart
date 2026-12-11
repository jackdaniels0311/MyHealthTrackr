import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/firebase_options.dart';

/// Sends crashes and uncaught errors to Firebase Crashlytics.
///
/// Only release builds on iPhone report, since Firebase is only set up for
/// iOS, and debug runs in the simulator would just add noise. Reports carry
/// the API user id so a crash can be matched to an account, never the
/// email or name.
class CrashReporting {
  CrashReporting._();

  static bool _started = false;

  static bool get _supported => !kIsWeb && Platform.isIOS;

  /// Sets up Firebase and Crashlytics and catches uncaught errors. Never
  /// throws: the app runs the same if this fails.
  static Future<void> start() async {
    if (_started || !_supported) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);

      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        previous?.call(details);
        crashlytics.recordFlutterFatalError(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        crashlytics.recordError(error, stack, fatal: true);
        return true;
      };
      _started = true;
    } catch (error) {
      debugPrint('Crash reporting is off: $error');
    }
  }

  /// Ties later reports to the signed-in account, or clears it on sign-out.
  static Future<void> setUser(int? userId) async {
    if (!_started) return;
    try {
      await FirebaseCrashlytics.instance.setUserIdentifier(
        userId == null ? '' : '$userId',
      );
    } catch (_) {}
  }
}
