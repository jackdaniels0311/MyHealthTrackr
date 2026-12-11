import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/nutrition_targets_service.dart';
import 'package:myhealthtrackr/services/smart_goals_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/smart_goals_card.dart';

class NutritionGoalsPage extends StatefulWidget {
  const NutritionGoalsPage({
    super.key,
    this.nutritionTargetsService = const NutritionTargetsService(),
    this.smartGoalsService = const SmartGoalsService(),
  });

  final NutritionTargetsService nutritionTargetsService;
  final SmartGoalsService smartGoalsService;

  @override
  State<NutritionGoalsPage> createState() => _NutritionGoalsPageState();
}

class _NutritionGoalsPageState extends State<NutritionGoalsPage> {
  static Color get _panelBorder => AppColours.panelBorder;
  static Color get _mutedText => AppColours.textSubtle;

  NutritionTargetsService get _nutritionTargetsService =>
      widget.nutritionTargetsService;
  SmartGoalsService get _smartGoalsService => widget.smartGoalsService;

  NutritionTargets? _nutritionTargets;
  SmartGoals? _smartGoals;
  bool _savingSmartGoals = false;
  bool _isLoading = true;
  bool _hasLoadedTargets = false;
  String? _errorMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasLoadedTargets) return;
    _hasLoadedTargets = true;
    _loadNutritionGoals();
  }

  Future<void> _loadNutritionGoals({bool showLoader = true}) async {
    if (showLoader) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    final authController = AuthScope.of(context);

    try {
      // Smart goals load first: their weekly check can change the targets.
      final smartGoals = await authController.withAuthenticatedSession(
        (session) => _fetchSmartGoalsOrNull(session: session),
      );
      final nutritionTargets = await authController.withAuthenticatedSession(
        (session) => _fetchNutritionTargetsOrNull(session: session),
      );

      if (!mounted) return;

      setState(() {
        _smartGoals = smartGoals;
        _nutritionTargets = nutritionTargets;
        _isLoading = false;
        _errorMessage = null;
      });
    } on AuthFailure catch (error) {
      await _handleUnauthorizedSession(message: error.message);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Unable to load nutrition goals: $error';
      });
    }
  }

  Future<NutritionTargets?> _fetchNutritionTargetsOrNull({
    required AuthSession session,
  }) async {
    try {
      return await _nutritionTargetsService.fetchNutritionTargets(
        session: session,
      );
    } on ApiFailure catch (error) {
      if (error.statusCode == 400 || error.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  /// Smart goals are extra: if they fail to load the rest of the page still
  /// shows, just without their card.
  Future<SmartGoals?> _fetchSmartGoalsOrNull({
    required AuthSession session,
  }) async {
    try {
      return await _smartGoalsService.fetch(session: session);
    } on ApiFailure {
      return null;
    }
  }

  Future<void> _changeSmartGoals(
    Future<SmartGoals> Function(AuthSession session) change, {
    required String failureMessage,
  }) async {
    setState(() => _savingSmartGoals = true);
    final authController = AuthScope.of(context);
    try {
      final smartGoals = await authController.withAuthenticatedSession(change);
      final nutritionTargets = await authController.withAuthenticatedSession(
        (session) => _fetchNutritionTargetsOrNull(session: session),
      );
      if (!mounted) return;
      setState(() {
        _smartGoals = smartGoals;
        _nutritionTargets = nutritionTargets ?? _nutritionTargets;
      });
    } on AuthFailure catch (error) {
      await _handleUnauthorizedSession(message: error.message);
    } on ApiFailure {
      if (!mounted) return;
      AppSnack.show(context, failureMessage, type: AppSnackType.error);
    } finally {
      if (mounted) setState(() => _savingSmartGoals = false);
    }
  }

  Future<void> _toggleSmartGoals(bool enabled) => _changeSmartGoals(
    (session) =>
        _smartGoalsService.setEnabled(session: session, enabled: enabled),
    failureMessage: enabled
        ? 'Couldn\'t turn smart adjustments on. Try again.'
        : 'Couldn\'t turn smart adjustments off. Try again.',
  );

  Future<void> _resetSmartGoals() => _changeSmartGoals(
    (session) => _smartGoalsService.reset(session: session),
    failureMessage: 'Couldn\'t reset your target. Try again.',
  );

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
    return Scaffold(
      backgroundColor: AppColours.background,
      body: Stack(
        children: [
          SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(context),
                  const SizedBox(height: 18),
                  _buildBody(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Padding(
          padding: EdgeInsets.only(top: 80),
          child: CircularProgressIndicator(color: AppColours.primary),
        ),
      );
    }

    if (_errorMessage != null) {
      return _buildErrorState();
    }

    if (_nutritionTargets == null) {
      return _buildEmptyState();
    }

    final nutritionTargets = _nutritionTargets!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildNutritionHero(nutritionTargets),
        if (_smartGoals != null) ...[
          const SizedBox(height: 22),
          _buildSection(
            title: 'Smart adjustments',
            subtitle:
                'Fine-tunes your calorie target each week from your real weight trend and what you log.',
            child: SmartGoalsCard(
              smartGoals: _smartGoals!,
              busy: _savingSmartGoals,
              onToggle: _toggleSmartGoals,
              onReset: _resetSmartGoals,
            ),
          ),
        ],
        const SizedBox(height: 22),
        _buildSection(
          title: 'Daily targets',
          subtitle:
              'Your current recommended daily calorie, macro, and hydration goals.',
          child: Column(
            children: [
              _DetailRow(
                label: 'Calories',
                value:
                    '${_formatNumber(nutritionTargets.recommendedCaloriesKcal)} kcal',
                icon: AppIcons.localFireDepartmentRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Protein',
                value:
                    '${_formatNumber(nutritionTargets.recommendedProteinG)} g',
                icon: AppIcons.fitnessCenterRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Carbs',
                value: '${_formatNumber(nutritionTargets.recommendedCarbsG)} g',
                icon: AppIcons.grainRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Fat',
                value: '${_formatNumber(nutritionTargets.recommendedFatG)} g',
                icon: AppIcons.opacityRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Fibre',
                value: '${_formatNumber(nutritionTargets.recommendedFibreG)} g',
                icon: AppIcons.ecoRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Sugar max',
                value:
                    '${_formatNumber(nutritionTargets.recommendedSugarGMax)} g',
                icon: AppIcons.icecreamOutlined,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Water',
                value:
                    '${_formatNumber(nutritionTargets.recommendedWaterMl)} ml',
                icon: AppIcons.waterDropRounded,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        _buildSection(
          title: 'Profile and goal inputs',
          subtitle:
              'The user profile and goal values used to calculate these nutrition goals.',
          child: Column(
            children: [
              _DetailRow(
                label: 'Goal type',
                value: nutritionTargets.goalType,
                icon: AppIcons.flagRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Weekly goal',
                value:
                    '${_formatNumber(nutritionTargets.weeklyGoalKg)} kg / week',
                icon: AppIcons.trendingUpRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Age used',
                value: '${nutritionTargets.ageYears} years',
                icon: AppIcons.cakeOutlined,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Weight used',
                value: '${_formatNumber(nutritionTargets.weightKg)} kg',
                icon: AppIcons.monitorWeightOutlined,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Height used',
                value: '${_formatNumber(nutritionTargets.heightCm)} cm',
                icon: AppIcons.heightRounded,
              ),
              const AppRowDivider(),
              _DetailRow(
                label: 'Activity level',
                value: nutritionTargets.activityLevel,
                icon: AppIcons.directionsRunRounded,
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton(
            onPressed: () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColours.surfaceRaised,
              foregroundColor: AppColours.onDark,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
            ),
            child: Text(
              'Back',
              style: AppTextStyles.button.copyWith(fontSize: 17),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      color: AppColours.background.withValues(alpha: 0.96),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColours.surfaceRaised,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              onPressed: () => Navigator.pop(context),
              icon: Icon(AppIcons.arrowBackRounded, color: AppColours.onDark),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nutrition targets',
                  style: AppTextStyles.headline.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'An overview of your nutritional goals.',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: _mutedText,
                    fontSize: 15,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.cloudOffRounded, size: 42, color: AppColours.primary),
          const SizedBox(height: 16),
          Text(
            'Unable to load nutrition goals',
            style: AppTextStyles.title.copyWith(
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _errorMessage ?? 'Something went wrong.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMuted.copyWith(
              color: _mutedText,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _loadNutritionGoals,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColours.primary,
                foregroundColor: AppColours.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.inner),
                ),
              ),
              child: Text(
                'Try again',
                style: AppTextStyles.button.copyWith(fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColours.primary.withValues(alpha: 0.18),
            ),
            child: Icon(
              AppIcons.queryStatsRounded,
              color: AppColours.primary,
              size: 34,
            ),
          ),
          const SizedBox(height: 22),
          Text(
            'No nutrition goals available yet',
            style: AppTextStyles.headline.copyWith(
              fontSize: 30,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Complete the user health profile and goal so personalised nutrition goals can be generated and shown here.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: _mutedText,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNutritionHero(NutritionTargets nutritionTargets) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _panelBorder),
        boxShadow: const [
          BoxShadow(
            color: AppColours.shadowStrong,
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: AppColours.background.withValues(alpha: 0.46),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              nutritionTargets.goalType,
              style: AppTextStyles.label.copyWith(
                color: _mutedText,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '${_formatNumber(nutritionTargets.recommendedCaloriesKcal)} kcal per day',
            style: AppTextStyles.headline.copyWith(
              fontSize: 30,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Protein ${_formatNumber(nutritionTargets.recommendedProteinG)} g, carbs ${_formatNumber(nutritionTargets.recommendedCarbsG)} g, fat ${_formatNumber(nutritionTargets.recommendedFatG)} g.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: _mutedText,
              fontSize: 15,
            ),
          ),
          if (nutritionTargets.tdeeCorrectionKcal.round() != 0) ...[
            const SizedBox(height: 6),
            Text(
              _correctionLine(nutritionTargets.tdeeCorrectionKcal),
              key: const ValueKey('smart-goals-hero-line'),
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.primary,
                fontSize: 15,
              ),
            ),
          ],
          if (nutritionTargets.calorieFloorNote case final note?) ...[
            const SizedBox(height: 6),
            Text(
              note,
              key: const ValueKey('calorie-floor-line'),
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.warning,
                fontSize: 15,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Hydration target ${_formatNumber(nutritionTargets.recommendedWaterMl)} ml per day.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: _mutedText,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return AppDetailSection(title: title, subtitle: subtitle, child: child);
  }

  static String _correctionLine(double correctionKcal) {
    final change = correctionKcal.round();
    return 'Includes a smart adjustment of '
        '${change > 0 ? '+' : '-'}${change.abs()} kcal from your weight trend.';
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }

    return value.toStringAsFixed(1);
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return AppDetailRow(label: label, value: value, icon: icon);
  }
}
