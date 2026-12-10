import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';

/// One of the preset profile pictures: an icon on a tinted circle.
class AvatarPreset {
  const AvatarPreset({
    required this.id,
    required this.label,
    required this.icon,
    required this.colour,
  });

  /// Stored by the API, so never rename an id once it has shipped.
  final String id;
  final String label;
  final IconData icon;
  final Color colour;
}

final class AvatarPresets {
  AvatarPresets._();

  static const List<AvatarPreset> all = <AvatarPreset>[
    AvatarPreset(
      id: 'runner',
      label: 'Runner',
      icon: Icons.directions_run_rounded,
      colour: AppColours.primary,
    ),
    AvatarPreset(
      id: 'cyclist',
      label: 'Cyclist',
      icon: Icons.directions_bike_rounded,
      colour: AppColours.accentProtein,
    ),
    AvatarPreset(
      id: 'swimmer',
      label: 'Swimmer',
      icon: Icons.pool_rounded,
      colour: AppColours.accentHydration,
    ),
    AvatarPreset(
      id: 'weights',
      label: 'Weights',
      icon: Icons.fitness_center_rounded,
      colour: AppColours.accentSleep,
    ),
    AvatarPreset(
      id: 'yoga',
      label: 'Yoga',
      icon: Icons.self_improvement_rounded,
      colour: AppColours.accentPink,
    ),
    AvatarPreset(
      id: 'hiker',
      label: 'Hiker',
      icon: Icons.hiking_rounded,
      colour: AppColours.accentLime,
    ),
    AvatarPreset(
      id: 'football',
      label: 'Football',
      icon: Icons.sports_soccer_rounded,
      colour: AppColours.accentGreen,
    ),
    AvatarPreset(
      id: 'tennis',
      label: 'Tennis',
      icon: Icons.sports_tennis_rounded,
      colour: AppColours.warning,
    ),
    AvatarPreset(
      id: 'leaf',
      label: 'Leaf',
      icon: Icons.eco_rounded,
      colour: AppColours.accentProtein,
    ),
    AvatarPreset(
      id: 'heart',
      label: 'Heart',
      icon: Icons.favorite_rounded,
      colour: AppColours.accentAlert,
    ),
    AvatarPreset(
      id: 'sun',
      label: 'Sun',
      icon: Icons.wb_sunny_rounded,
      colour: AppColours.accentMeal,
    ),
    AvatarPreset(
      id: 'moon',
      label: 'Moon',
      icon: Icons.nightlight_rounded,
      colour: AppColours.accentFat,
    ),
  ];

  /// The preset with [id], or null if it is unknown (for example one added
  /// in a newer version of the app).
  static AvatarPreset? byId(String? id) {
    if (id == null) return null;
    for (final preset in all) {
      if (preset.id == id) return preset;
    }
    return null;
  }
}
