import 'package:myhealthtrackr/pages/account_created_page.dart';
import 'package:myhealthtrackr/pages/barcode_scanner_page.dart';
import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/create_account_page.dart';
import 'package:myhealthtrackr/pages/diary_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/meal_recommendation_setup_page.dart';
import 'package:myhealthtrackr/pages/notifications_page.dart';
import 'package:myhealthtrackr/pages/plans_page.dart';
import 'package:myhealthtrackr/pages/profile_page.dart';
import 'package:myhealthtrackr/pages/sign_in_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/pages/weekly_summary_page.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/crash_reporting.dart';
import 'package:myhealthtrackr/services/home_widget_sync.dart';
import 'package:myhealthtrackr/services/offline/offline_cache.dart';
import 'package:myhealthtrackr/services/offline/offline_sync.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/keyboard_dismiss_on_tap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await CrashReporting.start();
  OfflineCache.shared = OfflineCache();
  PendingSyncQueue.shared = PendingSyncQueue();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final AuthController _authController = AuthController();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  OfflineSync? _offlineSync;
  AppLifecycleListener? _lifecycle;
  AuthStatus? _remindersFor;
  bool _openNotificationsWhenSignedIn = false;
  ReminderKind? _openedKind;

  @override
  void initState() {
    super.initState();
    _authController.restoreSession();
    HomeWidgetSync.instance.start();
    _setUpReminders();
    final queue = PendingSyncQueue.shared;
    if (queue != null) {
      final offlineSync = OfflineSync(queue: queue, auth: _authController);
      OfflineSync.shared = offlineSync;
      _offlineSync = offlineSync;
      queue.load().whenComplete(offlineSync.start);
    }
  }

  void _setUpReminders() {
    final reminders = ReminderService.instance;
    reminders.onNotificationOpened = _onNotificationOpened;
    reminders.initialize().then((_) {
      final launched = reminders.takeLaunchNotification();
      if (launched != null || _openNotificationsWhenSignedIn) {
        _onNotificationOpened(launched ?? _openedKind);
      }
    });
    _authController.addListener(_syncRemindersWithAuth);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_authController.isAuthenticated) reminders.refresh();
      },
    );
  }

  /// Reminders only go off while someone is signed in.
  void _syncRemindersWithAuth() {
    final status = _authController.status;
    if (status == _remindersFor || status == AuthStatus.loading) return;
    _remindersFor = status;
    CrashReporting.setUser(
      status == AuthStatus.authenticated
          ? _authController.session?.userId
          : null,
    );
    if (status == AuthStatus.authenticated) {
      ReminderService.instance.activate();
      if (_openNotificationsWhenSignedIn) _onNotificationOpened(_openedKind);
    } else {
      ReminderService.instance.deactivate();
      HomeWidgetSync.instance.signedOut();
    }
  }

  /// Opens the Notifications page when the user taps a reminder, or the
  /// Weekly summary for the weekly summary notification.
  void _onNotificationOpened(ReminderKind? kind) {
    if (!_authController.isAuthenticated) {
      _openNotificationsWhenSignedIn = true;
      _openedKind = kind;
      return;
    }
    _openNotificationsWhenSignedIn = false;
    _openedKind = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _navigatorKey.currentState;
      if (navigator == null) return;
      if (kind == ReminderKind.weeklySummary) {
        navigator.push<void>(
          MaterialPageRoute(builder: (_) => const WeeklySummaryPage()),
        );
      } else {
        navigator.pushNamed(NotificationsPage.routeName);
      }
    });
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _authController.removeListener(_syncRemindersWithAuth);
    ReminderService.instance.onNotificationOpened = null;
    _offlineSync?.dispose();
    if (identical(OfflineSync.shared, _offlineSync)) OfflineSync.shared = null;
    _authController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'MyHealthTrackr',
      builder: (context, child) {
        return KeyboardDismissOnTap(
          child: AuthScope(
            controller: _authController,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: const _AuthGate(),
      routes: {
        StartPage.routeName: (_) => const StartPage(),
        SignInPage.routeName: (_) => const SignInPage(),
        CreateAccountPage.routeName: (_) => const CreateAccountPage(),
        AccountCreatedPage.routeName: (_) =>
            const AccountCreatedPage(email: '', name: ''),
        HomePage.routeName: (_) => const HomePage(),
        DiaryPage.routeName: (_) => const DiaryPage(),
        PlansPage.routeName: (_) => const PlansPage(),
        MealRecommendationSetupPage.routeName: (_) =>
            const MealRecommendationSetupPage(),
        ProfilePage.routeName: (_) => const ProfilePage(),
        NotificationsPage.routeName: (_) => const NotificationsPage(),
        BarcodeScannerPage.routeName: (_) =>
            const BarcodeScannerPage(asTab: true),
      },
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: AppTextStyles.fontFamily,
        colorScheme: const ColorScheme.dark(
          primary: AppColours.primary,
          secondary: AppColours.primary,
          surface: AppColours.secondary,
          onSurface: AppColours.onDark,
          error: AppColours.danger,
        ),
        primaryColor: AppColours.primary,
        scaffoldBackgroundColor: AppColours.background,
        tabBarTheme: const TabBarThemeData(
          indicatorColor: AppColours.primary,
          dividerColor: AppColours.panelBorder,
        ),
        dividerTheme: const DividerThemeData(color: AppColours.panelBorder),
        // Buttons share one shape: 14px corners, 46px tall, semibold label.
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColours.primary,
            foregroundColor: AppColours.onDark,
            minimumSize: const Size(0, 46),
            textStyle: AppTextStyles.button.copyWith(fontSize: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColours.primary,
            foregroundColor: AppColours.onDark,
            elevation: 0,
            minimumSize: const Size(0, 46),
            textStyle: AppTextStyles.button.copyWith(fontSize: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColours.onDark,
            backgroundColor: AppColours.surfaceRaised,
            side: BorderSide.none,
            minimumSize: const Size(0, 46),
            textStyle: AppTextStyles.button.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColours.primary,
            textStyle: AppTextStyles.button.copyWith(fontSize: 15),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColours.inputFill,
          hintStyle: AppTextStyles.bodyMuted.copyWith(
            color: AppColours.textSubtle,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: AppColours.primary),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: AppColours.secondary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: AppColours.secondary,
          showDragHandle: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: AppColours.background,
          surfaceTintColor: AppColours.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleTextStyle: AppTextStyles.title.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: AppColours.primary,
        ),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: AppColours.primary,
          selectionColor: AppColours.primary.withValues(alpha: 0.35),
          selectionHandleColor: AppColours.primary,
        ),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: _NoTransitionsPageTransitionsBuilder(),
            TargetPlatform.iOS: _NoTransitionsPageTransitionsBuilder(),
          },
        ),
      ),
    );
  }
}

class _NoTransitionsPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoTransitionsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final authController = AuthScope.watch(context);

    switch (authController.status) {
      case AuthStatus.loading:
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      case AuthStatus.authenticated:
        return const HomePage();
      case AuthStatus.unauthenticated:
        return const StartPage();
    }
  }
}
