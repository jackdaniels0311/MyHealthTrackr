import 'package:flutter/material.dart';

class AppColours {
  // Brand / primary
  static const Color primary = Color(0xFFDB5A2C);
  static const Color primaryActive = Color(0xFFC84F25);
  static const Color primaryPressed = Color(0xFFA8441F);

  // Surfaces: one flat card tone on a near-black page. Cards are separated
  // by a hairline (panelBorder), not by colour or shadow.
  static const Color background = Color(0xFF141619);
  static const Color secondary = Color(0xFF1D2024);
  static const Color surfaceRaised = Color(0xFF262A2F);
  static const Color surfaceTrack = Color(0xFF2B2F34);

  // Content
  static const Color onDark = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFFF3F5F7);
  static const Color textMuted = Color(0xB3FFFFFF);
  static const Color textSubtle = Color(0xFF8F98A1);
  static const Color textFaint = Color(0x8AFFFFFF);
  static const Color textHigh = Color(0xEBFFFFFF);

  // Semantic colours
  static const Color success = Color(0xFF2ECC71);
  static const Color warning = Color(0xFFF1C40F);
  static const Color danger = Color(0xFFE74C3C);

  // Accent colours
  static const Color accentMeal = Color(0xFFF2A65A);
  static const Color accentProtein = Color(0xFF4CC99A);
  static const Color accentSleep = Color(0xFF7B93F5);
  static const Color accentAlert = Color(0xFFEE7A7A);
  static const Color accentHydration = Color(0xFF5DA2FF);
  static const Color accentFat = Color(0xFF5DB8F0);
  static const Color accentCarbs = Color(0xFFF2A65A);
  static const Color accentLime = Color(0xFF9CDE68);
  static const Color accentPink = Color(0xFFE889C4);
  static const Color accentGreen = Color(0xFF76D146);

  // Activity from Apple Health / Health Connect, after the activity rings:
  // vivid red for calories burned, lime for workouts and cyan for steps.
  // Kept clear of the meal and macro colours shown beside them on Home.
  static const Color activityBurned = Color(0xFFFF453A);
  static const Color activityWorkout = Color(0xFFB8E62E);
  static const Color activitySteps = Color(0xFF3FD0E0);

  // Meal palette shared between Diary and Home
  static const Color mealBreakfast = accentMeal;
  static const Color mealLunch = accentProtein;
  static const Color mealDinner = accentSleep;
  static const Color mealSnacks = accentAlert;
  static const Color mealWater = accentHydration;

  // Borders / dividers
  static const Color outline = Color(0xFF2C3035);
  static const Color panelBorder = Color(0x0FFFFFFF);
  static const Color borderLight = Color(0x24FFFFFF);
  static const Color dividerLight = Color(0x1FFFFFFF);
  static const Color dividerLightMuted = Color(0x1AFFFFFF);
  static const Color dividerLightSubtle = Color(0x14FFFFFF);

  // Inputs / overlays
  static const Color inputFill = Color(0xFF24282C);
  static const Color transparent = Color(0x00000000);
  static const Color overlayLight = Color(0x42000000);
  static const Color overlayDark = Color(0x8A000000);
  static const Color shadowSoft = Color(0x00000000);
  static const Color shadowMedium = Color(0x00000000);
  static const Color shadowStrong = Color(0x00000000);
  static const Color shadowPanel = Color(0x1A000000);
  static const Color shadowHeavy = Color(0x00000000);
}
