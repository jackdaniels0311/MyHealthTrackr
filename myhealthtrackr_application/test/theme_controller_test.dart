import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/appearance_page.dart';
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
