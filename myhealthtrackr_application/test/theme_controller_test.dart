import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/appearance_page.dart';
import 'package:myhealthtrackr/services/appearance_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppColours.palette = AppPalette.of(AppThemeMode.dark, AccentColour.orange);
  });

  test('starts dark and orange', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await theme.loadLast();
    expect(theme.mode, AppThemeMode.dark);
    expect(theme.accent.id, 'orange');
    expect(AppColours.primary, const Color(0xFFDB5A2C));
    expect(AppColours.background, const Color(0xFF141619));
  });

  test('changing the look swaps the colours and notifies', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    var notified = 0;
    theme.addListener(() => notified++);

    await theme.setMode(AppThemeMode.light);
    expect(AppColours.isDark, isFalse);
    expect(AppColours.background, const Color(0xFFF2F3F5));
    expect(AppColours.onPrimary, const Color(0xFFFFFFFF));

    await theme.setAccent(AccentColour.fromId('teal'));
    expect(AppColours.primary, AccentColour.fromId('teal').colour);
    expect(notified, 2);

    await theme.setAccent(AccentColour.fromId('teal'));
    expect(notified, 2);
  });

  test('each account keeps its own look', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await theme.useAccount(1);
    await theme.setMode(AppThemeMode.light);
    await theme.setAccent(AccentColour.fromId('purple'));
    await Future<void>.delayed(Duration.zero);

    // Someone else signs in on the same phone and picks their own look.
    await theme.useAccount(null);
    await theme.useAccount(2);
    await theme.setMode(AppThemeMode.dark);
    await theme.setAccent(AccentColour.fromId('green'));
    await Future<void>.delayed(Duration.zero);

    await theme.useAccount(null);
    await theme.useAccount(1);
    expect(theme.mode, AppThemeMode.light);
    expect(theme.accent.id, 'purple');

    // A fresh start opens in the last look used.
    final restarted = ThemeController();
    await restarted.loadLast();
    expect(restarted.mode, AppThemeMode.light);
    expect(restarted.accent.id, 'purple');
  });

  test('signed out, the app is dark whatever was picked', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await theme.useAccount(1);
    await theme.setMode(AppThemeMode.light);
    await theme.useAccount(null);
    expect(theme.mode, AppThemeMode.dark);
    expect(AppColours.isDark, isTrue);
    await theme.useAccount(1);
    expect(theme.mode, AppThemeMode.light);
  });

  test('unknown saved values fall back to the defaults', () async {
    SharedPreferences.setMockInitialValues({
      ThemeController.lastKey: '{"mode":"sepia","accent":"gold"}',
    });
    final theme = ThemeController();
    await theme.loadLast();
    expect(theme.mode, AppThemeMode.dark);
    expect(theme.accent.id, 'orange');
  });

  group('saved to the account', () {
    test('a look saved to the account is used on a new device', () async {
      SharedPreferences.setMockInitialValues({});
      final remote = _FakeRemote()
        ..saved[1] = (AppThemeMode.light, AccentColour.fromId('teal'));
      final theme = ThemeController()..remote = remote;
      await theme.loadLast();
      await theme.useAccount(1);
      expect(theme.mode, AppThemeMode.light);
      expect(theme.accent.id, 'teal');
      expect(remote.saves, 0);

      // And kept on the device for a fast, offline start.
      final restarted = ThemeController();
      await restarted.loadLast();
      expect(restarted.mode, AppThemeMode.light);
      expect(restarted.accent.id, 'teal');
    });

    test('an account with no look saved gets this device\'s', () async {
      SharedPreferences.setMockInitialValues({
        ThemeController.userKey(1): '{"mode":"light","accent":"pink"}',
      });
      final remote = _FakeRemote();
      final theme = ThemeController()..remote = remote;
      await theme.useAccount(1);
      expect(remote.saved[1]?.$1, AppThemeMode.light);
      expect(remote.saved[1]?.$2.id, 'pink');
    });

    test('a new account starts dark and orange', () async {
      SharedPreferences.setMockInitialValues({});
      final remote = _FakeRemote();
      final theme = ThemeController()..remote = remote;
      await theme.loadLast();
      await theme.useAccount(1);
      expect(theme.mode, AppThemeMode.dark);
      expect(theme.accent.id, 'orange');
      expect(remote.saved[1]?.$2.id, 'orange');
    });

    test('changes are sent to the account', () async {
      SharedPreferences.setMockInitialValues({});
      final remote = _FakeRemote();
      final theme = ThemeController()..remote = remote;
      await theme.useAccount(1);
      await theme.setMode(AppThemeMode.light);
      await theme.setAccent(AccentColour.fromId('purple'));
      expect(remote.saved[1]?.$1, AppThemeMode.light);
      expect(remote.saved[1]?.$2.id, 'purple');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(ThemeController.unsyncedKey(1)), isNull);
    });

    test('a change made offline is sent later, not overwritten', () async {
      SharedPreferences.setMockInitialValues({});
      final remote = _FakeRemote()
        ..saved[1] = (AppThemeMode.dark, AccentColour.orange);
      final theme = ThemeController()..remote = remote;
      await theme.useAccount(1);

      remote.offline = true;
      await theme.setAccent(AccentColour.fromId('green'));
      expect(theme.accent.id, 'green');
      expect(remote.saved[1]?.$2.id, 'orange');

      // Next launch, back online: the change goes up instead of the
      // account's older look coming down.
      remote.offline = false;
      final restarted = ThemeController()..remote = remote;
      await restarted.loadLast();
      await restarted.useAccount(1);
      expect(restarted.accent.id, 'green');
      expect(remote.saved[1]?.$2.id, 'green');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(ThemeController.unsyncedKey(1)), isNull);
    });

    test('offline, the look on the device is kept', () async {
      SharedPreferences.setMockInitialValues({
        ThemeController.userKey(1): '{"mode":"light","accent":"sky"}',
      });
      final remote = _FakeRemote()..offline = true;
      final theme = ThemeController()..remote = remote;
      await theme.useAccount(1);
      expect(theme.mode, AppThemeMode.light);
      expect(theme.accent.id, 'sky');
    });

    test('a change on another device is picked up on sync', () async {
      SharedPreferences.setMockInitialValues({});
      final remote = _FakeRemote();
      final theme = ThemeController()..remote = remote;
      await theme.useAccount(1);
      remote.saved[1] = (AppThemeMode.light, AccentColour.fromId('indigo'));
      await theme.syncWithAccount();
      expect(theme.mode, AppThemeMode.light);
      expect(theme.accent.id, 'indigo');
    });

    test('reads the API reply', () {
      expect(AccountAppearanceRemote.parse(null), isNull);
      expect(
        AccountAppearanceRemote.parse({'theme_mode': null, 'accent': null}),
        isNull,
      );
      final look = AccountAppearanceRemote.parse({
        'theme_mode': 'light',
        'accent': 'gold',
      });
      expect(look?.$1, AppThemeMode.light);
      expect(look?.$2.id, 'orange');
    });
  });

  testWidgets('the Appearance page switches mode and accent', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await tester.pumpWidget(
      MaterialApp(home: AppearancePage(controller: theme)),
    );

    await tester.tap(find.byKey(const ValueKey('appearance-mode-light')));
    await tester.pump();
    expect(theme.mode, AppThemeMode.light);

    await tester.tap(find.byKey(const ValueKey('appearance-accent-blue')));
    await tester.pump();
    expect(theme.accent.id, 'blue');
    expect(find.text('Blue'), findsOneWidget);
  });
}

class _FakeRemote implements AppearanceRemote {
  final Map<int, (AppThemeMode, AccentColour)> saved = {};
  bool offline = false;
  int saves = 0;

  @override
  Future<(AppThemeMode, AccentColour)?> fetch(int userId) async {
    if (offline) throw Exception('offline');
    return saved[userId];
  }

  @override
  Future<void> save(int userId, AppThemeMode mode, AccentColour accent) async {
    if (offline) throw Exception('offline');
    saves++;
    saved[userId] = (mode, accent);
  }
}
