import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/avatar_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/themes/avatar_presets.dart';

/// A round profile picture: the uploaded photo, else the preset icon, else
/// the user's initials on a soft orange circle.
class ProfileAvatarView extends StatelessWidget {
  const ProfileAvatarView({
    super.key,
    required this.avatar,
    required this.initials,
    this.size = 56,
  });

  final ProfileAvatar avatar;
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final preset = AvatarPresets.byId(avatar.presetId);
    final Widget child;
    final Color background;

    if (avatar.hasImage) {
      background = AppColours.surfaceRaised;
      child = Image.memory(
        avatar.imageBytes!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _initials(),
      );
    } else if (preset != null) {
      background = preset.colour.withValues(alpha: 0.16);
      child = Icon(preset.icon, color: preset.colour, size: size * 0.52);
    } else {
      background = AppColours.primary.withValues(alpha: 0.16);
      child = _initials();
    }

    return Semantics(
      image: true,
      label: 'Profile picture',
      child: ClipOval(
        child: Container(
          width: size,
          height: size,
          color: background,
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }

  Widget _initials() {
    if (initials.isEmpty) {
      return Icon(
        Icons.person_rounded,
        color: AppColours.primary,
        size: size * 0.52,
      );
    }
    return Text(
      initials,
      style: AppTextStyles.title.copyWith(
        fontSize: size * 0.39,
        fontWeight: FontWeight.w700,
        color: AppColours.primary,
      ),
    );
  }
}
