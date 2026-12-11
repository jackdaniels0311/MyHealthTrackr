import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/onboarding_finish_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/onboarding_progress.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

/// Sets or changes the weight goal in three steps: the kind of goal, the
/// weights, then the pace and date.
class GoalsSetupPage extends StatefulWidget {
  const GoalsSetupPage({
    super.key,
    this.existingGoal,
    this.isEditingGoal = false,
    this.closeOnSave = false,
    this.isOnboarding = false,
    this.initialStartingWeightKg,
    this.resume,
    this.progressStore,
  });

  final UserGoal? existingGoal;
  final bool isEditingGoal;
  final bool closeOnSave;

  /// Part of first-run setup: the goal can be skipped, and both saving and
  /// skipping go on to [OnboardingFinishPage].
  final bool isOnboarding;
  final double? initialStartingWeightKg;

  /// Answers and step saved when the app was closed part way through
  /// first-run setup.
  final OnboardingProgress? resume;

  /// Defaults to [OnboardingProgressStore.instance].
  final OnboardingProgressStore? progressStore;

  @override
  State<GoalsSetupPage> createState() => _GoalsSetupPageState();
}

enum _GoalStep { type, weights, pace }

class _GoalsSetupPageState extends State<GoalsSetupPage> {
  static const _lose = 'Lose Weight';
  static const _maintain = 'Maintain Weight';
  static const _gain = 'Gain Weight';

  static const Map<String, (String, IconData)> _typeDetails = {
    _lose: ('Eat a little under what you burn.', AppIcons.trendingDownRounded),
    _maintain: (
      'Stay around your current weight.',
      AppIcons.trendingFlatRounded,
    ),
    _gain: ('Eat a little over what you burn.', AppIcons.trendingUpRounded),
  };

  final GoalService _goalService = const GoalService();
  final WeightHistoryService _weightHistoryService =
      const WeightHistoryService();
  final TextEditingController _targetWeightController = TextEditingController();
  final TextEditingController _startingWeightController =
      TextEditingController();

  int _stepIndex = 0;
  bool _isSubmitting = false;

  String? _goalType;
  DateTime? _goalDate;
  double? _weeklyGoal;

  /// True once the person picks a date themselves; until then the date
  /// follows the pace.
  bool _datePicked = false;

  _GoalStep get _step => _GoalStep.values[_stepIndex];
  bool get _isLastStep => _stepIndex == _GoalStep.values.length - 1;
  bool get _isMaintain => _goalType == _maintain;

  @override
  void initState() {
    super.initState();
    final goal = widget.existingGoal;
    if (goal != null) {
      _goalType = goal.goalType;
      _goalDate = goal.goalDate;
      _weeklyGoal = goal.weeklyGoal;
      _datePicked = true;
      _targetWeightController.text = _formatDecimal(goal.goalWeightKg);
      _startingWeightController.text = _formatDecimal(goal.goalStartWeightKg);
    } else {
      final initialWeight = widget.initialStartingWeightKg;
      if (initialWeight != null && initialWeight > 0) {
        _startingWeightController.text = _formatDecimal(initialWeight);
      }
      _applyResume();
    }
    if (widget.isOnboarding) {
      _targetWeightController.addListener(_rememberTyping);
      _startingWeightController.addListener(_rememberTyping);
    }
  }

  OnboardingProgressStore get _progressStore =>
      widget.progressStore ?? OnboardingProgressStore.instance;

  /// Keeps the answers so far during first-run setup, so closing the app
  /// doesn't lose them.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _rememberProgress();
  }

  void _rememberTyping() {
    if (mounted) _rememberProgress();
  }

  void _rememberProgress() {
    if (!widget.isOnboarding || _isSubmitting) return;
    // Gone on to the last part of setup, which keeps its own progress.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _progressStore.save(
      AuthScope.of(context).session?.userId,
      OnboardingProgress(
        stage: OnboardingStage.goal,
        step: _step.name,
        answers: {
          'profileWeightKg': widget.initialStartingWeightKg,
          'goalType': _goalType,
          'target': _targetWeightController.text,
          'start': _startingWeightController.text,
          'weeklyGoal': _weeklyGoal,
          'goalDate': _goalDate?.toIso8601String(),
          'datePicked': _datePicked,
        },
      ),
    );
  }

  /// Puts back what was answered before the app was closed.
  void _applyResume() {
    final resume = widget.resume;
    if (resume == null || resume.stage != OnboardingStage.goal) return;
    final a = resume.answers;
    String? text(String key) => a[key] is String ? a[key] as String : null;

    if (_typeDetails.containsKey(text('goalType'))) {
      _goalType = text('goalType');
    }
    final target = text('target');
    if (target != null) _targetWeightController.text = target;
    final start = text('start');
    if (start != null) _startingWeightController.text = start;
    final pace = a['weeklyGoal'];
    if (pace is num && _paces.contains(pace.toDouble())) {
      _weeklyGoal = pace.toDouble();
    }
    _goalDate = DateTime.tryParse(text('goalDate') ?? '');
    _datePicked = a['datePicked'] == true && _goalDate != null;
    final step = _GoalStep.values
        .where((s) => s.name == resume.step)
        .firstOrNull;
    if (step != null) {
      // Never past a step whose answer is missing.
      while (_stepIndex < step.index && _canContinue) {
        _stepIndex += 1;
      }
    }
  }

  @override
  void dispose() {
    _targetWeightController.dispose();
    _startingWeightController.dispose();
    super.dispose();
  }

  double? get _start => _parseDecimal(_startingWeightController.text);
  double? get _target =>
      _isMaintain ? _start : _parseDecimal(_targetWeightController.text);

  /// The paces that move in the goal's direction.
  List<double> get _paces => switch (_goalType) {
    _lose =>
      UserGoal.weeklyGoalValues.where((v) => v < 0).toList().reversed.toList(),
    _gain => UserGoal.weeklyGoalValues.where((v) => v > 0).toList(),
    _ => const [0.0],
  };

  void _chooseType(String type) {
    setState(() {
      if (type != _goalType) {
        _goalType = type;
        if (!_paces.contains(_weeklyGoal)) {
          _weeklyGoal = type == _maintain ? 0 : null;
        }
        if (!_datePicked) _goalDate = _suggestedDate();
      }
    });
  }

  void _choosePace(double pace) {
    setState(() {
      _weeklyGoal = pace;
      if (!_datePicked) _goalDate = _suggestedDate();
    });
  }

  /// When the target is reached at the chosen pace, or three months out
  /// for maintaining.
  DateTime? _suggestedDate() {
    final now = DateTime.now();
    if (_isMaintain) return DateTime(now.year, now.month, now.day + 90);
    final start = _start;
    final target = _target;
    final pace = _weeklyGoal;
    if (start == null || target == null || pace == null || pace == 0) {
      return null;
    }
    final weeks = ((target - start) / pace).abs();
    final days = (weeks * 7).ceil().clamp(7, 3650);
    return DateTime(now.year, now.month, now.day + days);
  }

  String? _weightsError() {
    final start = _start;
    final target = _parseDecimal(_targetWeightController.text);
    if (start == null || start <= 0 || start > 1000) return null;
    if (_isMaintain || target == null || target <= 0 || target > 1000) {
      return null;
    }
    if (_goalType == _lose && target >= start) {
      return 'Your target should be below your current weight.';
    }
    if (_goalType == _gain && target <= start) {
      return 'Your target should be above your current weight.';
    }
    return null;
  }

  bool get _canContinue => switch (_step) {
    _GoalStep.type => _goalType != null,
    _GoalStep.weights =>
      _validWeight(_start) && _validWeight(_target) && _weightsError() == null,
    _GoalStep.pace => _weeklyGoal != null && _goalDate != null,
  };

  static bool _validWeight(double? kg) => kg != null && kg > 0 && kg <= 1000;

  Future<void> _pickGoalDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _goalDate ?? today.add(const Duration(days: 30)),
      firstDate: today,
      lastDate: DateTime(now.year + 10, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _goalDate = picked;
      _datePicked = true;
    });
  }

  void _goBack() {
    if (_isSubmitting) return;
    if (_stepIndex == 0) {
      if (!widget.isOnboarding) Navigator.of(context).maybePop();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _stepIndex -= 1);
  }

  Future<void> _goNext() async {
    if (_isSubmitting || !_canContinue) return;
    FocusScope.of(context).unfocus();
    if (_isLastStep) {
      await _submitGoal();
      return;
    }
    setState(() {
      _stepIndex += 1;
      if (_step == _GoalStep.pace && !_datePicked) {
        _goalDate = _suggestedDate() ?? _goalDate;
      }
    });
  }

  Future<void> _finishOnboarding({String? message}) async {
    _isSubmitting = true;
    await _progressStore.save(
      AuthScope.of(context).session?.userId,
      const OnboardingProgress(stage: OnboardingStage.finish),
    );
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => OnboardingFinishPage(goalMessage: message),
      ),
      (_) => false,
    );
  }

  Future<void> _submitGoal() async {
    final targetWeight = _target;
    final startingWeight = _start;
    final goalType = _goalType;
    final goalDate = _goalDate;
    final weeklyGoal = _weeklyGoal;

    if (targetWeight == null ||
        startingWeight == null ||
        goalType == null ||
        goalDate == null ||
        weeklyGoal == null) {
      AppSnack.warning(context, 'Please complete each goal step first.');
      return;
    }

    setState(() => _isSubmitting = true);

    final authController = AuthScope.of(context);

    try {
      final savedGoal = await authController.withAuthenticatedSession((
        session,
      ) async {
        final savedGoal = await _goalService.saveGoal(
          session: session,
          goal: UserGoal(
            goalId: widget.existingGoal?.goalId,
            userId: widget.existingGoal?.userId,
            goalType: goalType,
            goalWeightKg: targetWeight,
            goalDate: goalDate,
            goalStartWeightKg: startingWeight,
            weeklyGoal: weeklyGoal,
            goalStartDate: widget.existingGoal?.goalStartDate,
          ),
        );

        if (widget.isEditingGoal) {
          await _weightHistoryService.logCurrentWeight(
            session: session,
            weightKg: startingWeight,
            recordedAt: DateTime.now(),
          );
        }

        return savedGoal;
      });

      if (!mounted) return;

      if (widget.closeOnSave) {
        Navigator.of(context).pop<UserGoal>(savedGoal);
        return;
      }

      if (widget.isOnboarding) {
        await _finishOnboarding(message: 'Goal saved');
        return;
      }

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) =>
              const HomePage(successMessage: 'Goal created successfully'),
        ),
        (_) => false,
      );
    } on AuthFailure catch (error) {
      await _handleUnauthorizedSession(message: error.message);
    } catch (error) {
      if (!mounted) return;
      AppSnack.error(context, 'Unable to save goal: $error');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleUnauthorizedSession({required String message}) async {
    await AuthScope.of(context).logout();

    if (!mounted) return;

    Navigator.pushNamedAndRemoveUntil(
      context,
      StartPage.routeName,
      (_) => false,
      arguments: StartPageMessage(message),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (title, subtitle) = _heading();
    final onboarding = widget.isOnboarding;
    return PopScope(
      canPop: !onboarding && _stepIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _stepIndex > 0) _goBack();
      },
      child: OnboardingStepScaffold(
        stepIndex: _stepIndex,
        stepCount: _GoalStep.values.length,
        onBack: _stepIndex > 0 || !onboarding ? _goBack : null,
        backIcon: _stepIndex == 0
            ? AppIcons.closeRounded
            : AppIcons.chevronLeftRounded,
        backLabel: _stepIndex == 0 ? 'Close' : 'Back',
        onSkip: onboarding ? () => _finishOnboarding() : null,
        skipLabel: 'Later',
        title: title,
        subtitle: subtitle,
        busy: _isSubmitting,
        primaryLabel: _isLastStep
            ? (widget.isEditingGoal ? 'Update goal' : 'Save goal')
            : 'Continue',
        onPrimary: _canContinue ? _goNext : null,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: KeyedSubtree(
            key: ValueKey(_step),
            child: switch (_step) {
              _GoalStep.type => _buildTypeStep(),
              _GoalStep.weights => _buildWeightsStep(),
              _GoalStep.pace => _buildPaceStep(),
            },
          ),
        ),
      ),
    );
  }

  (String, String) _heading() => switch (_step) {
    _GoalStep.type => (
      widget.isEditingGoal ? 'Update your goal' : "What's your goal?",
      widget.isOnboarding
          ? 'Your daily calories and macros are built around it. You can '
                'change it any time.'
          : 'Your daily calories and macros are built around it.',
    ),
    _GoalStep.weights => (
      _isMaintain ? 'Your current weight' : 'Where are you heading?',
      _isMaintain
          ? "We'll aim to keep you within a kilo or two of this."
          : 'Your weight today, and the weight you want to reach.',
    ),
    _GoalStep.pace => (
      _isMaintain ? 'Check in by' : 'Pick a pace',
      _isMaintain
          ? 'A date to look back on how it went.'
          : 'Slower is easier to stick with. We work out the date for you.',
    ),
  };

  Widget _buildTypeStep() {
    return Column(
      children: [
        for (final type in const [_lose, _maintain, _gain]) ...[
          ChoiceTile(
            title: type,
            subtitle: _typeDetails[type]!.$1,
            icon: _typeDetails[type]!.$2,
            iconColour: AppColours.accentProtein,
            selected: _goalType == type,
            onTap: () => _chooseType(type),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildWeightsStep() {
    final error = _weightsError();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _weightField(
                label: 'Current weight',
                controller: _startingWeightController,
              ),
            ),
            if (!_isMaintain) ...[
              const SizedBox(width: 12),
              Expanded(
                child: _weightField(
                  label: 'Target weight',
                  controller: _targetWeightController,
                ),
              ),
            ],
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error,
            style: AppTextStyles.body.copyWith(
              color: AppColours.danger,
              fontSize: 14,
            ),
          ),
        ],
        if (widget.isEditingGoal) ...[
          const SizedBox(height: 14),
          Text(
            'Your current weight is also added to your weight history.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
        ],
      ],
    );
  }

  Widget _weightField({
    required String label,
    required TextEditingController controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          style: AppTextStyles.body.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
          decoration: InputDecoration(
            hintText: '0',
            suffixText: 'kg',
            suffixStyle: AppTextStyles.body.copyWith(
              color: AppColours.textSubtle,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPaceStep() {
    final date = _goalDate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isMaintain) ...[
          const FieldLabel('Each week'),
          for (final pace in _paces) ...[
            ChoiceTile(
              title: _paceLabel(pace),
              subtitle: _paceHint(pace),
              dense: true,
              selected: _weeklyGoal == pace,
              onTap: () => _choosePace(pace),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 16),
        ],
        FieldLabel(_isMaintain ? 'Check-in date' : 'Target date'),
        PickerField(
          icon: AppIcons.eventRounded,
          value: date == null ? null : UserGoal.formatDate(date),
          placeholder: 'Choose a date',
          onTap: _pickGoalDate,
        ),
        if (!_isMaintain && date != null && !_datePicked) ...[
          const SizedBox(height: 8),
          Text(
            'Worked out from your pace. Tap to change it.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
        ],
      ],
    );
  }

  static String _paceLabel(double value) {
    if (value == 0) return 'Maintain current weight';
    final direction = value < 0 ? 'Lose' : 'Gain';
    final kg = value.abs();
    final text = kg == kg.roundToDouble()
        ? kg.toStringAsFixed(0)
        : kg.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
    return '$direction $text kg';
  }

  static String? _paceHint(double value) => switch (value.abs()) {
    0.25 => 'Gentle',
    0.5 => 'Steady, and the most common choice',
    0.75 => 'Ambitious',
    1.0 => 'Fast. Hard to keep up for long',
    _ => null,
  };

  double? _parseDecimal(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed);
  }

  String _formatDecimal(double value) {
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }
}
