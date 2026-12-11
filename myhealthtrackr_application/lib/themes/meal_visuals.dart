import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';

class MealVisuals {
  static MealVisual forType(String mealType) {
    return switch (mealType) {
      'Breakfast' => MealVisual(
        icon: AppIcons.wbSunnyOutlined,
        accent: AppColours.mealBreakfast,
      ),
      'Lunch' => MealVisual(
        icon: AppIcons.lunchDiningOutlined,
        accent: AppColours.mealLunch,
      ),
      'Dinner' => MealVisual(
        icon: AppIcons.dinnerDiningOutlined,
        accent: AppColours.mealDinner,
      ),
      'Water' => MealVisual(
        icon: AppIcons.waterDropRounded,
        accent: AppColours.mealWater,
      ),
      _ => MealVisual(
        icon: AppIcons.cookieOutlined,
        accent: AppColours.mealSnacks,
      ),
    };
  }
}

class MealVisual {
  const MealVisual({required this.icon, required this.accent});

  final IconData icon;
  final Color accent;
}
