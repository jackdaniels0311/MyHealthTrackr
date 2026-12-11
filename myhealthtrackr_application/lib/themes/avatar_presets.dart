import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';

/// One of the preset profile pictures: an icon on a tinted circle, or an
/// emoji on a plain grey one.
class AvatarPreset {
  AvatarPreset({
    required this.id,
    required this.label,
    required IconData this.icon,
    required Color Function() colour,
  }) : emoji = null,
       _colour = colour;

  AvatarPreset.emoji({
    required this.id,
    required this.label,
    required String this.emoji,
  }) : icon = null,
       _colour = _neutral;

  static Color _neutral() => AppColours.surfaceRaised;

  /// Stored by the API, so never rename an id once it has shipped.
  final String id;
  final String label;
  final IconData? icon;
  final String? emoji;

  /// Read when drawn, so it follows the current theme.
  final Color Function() _colour;
  Color get colour => _colour();

  bool get isEmoji => emoji != null;

  /// The circle behind the icon or emoji.
  Color get background =>
      isEmoji ? AppColours.surfaceRaised : colour.withValues(alpha: 0.16);

  /// The icon or emoji, sized for a circle [size] across.
  Widget glyph(double size) {
    if (isEmoji) {
      return Text(
        emoji!,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: size * 0.5, height: 1.15),
      );
    }
    return Icon(icon, color: colour, size: size * 0.52);
  }
}

final class AvatarPresets {
  AvatarPresets._();

  static final List<AvatarPreset> icons = <AvatarPreset>[
    AvatarPreset(
      id: 'runner',
      label: 'Runner',
      icon: Icons.directions_run_rounded,
      colour: () => AppColours.primary,
    ),
    AvatarPreset(
      id: 'cyclist',
      label: 'Cyclist',
      icon: Icons.directions_bike_rounded,
      colour: () => AppColours.accentProtein,
    ),
    AvatarPreset(
      id: 'swimmer',
      label: 'Swimmer',
      icon: Icons.pool_rounded,
      colour: () => AppColours.accentHydration,
    ),
    AvatarPreset(
      id: 'weights',
      label: 'Weights',
      icon: Icons.fitness_center_rounded,
      colour: () => AppColours.accentSleep,
    ),
    AvatarPreset(
      id: 'yoga',
      label: 'Yoga',
      icon: Icons.self_improvement_rounded,
      colour: () => AppColours.accentPink,
    ),
    AvatarPreset(
      id: 'hiker',
      label: 'Hiker',
      icon: Icons.hiking_rounded,
      colour: () => AppColours.accentLime,
    ),
    AvatarPreset(
      id: 'football',
      label: 'Football',
      icon: Icons.sports_soccer_rounded,
      colour: () => AppColours.accentGreen,
    ),
    AvatarPreset(
      id: 'tennis',
      label: 'Tennis',
      icon: Icons.sports_tennis_rounded,
      colour: () => AppColours.warning,
    ),
    AvatarPreset(
      id: 'leaf',
      label: 'Leaf',
      icon: Icons.eco_rounded,
      colour: () => AppColours.accentProtein,
    ),
    AvatarPreset(
      id: 'heart',
      label: 'Heart',
      icon: Icons.favorite_rounded,
      colour: () => AppColours.accentAlert,
    ),
    AvatarPreset(
      id: 'sun',
      label: 'Sun',
      icon: Icons.wb_sunny_rounded,
      colour: () => AppColours.accentMeal,
    ),
    AvatarPreset(
      id: 'moon',
      label: 'Moon',
      icon: Icons.nightlight_rounded,
      colour: () => AppColours.accentFat,
    ),
    AvatarPreset(
      id: 'walker',
      label: 'Walker',
      icon: Icons.directions_walk_rounded,
      colour: () => AppColours.accentGreen,
    ),
    AvatarPreset(
      id: 'basketball',
      label: 'Basketball',
      icon: Icons.sports_basketball_rounded,
      colour: () => AppColours.primary,
    ),
    AvatarPreset(
      id: 'boxing',
      label: 'Boxing',
      icon: Icons.sports_mma_rounded,
      colour: () => AppColours.accentAlert,
    ),
    AvatarPreset(
      id: 'rowing',
      label: 'Rowing',
      icon: Icons.rowing_rounded,
      colour: () => AppColours.accentFat,
    ),
    AvatarPreset(
      id: 'skier',
      label: 'Skier',
      icon: Icons.downhill_skiing_rounded,
      colour: () => AppColours.accentSleep,
    ),
    AvatarPreset(
      id: 'surfer',
      label: 'Surfer',
      icon: Icons.surfing_rounded,
      colour: () => AppColours.accentHydration,
    ),
    AvatarPreset(
      id: 'skateboarder',
      label: 'Skateboarder',
      icon: Icons.skateboarding_rounded,
      colour: () => AppColours.accentPink,
    ),
    AvatarPreset(
      id: 'golf',
      label: 'Golf',
      icon: Icons.golf_course_rounded,
      colour: () => AppColours.accentLime,
    ),
    AvatarPreset(
      id: 'flame',
      label: 'Flame',
      icon: Icons.local_fire_department_rounded,
      colour: () => AppColours.primary,
    ),
    AvatarPreset(
      id: 'bolt',
      label: 'Bolt',
      icon: Icons.bolt_rounded,
      colour: () => AppColours.warning,
    ),
    AvatarPreset(
      id: 'star',
      label: 'Star',
      icon: Icons.star_rounded,
      colour: () => AppColours.accentMeal,
    ),
    AvatarPreset(
      id: 'paw',
      label: 'Paw',
      icon: Icons.pets_rounded,
      colour: () => AppColours.accentProtein,
    ),
    AvatarPreset(
      id: 'heartbeat',
      label: 'Heartbeat',
      icon: Icons.monitor_heart_rounded,
      colour: () => AppColours.accentAlert,
    ),
  ];

  static final List<AvatarPreset> emojis = <AvatarPreset>[
    AvatarPreset.emoji(id: 'emoji-grin', label: 'Grinning face', emoji: '😀'),
    AvatarPreset.emoji(id: 'emoji-cool', label: 'Cool face', emoji: '😎'),
    AvatarPreset.emoji(id: 'emoji-party', label: 'Party face', emoji: '🥳'),
    AvatarPreset.emoji(id: 'emoji-nerd', label: 'Nerd face', emoji: '🤓'),
    AvatarPreset.emoji(id: 'emoji-sleepy', label: 'Sleepy face', emoji: '😴'),
    AvatarPreset.emoji(id: 'emoji-fox', label: 'Fox', emoji: '🦊'),
    AvatarPreset.emoji(id: 'emoji-panda', label: 'Panda', emoji: '🐼'),
    AvatarPreset.emoji(id: 'emoji-dog', label: 'Dog', emoji: '🐶'),
    AvatarPreset.emoji(id: 'emoji-cat', label: 'Cat', emoji: '🐱'),
    AvatarPreset.emoji(id: 'emoji-lion', label: 'Lion', emoji: '🦁'),
    AvatarPreset.emoji(id: 'emoji-frog', label: 'Frog', emoji: '🐸'),
    AvatarPreset.emoji(id: 'emoji-koala', label: 'Koala', emoji: '🐨'),
    AvatarPreset.emoji(id: 'emoji-unicorn', label: 'Unicorn', emoji: '🦄'),
    AvatarPreset.emoji(id: 'emoji-turtle', label: 'Turtle', emoji: '🐢'),
    AvatarPreset.emoji(id: 'emoji-avocado', label: 'Avocado', emoji: '🥑'),
    AvatarPreset.emoji(
      id: 'emoji-strawberry',
      label: 'Strawberry',
      emoji: '🍓',
    ),
    AvatarPreset.emoji(
      id: 'emoji-watermelon',
      label: 'Watermelon',
      emoji: '🍉',
    ),
    AvatarPreset.emoji(id: 'emoji-muscle', label: 'Flexed arm', emoji: '💪'),
    AvatarPreset.emoji(id: 'emoji-seedling', label: 'Seedling', emoji: '🌱'),
    AvatarPreset.emoji(id: 'emoji-rainbow', label: 'Rainbow', emoji: '🌈'),
  ];

  static final List<AvatarPreset> all = <AvatarPreset>[...icons, ...emojis];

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
