import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/themes/avatar_presets.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// What the user picked in the profile picture sheet.
sealed class AvatarPick {
  const AvatarPick();
}

class AvatarPickPhoto extends AvatarPick {
  const AvatarPickPhoto({required this.fromCamera});
  final bool fromCamera;
}

class AvatarPickPreset extends AvatarPick {
  const AvatarPickPreset(this.preset);
  final AvatarPreset preset;
}

class AvatarPickRemove extends AvatarPick {
  const AvatarPickRemove();
}

/// Shows the profile picture sheet: upload a photo, take one, pick a preset
/// icon, or remove the current picture. Returns null if dismissed.
Future<AvatarPick?> showAvatarPickerSheet(
  BuildContext context, {
  String? currentPresetId,
  required bool hasPicture,
}) {
  // Keep the sheet about as tall as it was with only icons, so the screen
  // above stays visible (tap it to close) and the presets scroll inside.
  final maxHeight = MediaQuery.sizeOf(context).height * 0.6;
  return showModalBottomSheet<AvatarPick>(
    context: context,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: BoxConstraints(maxHeight: maxHeight),
    builder: (sheetContext) {
      void pop(AvatarPick pick) => Navigator.of(sheetContext).pop(pick);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Profile picture',
                      style: AppTextStyles.title.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('avatar-close'),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColours.textSubtle,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Row(
                children: [
                  Expanded(
                    child: _SheetButton(
                      key: const ValueKey('avatar-choose-photo'),
                      icon: Icons.photo_library_outlined,
                      label: 'Choose photo',
                      onPressed: () =>
                          pop(const AvatarPickPhoto(fromCamera: false)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SheetButton(
                      key: const ValueKey('avatar-take-photo'),
                      icon: Icons.photo_camera_outlined,
                      label: 'Take photo',
                      onPressed: () =>
                          pop(const AvatarPickPhoto(fromCamera: true)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final group in <(String, List<AvatarPreset>)>[
                      ('Or pick an icon', AvatarPresets.icons),
                      ('Or an emoji', AvatarPresets.emojis),
                    ]) ...[
                      Text(
                        group.$1,
                        style: AppTextStyles.label.copyWith(
                          color: AppColours.textSubtle,
                          fontSize: 13,
                          letterSpacing: 0,
                        ),
                      ),
                      const SizedBox(height: 12),
                      GridView.count(
                        crossAxisCount: 5,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        children: [
                          for (final preset in group.$2)
                            _PresetTile(
                              preset: preset,
                              selected: preset.id == currentPresetId,
                              onTap: () => pop(AvatarPickPreset(preset)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ],
                  ],
                ),
              ),
            ),
            if (hasPicture)
              Center(
                child: TextButton(
                  key: const ValueKey('avatar-remove'),
                  onPressed: () => pop(const AvatarPickRemove()),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColours.danger,
                  ),
                  child: Text(
                    'Remove picture',
                    style: AppTextStyles.button.copyWith(
                      fontSize: 15,
                      color: AppColours.danger,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.button.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColours.surfaceRaised,
          foregroundColor: AppColours.onDark,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.inner),
          ),
        ),
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AvatarPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: preset.isEmoji ? '${preset.label} emoji' : '${preset.label} icon',
      excludeSemantics: true,
      child: Material(
        color: preset.background,
        shape: CircleBorder(
          side: selected
              ? const BorderSide(color: AppColours.primary, width: 2)
              : BorderSide.none,
        ),
        child: InkWell(
          key: ValueKey('avatar-preset-${preset.id}'),
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                Center(child: preset.glyph(constraints.maxWidth)),
          ),
        ),
      ),
    );
  }
}
