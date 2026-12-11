import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/appearance_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_runner.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/onboarding_progress.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

/// The end of first-run setup, after the profile and goal: pick a look,
/// choose reminders (asking for notifications only then), connect the
/// phone's health app, and a short tour of what's where.
///
/// Every step can be skipped and everything here can be changed later from
/// Profile.
class OnboardingFinishPage extends StatefulWidget {
  const OnboardingFinishPage({
    super.key,
    this.goalMessage,
    this.reminders,
    this.health,
    this.theme,
    this.resume,
    this.progressStore,
  });

  /// Shown once, such as "Goal saved".
  final String? goalMessage;

  /// Default to the app-wide instances.
  final ReminderService? reminders;
  final HealthSyncService? health;
  final ThemeController? theme;

  /// The step and choices saved when the app was closed part way through.
  final OnboardingProgress? resume;

  /// Defaults to [OnboardingProgressStore.instance].
  final OnboardingProgressStore? progressStore;

  @override
  State<OnboardingFinishPage> createState() => _OnboardingFinishPageState();
}

enum FinishStep { appearance, reminders, health, done }

/// A group of reminders offered together, and what turning it on sets.
class _ReminderChoice {
  const _ReminderChoice(this.title, this.subtitle, this.icon, this.kinds);

  /// Each its own colour, as on the Reminders page.
  Color get colour => switch (kinds.first) {
    ReminderKind.breakfast => AppColours.accentProtein,
    ReminderKind.water => AppColours.accentHydration,
    ReminderKind.weighIn => AppColours.accentPink,
    _ => AppColours.accentSleep,
  };

  final String title;
  final String subtitle;
  final IconData icon;
  final List<ReminderKind> kinds;
}

class _OnboardingFinishPageState extends State<OnboardingFinishPage> {
  static const _choices = <_ReminderChoice>[
    _ReminderChoice(
      'Meals',
      'Breakfast, lunch and dinner, only if you haven\'t logged them',
      AppIcons.restaurantMenuRounded,
      [ReminderKind.breakfast, ReminderKind.lunch, ReminderKind.dinner],
    ),
    _ReminderChoice(
      'Water',
      'One nudge in the afternoon if you\'re short of your goal',
      AppIcons.waterDropRounded,
      [ReminderKind.water],
    ),
    _ReminderChoice(
      'Weekly weigh-in',
      'Monday morning',
      AppIcons.monitorWeightOutlined,
      [ReminderKind.weighIn],
    ),
    _ReminderChoice(
      'Weekly summary',
      'Your averages and streak, every Sunday evening',
      AppIcons.insightsRounded,
      [ReminderKind.weeklySummary],
    ),
  ];

  ReminderService get _reminders =>
      widget.reminders ?? ReminderService.instance;
  HealthSyncService get _health => widget.health ?? HealthSyncService.instance;
  ThemeController get _theme => widget.theme ?? ThemeController.instance;

  int _stepIndex = 0;
  bool _busy = false;
  bool _healthAvailable = false;
  final Set<int> _chosenReminders = {0, 3};

  List<FinishStep> get _steps => [
    FinishStep.appearance,
    FinishStep.reminders,
    if (_healthAvailable) FinishStep.health,
    FinishStep.done,
  ];

  FinishStep get _step => _steps[_stepIndex];

  OnboardingProgressStore get _progressStore =>
      widget.progressStore ?? OnboardingProgressStore.instance;

  /// The step to go back to once the health check says whether that step
  /// is shown.
  FinishStep? _resumeStep;

  /// Keeps the step and choices, so closing the app doesn't lose them.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _rememberProgress();
  }

  void _rememberProgress() {
    if (_leaving || _resumeStep != null) return;
    _progressStore.save(
      AuthScope.of(context).session?.userId,
      OnboardingProgress(
        stage: OnboardingStage.finish,
        step: _step.name,
        answers: {'reminders': (_chosenReminders.toList()..sort())},
      ),
    );
  }

  bool _leaving = false;

  void _applyResume() {
    final resume = widget.resume;
    if (resume == null || resume.stage != OnboardingStage.finish) return;
    final chosen = resume.answers['reminders'];
    if (chosen is List) {
      _chosenReminders
        ..clear()
        ..addAll(
          chosen.whereType<int>().where((i) => i >= 0 && i < _choices.length),
        );
    }
    _resumeStep = FinishStep.values
        .where((s) => s.name == resume.step)
        .firstOrNull;
    if (_resumeStep == FinishStep.appearance) _resumeStep = null;
  }

  /// Goes to the saved step once the steps are known. A health step that
  /// is no longer offered falls through to the one after it.
  void _goToResumeStep() {
    final target = _resumeStep;
    if (target == null) return;
    var index = _steps.indexOf(target);
    if (index < 0) index = _steps.indexOf(FinishStep.done);
    _resumeStep = null;
    setState(() => _stepIndex = index);
  }

  @override
  void initState() {
    super.initState();
    _applyResume();
    _checkHealth();
    final message = widget.goalMessage;
    if (message != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) AppSnack.success(context, message);
      });
    }
  }

  Future<void> _checkHealth() async {
    try {
      await _health.initialize();
      if (!_health.enabled) {
        final availability = await _health.checkAvailability();
        if (!mounted) return;
        setState(
          () => _healthAvailable = availability == HealthAvailability.available,
        );
      }
    } catch (_) {}
    if (mounted) _goToResumeStep();
  }

  void _next() {
    if (_stepIndex < _steps.length - 1) {
      setState(() => _stepIndex += 1);
    } else {
      _goHome();
    }
  }

  void _back() {
    if (_stepIndex > 0 && !_busy) setState(() => _stepIndex -= 1);
  }

  Future<void> _goHome() async {
    if (_leaving) return;
    _leaving = true;
    await _progressStore.clear(AuthScope.of(context).session?.userId);
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      HomePage.routeName,
      (_) => false,
    );
  }

  Future<void> _turnOnReminders() async {
    if (_chosenReminders.isEmpty) {
      _next();
      return;
    }
    setState(() => _busy = true);
    try {
      await _reminders.initialize();
      for (final index in _chosenReminders) {
        for (final kind in _choices[index].kinds) {
          await _reminders.updateSetting(
            _reminders.settingFor(kind).copyWith(enabled: true),
          );
        }
      }
      final granted =
          _reminders.permissionGranted == true ||
          await _reminders.requestPermission();
      if (!mounted) return;
      if (!granted) {
        AppSnack.warning(
          context,
          'Notifications are off. You can allow them in Settings, then '
          'manage reminders in Profile.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppSnack.error(context, "Couldn't set up reminders. Try in Profile.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) _next();
  }

  Future<void> _connectHealth() async {
    setState(() => _busy = true);
    final auth = AuthScope.of(context);
    var connected = false;
    try {
      connected = await _health.turnOn();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);
    if (connected) {
      // Brings in recent weigh-ins without holding up the next screen.
      HealthSyncRunner(auth: auth, service: _health).syncNow().ignore();
      AppSnack.success(context, 'Connected to ${_health.platform.label}');
    } else {
      AppSnack.warning(
        context,
        'Not connected. You can connect any time from Profile.',
      );
    }
    _next();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: ListenableBuilder(
        listenable: _theme,
        builder: (context, _) => switch (_step) {
          FinishStep.appearance => _buildAppearance(),
          FinishStep.reminders => _buildReminders(),
          FinishStep.health => _buildHealth(),
          FinishStep.done => _buildDone(),
        },
      ),
    );
  }

  /// Shared frame for the steps before the last.
  Widget _frame({
    required String title,
    required String subtitle,
    required Widget child,
    required String primaryLabel,
    required VoidCallback onPrimary,
    Widget? icon,
    String? notNowLabel,
  }) {
    return OnboardingStepScaffold(
      key: ValueKey(_step),
      stepIndex: _stepIndex,
      stepCount: _steps.length,
      onBack: _stepIndex > 0 ? _back : null,
      title: title,
      subtitle: subtitle,
      icon: icon,
      busy: _busy,
      primaryLabel: primaryLabel,
      onPrimary: onPrimary,
      secondary: notNowLabel == null
          ? null
          : TextButton(
              onPressed: _busy ? null : _next,
              style: TextButton.styleFrom(
                foregroundColor: AppColours.textSubtle,
                minimumSize: const Size(double.infinity, 44),
              ),
              child: Text(notNowLabel),
            ),
      child: child,
    );
  }

  Widget _buildAppearance() {
    return _frame(
      title: 'Make it yours',
      subtitle: 'Pick a look. You can change it any time in Profile.',
      primaryLabel: 'Continue',
      onPrimary: _next,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final mode in AppThemeMode.values) ...[
                if (mode != AppThemeMode.values.first)
                  const SizedBox(width: 12),
                Expanded(
                  child: ThemeModeOption(
                    mode: mode,
                    selected: _theme.mode == mode,
                    onTap: () => _theme.setMode(mode),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 26),
          const FieldLabel('Accent colour'),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: Column(
              children: [
                for (var row = 0; row < AccentColour.all.length; row += 5) ...[
                  if (row > 0) const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final accent in AccentColour.all.skip(row).take(5))
                        AccentSwatch(
                          accent: accent,
                          selected: _theme.accent.id == accent.id,
                          onTap: () => _theme.setAccent(accent),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReminders() {
    return _frame(
      title: 'Stay on track',
      subtitle:
          'Gentle reminders that stay quiet once you\'ve logged. Pick the '
          'ones you want.',
      icon: const OnboardingHeroIcon(icon: AppIcons.notificationsActiveRounded),
      primaryLabel: _chosenReminders.isEmpty
          ? 'Continue without reminders'
          : 'Turn on reminders',
      onPrimary: _turnOnReminders,
      notNowLabel: _chosenReminders.isEmpty ? null : 'Not now',
      child: Column(
        children: [
          for (var i = 0; i < _choices.length; i++) ...[
            _ReminderTile(
              choice: _choices[i],
              selected: _chosenReminders.contains(i),
              onTap: () => setState(() {
                if (!_chosenReminders.remove(i)) _chosenReminders.add(i);
              }),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          Text(
            Theme.of(context).platform == TargetPlatform.iOS
                ? 'Your iPhone will ask to allow notifications.'
                : 'Your phone will ask to allow notifications.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHealth() {
    final platform = _health.platform;
    return _frame(
      title: 'Connect ${platform.label}',
      subtitle:
          'Bring in weigh-ins from smart scales, and see your steps and '
          'workouts next to what you eat.',
      icon: OnboardingHeroIcon(
        icon: AppIcons.favoriteRounded,
        colour: AppColours.activityBurned,
      ),
      primaryLabel: 'Connect ${platform.label}',
      onPrimary: _connectHealth,
      notNowLabel: 'Not now',
      child: Column(
        children: [
          FeatureRow(
            icon: AppIcons.monitorWeightOutlined,
            colour: AppColours.accentProtein,
            title: 'Weight, both ways',
            body:
                'Weigh-ins from ${platform.appName} come in, and weights you '
                'log here go out.',
          ),
          const SizedBox(height: 18),
          FeatureRow(
            icon: AppIcons.directionsWalkRounded,
            colour: AppColours.activitySteps,
            title: 'Steps and active calories',
            body: 'Read only. Shown on Home. Your calorie goal stays the same.',
          ),
          const SizedBox(height: 18),
          FeatureRow(
            icon: AppIcons.fitnessCenterRounded,
            colour: AppColours.activityBurned,
            title: 'Workouts',
            body: 'Listed on the Activity page with their time and calories.',
          ),
          const SizedBox(height: 18),
          FeatureRow(
            icon: AppIcons.shieldOutlined,
            colour: AppColours.textSubtle,
            title: 'You choose what to share',
            body:
                '${platform.label} asks you next, and you can change it in '
                'its settings at any time.',
          ),
        ],
      ),
    );
  }

  Widget _buildDone() {
    final name = AuthScope.of(context).lastSignInName?.trim().split(' ').first;
    return OnboardingStepScaffold(
      key: const ValueKey(FinishStep.done),
      stepIndex: _stepIndex,
      stepCount: _steps.length,
      onBack: _back,
      icon: OnboardingHeroIcon(
        icon: AppIcons.checkRounded,
        colour: AppColours.success,
      ),
      title: name == null || name.isEmpty
          ? "You're all set"
          : "You're all set, $name",
      subtitle: 'A few things worth knowing as you get started.',
      primaryLabel: 'Start tracking',
      onPrimary: _goHome,
      child: Column(
        children: [
          FeatureRow(
            icon: AppIcons.qrCodeScannerRounded,
            colour: AppColours.accentHydration,
            title: 'Scan to log',
            body:
                'The Scan tab reads a barcode and fills in the food for you. '
                'Star foods you eat often to add them in one tap.',
          ),
          const SizedBox(height: 18),
          FeatureRow(
            icon: AppIcons.emojiEventsRounded,
            colour: AppColours.warning,
            title: 'Streaks and achievements',
            body:
                'Log each day to build a streak and unlock badges. Find them '
                'in Profile.',
          ),
          const SizedBox(height: 18),
          FeatureRow(
            icon: AppIcons.trackChangesRounded,
            colour: AppColours.accentProtein,
            title: 'Smart goals',
            body:
                "They're on. After two weeks of logging and a few weigh-ins, "
                'they tune your calorie target to how your weight really moves.',
          ),
          const SizedBox(height: 18),
          FeatureRow(
            icon: AppIcons.widgetsRounded,
            colour: AppColours.accentSleep,
            title: 'Home Screen widget',
            body:
                'Touch and hold your Home Screen, tap Edit, then Add Widget '
                "to see calories left and your streak.",
          ),
        ],
      ),
    );
  }
}

class _ReminderTile extends StatelessWidget {
  const _ReminderTile({
    required this.choice,
    required this.selected,
    required this.onTap,
  });

  final _ReminderChoice choice;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: selected,
      child: Material(
        color: AppColours.secondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner + 2),
          side: BorderSide(color: AppColours.panelBorder),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.inner + 2),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                AppIconTile(icon: choice.icon, colour: choice.colour, size: 36),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        choice.title,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        choice.subtitle,
                        style: AppTextStyles.bodyMuted.copyWith(
                          color: AppColours.textSubtle,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IgnorePointer(
                  child: Switch(
                    value: selected,
                    onChanged: (_) {},
                    activeThumbColor: AppColours.onPrimary,
                    activeTrackColor: AppColours.primary,
                    inactiveThumbColor: AppColours.textSubtle,
                    inactiveTrackColor: AppColours.surfaceTrack,
                    trackOutlineColor: const WidgetStatePropertyAll(
                      AppColours.transparent,
                    ),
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
