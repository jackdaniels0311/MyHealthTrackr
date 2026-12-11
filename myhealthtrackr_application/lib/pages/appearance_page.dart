import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

/// Profile > Appearance: Dark or Light, and the accent colour.
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key, this.controller});

  /// Defaults to [ThemeController.instance].
  final ThemeController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = controller ?? ThemeController.instance;
    return ListenableBuilder(
      listenable: theme,
      builder: (context, _) => Scaffold(
        backgroundColor: AppColours.background,
        body: SafeArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              SubPageHeader(
                title: 'Appearance',
                subtitle: 'Saved to your account, on all your devices',
                onBack: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 22),
              const AppSectionHeader(title: 'Mode'),
              Row(
                children: [
                  for (final mode in AppThemeMode.values) ...[
                    if (mode != AppThemeMode.values.first)
                      const SizedBox(width: 12),
                    Expanded(
                      child: ThemeModeOption(
                        mode: mode,
                        selected: theme.mode == mode,
                        onTap: () => theme.setMode(mode),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 26),
              const AppSectionHeader(title: 'Accent colour'),
              AppCard(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Two even rows of five.
                    for (
                      var row = 0;
                      row < AccentColour.all.length;
                      row += 5
                    ) ...[
                      if (row > 0) const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final accent
                              in AccentColour.all.skip(row).take(5))
                            AccentSwatch(
                              accent: accent,
                              selected: theme.accent.id == accent.id,
                              onTap: () => theme.setAccent(accent),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      '${theme.accent.label}${theme.accent.id == AccentColour.orange.id ? ' (default)' : ''}',
                      style: AppTextStyles.label.copyWith(
                        color: AppColours.textSubtle,
                        fontSize: 14,
                        letterSpacing: 0,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              const AppSectionHeader(title: 'Preview'),
              const _Preview(),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small drawing of the app in [mode], with a tick when it's the one in
/// use.
class ThemeModeOption extends StatelessWidget {
  const ThemeModeOption({
    super.key,
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final AppThemeMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = AppPalette.of(mode, AppColours.palette.accent);
    return Semantics(
      button: true,
      selected: selected,
      label: '${mode.label} mode',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('appearance-mode-${mode.id}'),
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: 132,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: look.background,
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(
                  color: selected ? AppColours.primary : AppColours.borderLight,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bar(look.onDark, 46, 8),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: look.secondary,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: look.panelBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: look.accent.colour,
                                width: 4,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _bar(look.onDark, 40, 6),
                                const SizedBox(height: 6),
                                _bar(look.textSubtle, 26, 5),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    height: 14,
                    decoration: BoxDecoration(
                      color: look.accent.colour,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected
                      ? AppIcons.radioButtonCheckedRounded
                      : AppIcons.radioButtonOffRounded,
                  size: 20,
                  color: selected ? AppColours.primary : AppColours.textSubtle,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    mode == AppThemeMode.dark ? 'Dark (default)' : mode.label,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Widget _bar(Color colour, double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: colour,
      borderRadius: BorderRadius.circular(height / 2),
    ),
  );
}

class AccentSwatch extends StatelessWidget {
  const AccentSwatch({
    super.key,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AccentColour accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${accent.label} accent',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('appearance-accent-${accent.id}'),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 44,
          height: 44,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? accent.colour : AppColours.transparent,
              width: 2,
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: accent.colour,
              shape: BoxShape.circle,
            ),
            child: selected
                ? const Icon(
                    AppIcons.checkRounded,
                    color: AppColours.onPrimary,
                    size: 20,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// A card and buttons in the current look, so the choice can be judged
/// before leaving the page.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconTile(
                icon: AppIcons.localFireDepartmentRounded,
                colour: AppColours.primary,
                size: 38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '1,240 kcal left',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '860 eaten of 2,100',
                      style: AppTextStyles.label.copyWith(
                        color: AppColours.textSubtle,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: 0.41,
              minHeight: 8,
              color: AppColours.primary,
              backgroundColor: AppColours.surfaceTrack,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () {},
                  child: const Text('Log food'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {},
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
