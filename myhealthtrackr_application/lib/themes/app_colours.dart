import 'package:flutter/material.dart';

/// Dark (the original look, and the default) or Light.
enum AppThemeMode {
  dark('dark', 'Dark'),
  light('light', 'Light');

  const AppThemeMode(this.id, this.label);

  /// Saved in preferences, so never rename one.
  final String id;
  final String label;

  static AppThemeMode fromId(String? id) =>
      values.firstWhere((m) => m.id == id, orElse: () => AppThemeMode.dark);
}

/// A colour the user can pick for the app's main accent: the active tab,
/// main buttons, rings and icons. Orange is the default.
class AccentColour {
  const AccentColour(this.id, this.label, this.colour);

  /// Saved in preferences, so never rename one.
  final String id;
  final String label;
  final Color colour;

  static const orange = AccentColour('orange', 'Orange', Color(0xFFDB5A2C));

  /// Every choice is dark enough for white text on a button, and bright
  /// enough to stand out on the dark page.
  static const List<AccentColour> all = <AccentColour>[
    AccentColour('red', 'Red', Color(0xFFE0393E)),
    orange,
    AccentColour('amber', 'Amber', Color(0xFFC9870A)),
    AccentColour('green', 'Green', Color(0xFF2E9E4F)),
    AccentColour('teal', 'Teal', Color(0xFF13968F)),
    AccentColour('sky', 'Sky', Color(0xFF1A8FC4)),
    AccentColour('blue', 'Blue', Color(0xFF2F74E8)),
    AccentColour('indigo', 'Indigo', Color(0xFF5458D6)),
    AccentColour('purple', 'Purple', Color(0xFF8257E6)),
    AccentColour('pink', 'Pink', Color(0xFFD9417F)),
  ];

  static AccentColour fromId(String? id) =>
      all.firstWhere((a) => a.id == id, orElse: () => orange);
}

/// Every colour the app paints with, for one mode and accent.
@immutable
class AppPalette {
  const AppPalette({
    required this.mode,
    required this.accent,
    required this.background,
    required this.secondary,
    required this.surfaceRaised,
    required this.surfaceTrack,
    required this.onDark,
    required this.textPrimary,
    required this.textMuted,
    required this.textSubtle,
    required this.textFaint,
    required this.textHigh,
    required this.success,
    required this.warning,
    required this.danger,
    required this.accentMeal,
    required this.accentProtein,
    required this.accentSleep,
    required this.accentAlert,
    required this.accentHydration,
    required this.accentFat,
    required this.accentLime,
    required this.accentPink,
    required this.accentGreen,
    required this.activityBurned,
    required this.activitySteps,
    required this.outline,
    required this.panelBorder,
    required this.borderLight,
    required this.dividerLight,
    required this.dividerLightMuted,
    required this.dividerLightSubtle,
    required this.inputFill,
  });

  factory AppPalette.of(AppThemeMode mode, AccentColour accent) =>
      mode == AppThemeMode.light ? _light(accent) : _dark(accent);

  static AppPalette _dark(AccentColour accent) => AppPalette(
    mode: AppThemeMode.dark,
    accent: accent,
    background: const Color(0xFF141619),
    secondary: const Color(0xFF1D2024),
    surfaceRaised: const Color(0xFF262A2F),
    surfaceTrack: const Color(0xFF2B2F34),
    onDark: const Color(0xFFFFFFFF),
    textPrimary: const Color(0xFFF3F5F7),
    textMuted: const Color(0xB3FFFFFF),
    textSubtle: const Color(0xFF8F98A1),
    textFaint: const Color(0x8AFFFFFF),
    textHigh: const Color(0xEBFFFFFF),
    success: const Color(0xFF2ECC71),
    warning: const Color(0xFFF1C40F),
    danger: const Color(0xFFE74C3C),
    accentMeal: const Color(0xFFF2A65A),
    accentProtein: const Color(0xFF4CC99A),
    accentSleep: const Color(0xFF7B93F5),
    accentAlert: const Color(0xFFEE7A7A),
    accentHydration: const Color(0xFF5DA2FF),
    accentFat: const Color(0xFF5DB8F0),
    accentLime: const Color(0xFF9CDE68),
    accentPink: const Color(0xFFE889C4),
    accentGreen: const Color(0xFF76D146),
    activityBurned: const Color(0xFFFF453A),
    activitySteps: const Color(0xFF3FD0E0),
    outline: const Color(0xFF2C3035),
    panelBorder: const Color(0x0FFFFFFF),
    borderLight: const Color(0x24FFFFFF),
    dividerLight: const Color(0x1FFFFFFF),
    dividerLightMuted: const Color(0x1AFFFFFF),
    dividerLightSubtle: const Color(0x14FFFFFF),
    inputFill: const Color(0xFF24282C),
  );

  /// A light grey page with white cards, like iOS's grouped lists. The
  /// data colours are a shade deeper than in dark mode so they keep their
  /// contrast on white.
  static AppPalette _light(AccentColour accent) => AppPalette(
    mode: AppThemeMode.light,
    accent: accent,
    background: const Color(0xFFF2F3F5),
    secondary: const Color(0xFFFFFFFF),
    surfaceRaised: const Color(0xFFE9EBEE),
    surfaceTrack: const Color(0xFFE3E6EA),
    onDark: const Color(0xFF15181C),
    textPrimary: const Color(0xFF15181C),
    textMuted: const Color(0xB315181C),
    textSubtle: const Color(0xFF68717B),
    textFaint: const Color(0x8A15181C),
    textHigh: const Color(0xEB15181C),
    success: const Color(0xFF1E9E55),
    warning: const Color(0xFFC99A00),
    danger: const Color(0xFFD63A2B),
    accentMeal: const Color(0xFFE08A2E),
    accentProtein: const Color(0xFF22A675),
    accentSleep: const Color(0xFF5B74E0),
    accentAlert: const Color(0xFFE05555),
    accentHydration: const Color(0xFF2F80ED),
    accentFat: const Color(0xFF2196D3),
    accentLime: const Color(0xFF6DB33F),
    accentPink: const Color(0xFFD45CA6),
    accentGreen: const Color(0xFF4FA82A),
    activityBurned: const Color(0xFFF2362B),
    activitySteps: const Color(0xFF13A8BA),
    outline: const Color(0xFFD9DDE2),
    panelBorder: const Color(0x14000000),
    borderLight: const Color(0x24000000),
    dividerLight: const Color(0x1F000000),
    dividerLightMuted: const Color(0x1A000000),
    dividerLightSubtle: const Color(0x12000000),
    inputFill: const Color(0xFFE9EBEE),
  );

  final AppThemeMode mode;
  final AccentColour accent;
  final Color background;
  final Color secondary;
  final Color surfaceRaised;
  final Color surfaceTrack;
  final Color onDark;
  final Color textPrimary;
  final Color textMuted;
  final Color textSubtle;
  final Color textFaint;
  final Color textHigh;
  final Color success;
  final Color warning;
  final Color danger;
  final Color accentMeal;
  final Color accentProtein;
  final Color accentSleep;
  final Color accentAlert;
  final Color accentHydration;
  final Color accentFat;
  final Color accentLime;
  final Color accentPink;
  final Color accentGreen;
  final Color activityBurned;
  final Color activitySteps;
  final Color outline;
  final Color panelBorder;
  final Color borderLight;
  final Color dividerLight;
  final Color dividerLightMuted;
  final Color dividerLightSubtle;
  final Color inputFill;

  bool get isDark => mode == AppThemeMode.dark;
  Brightness get brightness => isDark ? Brightness.dark : Brightness.light;
}

/// The colours of the current theme. These are getters, not constants:
/// they follow [AppColours.palette], which the app swaps when the user
/// changes mode or accent (see ThemeController), and then rebuilds.
class AppColours {
  AppColours._();

  static AppPalette palette = AppPalette.of(
    AppThemeMode.dark,
    AccentColour.orange,
  );

  static bool get isDark => palette.isDark;

  // Brand / primary: the user's accent colour.
  static Color get primary => palette.accent.colour;
  static Color get primaryActive => _shade(primary, 0.08);
  static Color get primaryPressed => _shade(primary, 0.2);

  /// Text and icons on a [primary] fill. White in both modes.
  static const Color onPrimary = Color(0xFFFFFFFF);

  // Surfaces: one flat card tone on the page. Cards are separated by a
  // hairline (panelBorder), not by colour or shadow.
  static Color get background => palette.background;
  static Color get secondary => palette.secondary;
  static Color get surfaceRaised => palette.surfaceRaised;
  static Color get surfaceTrack => palette.surfaceTrack;

  // Content. [onDark] is the main text colour on the page and on cards:
  // white in dark mode and near-black in light mode. On a [primary] fill
  // use [onPrimary] instead.
  static Color get onDark => palette.onDark;
  static Color get textPrimary => palette.textPrimary;
  static Color get textMuted => palette.textMuted;
  static Color get textSubtle => palette.textSubtle;
  static Color get textFaint => palette.textFaint;
  static Color get textHigh => palette.textHigh;

  // Semantic colours
  static Color get success => palette.success;
  static Color get warning => palette.warning;
  static Color get danger => palette.danger;

  // Accent colours
  static Color get accentMeal => palette.accentMeal;
  static Color get accentProtein => palette.accentProtein;
  static Color get accentSleep => palette.accentSleep;
  static Color get accentAlert => palette.accentAlert;
  static Color get accentHydration => palette.accentHydration;
  static Color get accentFat => palette.accentFat;
  static Color get accentCarbs => palette.accentMeal;
  static Color get accentLime => palette.accentLime;
  static Color get accentPink => palette.accentPink;
  static Color get accentGreen => palette.accentGreen;

  // Activity from Apple Health / Health Connect, after the activity rings:
  // vivid red for calories burned, white (dark text in light mode) for
  // workouts and cyan for steps.
  static Color get activityBurned => palette.activityBurned;
  static Color get activityWorkout => textPrimary;
  static Color get activitySteps => palette.activitySteps;

  // Meal palette shared between Diary and Home
  static Color get mealBreakfast => accentMeal;
  static Color get mealLunch => accentProtein;
  static Color get mealDinner => accentSleep;
  static Color get mealSnacks => accentAlert;
  static Color get mealWater => accentHydration;

  // Borders / dividers
  static Color get outline => palette.outline;
  static Color get panelBorder => palette.panelBorder;
  static Color get borderLight => palette.borderLight;
  static Color get dividerLight => palette.dividerLight;
  static Color get dividerLightMuted => palette.dividerLightMuted;
  static Color get dividerLightSubtle => palette.dividerLightSubtle;

  // Inputs / overlays
  static Color get inputFill => palette.inputFill;
  static const Color transparent = Color(0x00000000);
  static const Color overlayLight = Color(0x42000000);
  static const Color overlayDark = Color(0x8A000000);
  static const Color shadowSoft = Color(0x00000000);
  static const Color shadowMedium = Color(0x00000000);
  static const Color shadowStrong = Color(0x00000000);
  static Color get shadowPanel =>
      isDark ? const Color(0x1A000000) : const Color(0x0F000000);
  static const Color shadowHeavy = Color(0x00000000);

  static Color _shade(Color colour, double amount) =>
      Color.lerp(colour, const Color(0xFF000000), amount)!;
}
