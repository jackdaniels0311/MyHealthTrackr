import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// Shared pieces of the first-run flow: the welcome and sign-in screens on
/// the photo backdrop, and the step-by-step setup screens after them.

/// "MyHealthTrackr." with the full stop in the accent colour.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: AppTextStyles.fontFamily,
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
      color: AppColours.onDark,
    );
    return Semantics(
      label: 'MyHealthTrackr',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: 'MyHealthTrackr', style: style),
              TextSpan(
                text: '.',
                style: style.copyWith(color: AppColours.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The food photo behind the signed-out screens, darkened towards the
/// bottom so white text reads on it.
class AuthBackdrop extends StatelessWidget {
  const AuthBackdrop({super.key, this.darken = 0.55});

  /// How dark the bottom of the photo gets, from 0 to 1.
  final double darken;

  @override
  Widget build(BuildContext context) {
    final cacheWidth =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round();
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/images/background.jpg',
          fit: BoxFit.cover,
          cacheWidth: cacheWidth,
          filterQuality: FilterQuality.low,
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, 0.35, 1],
              colors: [
                Colors.black.withValues(alpha: 0.35),
                Colors.black.withValues(alpha: 0.1),
                Colors.black.withValues(alpha: darken),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A signed-out screen with a form: the photo with the wordmark at the top
/// and the form on a sheet that rises from the bottom.
class AuthSheetScaffold extends StatelessWidget {
  const AuthSheetScaffold({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  /// Shows a back button over the photo. Defaults to popping the route.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: AppColours.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AuthBackdrop(darken: 0.4),
          Align(
            alignment: Alignment.topCenter,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      if (onBack != null || canPop)
                        OnboardingIconButton(
                          icon: AppIcons.chevronLeftRounded,
                          label: 'Back',
                          onPressed:
                              onBack ?? () => Navigator.of(context).pop(),
                        )
                      else
                        const SizedBox(width: 40),
                      const Expanded(
                        child: Center(child: BrandWordmark(size: 22)),
                      ),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.84,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColours.background,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          title,
                          style: AppTextStyles.headline.copyWith(
                            fontSize: 28,
                            letterSpacing: -0.3,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            subtitle!,
                            style: AppTextStyles.bodyMuted.copyWith(
                              color: AppColours.textSubtle,
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        child,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A round, neutral icon button for the top of the onboarding screens.
class OnboardingIconButton extends StatelessWidget {
  const OnboardingIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Material(
        color: AppColours.surfaceRaised,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: AppColours.onDark, size: 26),
          ),
        ),
      ),
    );
  }
}

/// A label above a form field.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        text,
        style: AppTextStyles.label.copyWith(
          fontSize: 14,
          letterSpacing: 0,
          color: AppColours.textHigh,
        ),
      ),
    );
  }
}

/// The full-width main button of a screen, with a spinner while [busy].
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: busy ? null : onPressed,
        style: ElevatedButton.styleFrom(
          disabledBackgroundColor: AppColours.surfaceRaised,
          disabledForegroundColor: AppColours.textSubtle,
        ),
        child: busy
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: AppColours.textSubtle,
                ),
              )
            : Text(label),
      ),
    );
  }
}

/// Thin segments, one per step, filled up to the current one.
class StepProgressBar extends StatelessWidget {
  const StepProgressBar({super.key, required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Step ${index + 1} of $count',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                height: 4,
                decoration: BoxDecoration(
                  color: i <= index
                      ? AppColours.primary
                      : AppColours.surfaceTrack,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One screen of a step-by-step setup: a top bar with back, progress and an
/// optional Skip; a large title; the step's content; and the main button
/// pinned to the bottom, above the keyboard.
class OnboardingStepScaffold extends StatelessWidget {
  const OnboardingStepScaffold({
    super.key,
    required this.title,
    required this.child,
    required this.primaryLabel,
    required this.onPrimary,
    this.subtitle,
    this.stepIndex,
    this.stepCount,
    this.onBack,
    this.backIcon = AppIcons.chevronLeftRounded,
    this.backLabel = 'Back',
    this.onSkip,
    this.skipLabel = 'Skip',
    this.busy = false,
    this.secondary,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final int? stepIndex;
  final int? stepCount;
  final VoidCallback? onBack;
  final IconData backIcon;
  final String backLabel;
  final VoidCallback? onSkip;
  final String skipLabel;
  final bool busy;

  /// Shown under the main button, such as a "Not now" text button.
  final Widget? secondary;

  /// A large icon above the title, for screens that introduce something.
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final hasProgress = stepIndex != null && stepCount != null;
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SizedBox(
                height: 40,
                child: Row(
                  children: [
                    if (onBack != null)
                      OnboardingIconButton(
                        icon: backIcon,
                        label: backLabel,
                        onPressed: busy ? null : onBack,
                      )
                    else
                      const SizedBox(width: 40),
                    const SizedBox(width: 16),
                    Expanded(
                      child: hasProgress
                          ? StepProgressBar(
                              count: stepCount!,
                              index: stepIndex!,
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 56,
                      child: onSkip == null
                          ? null
                          : TextButton(
                              onPressed: busy ? null : onSkip,
                              style: TextButton.styleFrom(
                                foregroundColor: AppColours.textSubtle,
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(56, 40),
                              ),
                              child: Text(skipLabel),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (icon != null) ...[icon!, const SizedBox(height: 22)],
                    Text(
                      title,
                      style: AppTextStyles.headline.copyWith(
                        fontSize: 30,
                        letterSpacing: -0.4,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        subtitle!,
                        style: AppTextStyles.bodyMuted.copyWith(
                          color: AppColours.textSubtle,
                          fontSize: 16,
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    child,
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PrimaryButton(
                    label: primaryLabel,
                    onPressed: onPrimary,
                    busy: busy,
                  ),
                  if (secondary != null) ...[
                    const SizedBox(height: 4),
                    secondary!,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A big neutral circle holding an icon in [colour], for the top of an
/// intro screen.
class OnboardingHeroIcon extends StatelessWidget {
  const OnboardingHeroIcon({
    super.key,
    required this.icon,
    this.colour,
    this.size = 72,
  });

  final IconData icon;
  final Color? colour;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppColours.secondary,
          shape: BoxShape.circle,
          border: Border.all(color: AppColours.panelBorder),
        ),
        child: Icon(
          icon,
          size: size * 0.48,
          color: colour ?? AppColours.primary,
        ),
      ),
    );
  }
}

/// A selectable card: an optional icon, a title and a line of detail, with a
/// tick when chosen. The chosen one gets an accent border rather than a
/// tinted fill.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon,
    this.iconColour,
    this.dense = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColour;
  final bool selected;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: AppColours.secondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner + 2),
          side: BorderSide(
            color: selected ? AppColours.primary : AppColours.panelBorder,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.inner + 2),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14,
              vertical: dense ? 12 : 14,
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  AppIconTile(
                    icon: icon!,
                    colour: iconColour ?? AppColours.primary,
                    size: dense ? 34 : 40,
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: AppTextStyles.bodyMuted.copyWith(
                            color: AppColours.textSubtle,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  child: Icon(
                    selected
                        ? AppIcons.radioButtonCheckedRounded
                        : AppIcons.radioButtonOffRounded,
                    key: ValueKey(selected),
                    size: 22,
                    color: selected ? AppColours.primary : AppColours.textFaint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A rounded chip that toggles, for picking several short options.
class ToggleChip extends StatelessWidget {
  const ToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColours.primary : AppColours.secondary,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? AppColours.primary : AppColours.borderLight,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(
                    AppIcons.checkRounded,
                    size: 16,
                    color: AppColours.onPrimary,
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: AppTextStyles.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: selected ? AppColours.onPrimary : AppColours.onDark,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tappable field-like row that opens a picker, such as a date.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.icon,
    required this.value,
    required this.placeholder,
    required this.onTap,
  });

  final IconData icon;
  final String? value;
  final String placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColours.inputFill,
      borderRadius: BorderRadius.circular(AppRadii.inner),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.inner),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
          child: Row(
            children: [
              Icon(icon, color: AppColours.textSubtle, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value ?? placeholder,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: value == null
                        ? FontWeight.w400
                        : FontWeight.w600,
                    color: value == null
                        ? AppColours.textSubtle
                        : AppColours.onDark,
                  ),
                ),
              ),
              Icon(AppIcons.expandMoreRounded, color: AppColours.textSubtle),
            ],
          ),
        ),
      ),
    );
  }
}

/// An icon, a bold line and a sentence: one feature in a list of them.
class FeatureRow extends StatelessWidget {
  const FeatureRow({
    super.key,
    required this.icon,
    required this.colour,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color colour;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppIconTile(icon: icon, colour: colour, size: 40),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 14.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The date picker in the app's colours, for either mode.
Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DatePickerEntryMode initialEntryMode = DatePickerEntryMode.calendar,
  DatePickerMode initialDatePickerMode = DatePickerMode.day,
}) {
  return showDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    initialEntryMode: initialEntryMode,
    initialDatePickerMode: initialDatePickerMode,
    builder: (context, child) {
      final scheme = AppColours.isDark
          ? ColorScheme.dark(
              primary: AppColours.primary,
              onPrimary: AppColours.onPrimary,
              surface: AppColours.secondary,
              onSurface: AppColours.onDark,
            )
          : ColorScheme.light(
              primary: AppColours.primary,
              onPrimary: AppColours.onPrimary,
              surface: AppColours.secondary,
              onSurface: AppColours.onDark,
            );
      return Theme(
        data: Theme.of(context).copyWith(
          colorScheme: scheme,
          dialogTheme: DialogThemeData(backgroundColor: AppColours.secondary),
        ),
        child: child!,
      );
    },
  );
}

/// A full screen that waits on a save, with a spinner and a short line.
class OnboardingLoadingView extends StatelessWidget {
  const OnboardingLoadingView({
    super.key,
    required this.title,
    required this.body,
  });

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColours.background,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: AppColours.secondary,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColours.panelBorder),
                    ),
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: AppColours.primary,
                    ),
                  ),
                  const SizedBox(height: 26),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.headline.copyWith(fontSize: 26),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyMuted.copyWith(
                      color: AppColours.textSubtle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
