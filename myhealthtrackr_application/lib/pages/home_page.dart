import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/barcode_scanner_page.dart';
import 'package:myhealthtrackr/pages/activity_page.dart';
import 'package:myhealthtrackr/pages/diary_page.dart';
import 'package:myhealthtrackr/pages/health_sync_page.dart';
import 'package:myhealthtrackr/pages/log_weight_page.dart';
import 'package:myhealthtrackr/pages/notifications_page.dart';
import 'package:myhealthtrackr/pages/profile_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/achievement_celebration.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/avatar_service.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_runner.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/health/manual_workouts.dart';
import 'package:myhealthtrackr/services/home_widget_sync.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/nutrition_targets_service.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/themes/meal_visuals.dart';
import 'package:myhealthtrackr/pages/food_search_page.dart';
import 'package:myhealthtrackr/widgets/app_bottom_nav.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/widgets/activity_card.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/log_workout_sheet.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';
import 'package:myhealthtrackr/widgets/profile_avatar.dart';
import 'package:myhealthtrackr/widgets/streak_badge.dart';
import 'package:myhealthtrackr/widgets/water_tracker_card.dart';
import 'package:myhealthtrackr/widgets/weight_progress_card.dart';

/// Home screen shown after successful login
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.successMessage});

  static const routeName = '/home';

  final String? successMessage;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with ReloadAfterOfflineSync<HomePage> {
  static Color get _mutedText => AppColours.textSubtle;
  static Color get _trackColour => AppColours.surfaceTrack;
  static Color get _proteinColour => AppColours.accentProtein;
  static Color get _fatColour => AppColours.accentFat;
  static Color get _carbColour => AppColours.accentCarbs;

  final MealLoggingService _mealLoggingService = const MealLoggingService();
  final NutritionTargetsService _nutritionTargetsService =
      const NutritionTargetsService();
  final ProfileService _profileService = const ProfileService();
  final WeightHistoryService _weightHistoryService =
      const WeightHistoryService();
  final WaterService _waterService = const WaterService();
  final AvatarService _avatarService = const AvatarService();
  final StreakService _streakService = const StreakService();

  bool _hasLoadedDashboard = false;
  bool _isLoadingDashboard = true;
  String? _dashboardErrorMessage;
  DiaryDayData? _todayDiary;
  WaterDayData? _todayWater;
  NutritionTargets? _nutritionTargets;
  List<WeightEntryData> _weightEntries = const [];
  String _initials = '';

  List<CalorieBreakdownSegment> get _mealBreakdownSegments {
    final diary = _todayDiary ?? DiaryDayData.empty(DateTime.now());
    final sectionsByMeal = {
      for (final section in diary.sections) section.mealType: section,
    };

    return MealLoggingService.calorieMealTypes
        .map((mealType) {
          final section =
              sectionsByMeal[mealType] ??
              DiaryMealSection(mealType: mealType, items: const []);
          return CalorieBreakdownSegment(
            label: mealType,
            calories: section.totalCalories,
            colour: MealVisuals.forType(mealType).accent,
          );
        })
        .toList(growable: false);
  }

  List<_ProgressStat> get _macros {
    final diary = _todayDiary ?? DiaryDayData.empty(DateTime.now());
    return <_ProgressStat>[
      _ProgressStat(
        label: 'Protein',
        icon: AppIcons.kebabDiningRounded,
        value: diary.totalProtein,
        goal: _nutritionTargets?.recommendedProteinG,
        unit: 'g',
        accent: _proteinColour,
      ),
      _ProgressStat(
        label: 'Carbs',
        icon: AppIcons.bakeryDiningRounded,
        value: diary.totalCarbs,
        goal: _nutritionTargets?.recommendedCarbsG,
        unit: 'g',
        accent: _carbColour,
      ),
      _ProgressStat(
        label: 'Fat',
        icon: AppIcons.cookieRounded,
        value: diary.totalFat,
        goal: _nutritionTargets?.recommendedFatG,
        unit: 'g',
        accent: _fatColour,
      ),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasLoadedDashboard) return;
    _hasLoadedDashboard = true;
    ManualWorkoutsService.instance.initialize();
    _showInitialSuccessMessage();
    _loadDashboard();
  }

  @override
  Widget build(BuildContext context) {
    const horizontalPadding = 20.0;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColours.background,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _loadDashboard,
            color: AppColours.primary,
            backgroundColor: AppColours.secondary,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(
                horizontalPadding,
                16,
                horizontalPadding,
                32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppPageHeader(
                    subtitle: _formattedToday(),
                    title: 'Today',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: StreakChip(
                            userId: AuthScope.of(context).session?.userId,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: NotificationBellButton(
                            onPressed: _openNotifications,
                          ),
                        ),
                        const SizedBox(width: 10),
                        _buildProfileButton(),
                      ],
                    ),
                  ),
                  const PendingSyncIndicator(padding: EdgeInsets.only(top: 16)),
                  const SizedBox(height: 20),
                  if (_isLoadingDashboard && _todayDiary == null)
                    _buildLoadingState()
                  else if (_dashboardErrorMessage != null &&
                      _todayDiary == null)
                    _buildErrorState()
                  else ...[
                    _buildHeroCard(),
                    _buildActivity(),
                    const SizedBox(height: 12),
                    _buildMacroCard(),
                    const SizedBox(height: 12),
                    WaterTrackerCard(
                      data:
                          _todayWater ??
                          WaterDayData.empty(DateTime.now()).withFallbackTarget(
                            _nutritionTargets?.recommendedWaterMl,
                          ),
                      showEntries: false,
                      compact: true,
                      onChanged: (water) {
                        setState(() => _todayWater = water);
                        HomeWidgetSync.instance.updateWaterDay(water);
                        _syncReminderProgress();
                        _loadStreak(AuthScope.of(context));
                      },
                    ),
                    const SizedBox(height: 28),
                    AppSectionHeader(
                      title: 'Meals',
                      action: TextButton(
                        onPressed: () =>
                            Navigator.of(context).pushNamedAndRemoveUntil(
                              DiaryPage.routeName,
                              (route) => false,
                            ),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColours.primary,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(
                          'Open diary',
                          style: AppTextStyles.button.copyWith(
                            fontSize: 14,
                            color: AppColours.primary,
                          ),
                        ),
                      ),
                    ),
                    _buildMealList(),
                    const SizedBox(height: 28),
                    WeightProgressCard(
                      entries: _weightEntries,
                      onLogCurrentWeight: _openLogWeightPage,
                      onSelectEntry: _openWeightEntryEditor,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: const AppBottomNav(current: AppTab.home),
      ),
    );
  }

  Future<void> _openNotifications() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const NotificationsPage()));
    if (!mounted) return;
    await _loadDashboard();
  }

  /// Tells reminders what is already done today so those are skipped.
  void _syncReminderProgress() {
    final diary = _todayDiary;
    if (diary == null) return;
    final now = DateTime.now();
    final done = <ReminderKind>{};
    for (final section in diary.sections) {
      if (section.items.isEmpty) continue;
      for (final kind in ReminderKind.values) {
        if (kind.mealType == section.mealType) done.add(kind);
      }
    }
    final water = _todayWater;
    final waterTarget = water?.targetMl;
    if (water != null && waterTarget != null && water.totalMl >= waterTarget) {
      done.addAll(ReminderKindInfo.waterKinds);
    }
    final weighedToday = _weightEntries.any((entry) {
      if (entry.id == 0) return false; // profile fallback, not a log
      final at = entry.recordedAt.toLocal();
      return at.year == now.year && at.month == now.month && at.day == now.day;
    });
    if (weighedToday) done.add(ReminderKind.weighIn);
    ReminderService.instance.updateTodayProgress(done);
  }

  Widget _buildProfileButton() {
    final userId = AuthScope.of(context).session?.userId;

    return Semantics(
      button: true,
      label: 'Open profile',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('home-profile-avatar'),
        onTap: () => Navigator.of(
          context,
        ).pushNamedAndRemoveUntil(ProfilePage.routeName, (route) => false),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: ValueListenableBuilder<ProfileAvatar>(
            valueListenable: AvatarStore.instance,
            builder: (context, _, _) => ProfileAvatarView(
              avatar: AvatarStore.instance.valueFor(userId),
              initials: _initials,
              size: 44,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroCard() {
    final diary = _todayDiary ?? DiaryDayData.empty(DateTime.now());

    return CalorieBreakdownCard(
      title: 'Calories',
      caloriesConsumed: diary.totalCalories,
      calorieGoal: _nutritionTargets?.recommendedCaloriesKcal,
      segments: _mealBreakdownSegments,
      stats: const [],
      helperText: _nutritionTargets == null
          ? 'Complete your health profile to get a daily calorie target.'
          : null,
    );
  }

  /// Burned, steps and workouts from Apple Health or Health Connect, plus
  /// workouts logged by hand. Offers to connect when sync is off and
  /// nothing has been logged today.
  Widget _buildActivity() {
    final health = HealthSyncService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([health, health.manual]),
      builder: (context, _) {
        final showStats =
            health.enabled ||
            health.platform == HealthPlatform.none ||
            health.manual.onDay(DateTime.now()).isNotEmpty;
        final Widget card = showStats
            ? ActivityCard(
                burnedKcal: health.activeCaloriesToday,
                steps: health.stepsToday,
                workouts: health.workoutsToday,
                onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const ActivityPage()),
                ),
              )
            : ActivityConnectCard(
                platformLabel: health.platform.label,
                onTap: _openHealthSync,
                onLogWorkout: _logWorkout,
              );
        return Padding(padding: const EdgeInsets.only(top: 12), child: card);
      },
    );
  }

  Future<void> _logWorkout() async {
    await showLogWorkoutSheet(context);
  }

  Future<void> _openHealthSync() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const HealthSyncPage()),
    );
    if (mounted) _syncHealthIfDue(AuthScope.of(context));
  }

  Widget _buildMacroCard() {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, stat) in _macros.indexed) ...[
            if (index > 0) const SizedBox(width: 16),
            Expanded(child: _buildMacro(stat)),
          ],
        ],
      ),
    );
  }

  Widget _buildMacro(_ProgressStat stat) {
    final goal = stat.goal;
    final hasGoal = goal != null && goal > 0;
    final progress = hasGoal ? (stat.value / goal).clamp(0.0, 1.0) : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AppIconTile(icon: stat.icon, colour: stat.accent, size: 26),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                stat.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.label.copyWith(
                  color: _mutedText,
                  fontSize: 13,
                  letterSpacing: 0,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: _formatMetric(stat.value.roundToDouble()),
                style: AppTextStyles.title.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextSpan(
                text: hasGoal
                    ? ' / ${_formatMetric(goal.roundToDouble())} ${stat.unit}'
                    : ' ${stat.unit}',
                style: AppTextStyles.label.copyWith(
                  color: _mutedText,
                  fontSize: 13,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress.toDouble(),
            minHeight: 4,
            backgroundColor: _trackColour,
            valueColor: AlwaysStoppedAnimation<Color>(stat.accent),
          ),
        ),
      ],
    );
  }

  Widget _buildMealList() {
    final diary = _todayDiary ?? DiaryDayData.empty(DateTime.now());
    final sectionsByMeal = {
      for (final section in diary.sections) section.mealType: section,
    };
    final mealTypes = MealLoggingService.calorieMealTypes;

    return DecoratedBox(
      decoration: AppCard.decoration,
      child: Column(
        children: [
          for (final (index, mealType) in mealTypes.indexed) ...[
            if (index > 0)
              Divider(height: 1, indent: 64, color: AppColours.panelBorder),
            _buildMealRow(
              mealType,
              sectionsByMeal[mealType] ??
                  DiaryMealSection(mealType: mealType, items: const []),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMealRow(String mealType, DiaryMealSection section) {
    final visual = MealVisuals.forType(mealType);
    final names = section.items.map((item) => item.name).join(', ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: [
          AppIconTile(icon: visual.icon, colour: visual.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mealType,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  names.isEmpty ? 'Nothing logged' : names,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: _mutedText,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (section.items.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              CalorieBreakdownCard.formatCalories(section.totalCalories),
              style: AppTextStyles.body.copyWith(
                color: _mutedText,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ],
          const SizedBox(width: 10),
          AppRoundIconButton(
            icon: Icons.add_rounded,
            tooltip: 'Add to $mealType',
            onPressed: () => _openSearchForMeal(mealType),
          ),
        ],
      ),
    );
  }

  Future<void> _openSearchForMeal(String mealType) async {
    final selection = await Navigator.of(context).push<FoodSearchSelection>(
      MaterialPageRoute<FoodSearchSelection>(
        builder: (context) => FoodSearchPage(
          initialMealType: mealType,
          showSavedMealsTab: true,
          openProductDetailsOnSelect: true,
          openSavedMealLogOnSelect: true,
          logDate: DateTime.now(),
        ),
      ),
    );
    if (!mounted) return;

    if (selection?.openBarcodeScanner == true) {
      await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (context) => BarcodeScannerPage(
            initialMealType: mealType,
            logDate: DateTime.now(),
          ),
        ),
      );
      if (!mounted) return;
    } else {
      final loggedMealType = selection?.loggedMealType;
      if (loggedMealType != null && loggedMealType.trim().isNotEmpty) {
        AppSnack.success(context, 'Item added to $loggedMealType.');
      }
    }
    await _loadDashboard();
  }

  Widget _buildLoadingState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: CircularProgressIndicator(color: AppColours.primary),
    );
  }

  Widget _buildErrorState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColours.panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Unable to load dashboard',
            style: AppTextStyles.title.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _dashboardErrorMessage ?? 'Something went wrong.',
            style: AppTextStyles.bodyMuted.copyWith(color: _mutedText),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _loadDashboard,
            style: FilledButton.styleFrom(
              backgroundColor: AppColours.primary,
              foregroundColor: AppColours.onPrimary,
            ),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  @override
  void onOfflineLogsSynced() => _loadDashboard();

  Future<void> _loadDashboard() async {
    setState(() {
      _isLoadingDashboard = true;
      _dashboardErrorMessage = null;
    });

    final authController = AuthScope.of(context);
    _loadAvatar(authController);
    _loadStreak(authController);

    try {
      final snapshot = await authController.withAuthenticatedSession((
        session,
      ) async {
        final today = DateTime.now();
        final waterFuture = _waterService.fetchDay(
          session: session,
          date: today,
        );
        final diary = await _mealLoggingService.fetchDiaryDay(
          session: session,
          date: today,
        );
        final nutritionTargets = await _fetchNutritionTargetsOrNull(
          session: session,
        );
        final water = (await waterFuture).withFallbackTarget(
          nutritionTargets?.recommendedWaterMl,
        );
        final profile = await _profileService.fetchProfile(session: session);
        final fetchedWeightEntries = await _weightHistoryService
            .fetchWeightEntries(session: session);

        final weightEntries = fetchedWeightEntries.isNotEmpty
            ? fetchedWeightEntries
            : _fallbackWeightEntries(profile);

        return _DashboardSnapshot(
          diary: diary,
          water: water,
          nutritionTargets: nutritionTargets,
          weightEntries: weightEntries,
          initials: profile.initials,
        );
      });

      if (!mounted) return;

      setState(() {
        _todayDiary = snapshot.diary;
        _todayWater = snapshot.water;
        _nutritionTargets = snapshot.nutritionTargets;
        _weightEntries = snapshot.weightEntries;
        _initials = snapshot.initials;
        _isLoadingDashboard = false;
      });
      _syncReminderProgress();
      HomeWidgetSync.instance.updateCalories(
        date: snapshot.diary.date,
        eatenKcal: snapshot.diary.totalCalories,
        goalKcal: snapshot.nutritionTargets?.recommendedCaloriesKcal,
      );
      HomeWidgetSync.instance.updateWaterDay(snapshot.water);
      HomeWidgetSync.instance.updateWeight(snapshot.weightEntries);
      if (snapshot.weightEntries.isNotEmpty) {
        // Kept for the calorie estimate when a workout is logged by hand.
        ManualWorkoutsService.instance.setBodyWeight(
          snapshot.weightEntries.last.weightKg,
        );
      }
      _syncHealthIfDue(authController);
    } on AuthFailure catch (error) {
      await _handleUnauthorizedSession(message: error.message);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _dashboardErrorMessage = error.message;
        _isLoadingDashboard = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _dashboardErrorMessage =
            'Unable to load your dashboard right now. Please try again.';
        _isLoadingDashboard = false;
      });
    }
  }

  /// Pulls new weigh-ins and today's active calories from Apple Health or
  /// Health Connect when sync is on. Runs after Home has loaded so it never
  /// holds it up, and reloads Home only if a weigh-in came in.
  Future<void> _syncHealthIfDue(AuthController authController) async {
    final result = await HealthSyncRunner(
      auth: authController,
      weights: _weightHistoryService,
    ).syncIfDue();
    if (!mounted || result == null || result.importedWeights == 0) return;
    await _loadDashboard();
  }

  /// Loads the profile picture on its own so a slow or failed picture never
  /// holds up the rest of Home. The last known picture stays on failure.
  Future<void> _loadAvatar(AuthController authController) async {
    try {
      await authController.withAuthenticatedSession(
        (session) => _avatarService.fetchAvatar(session: session),
      );
    } catch (_) {}
  }

  /// Loads the logging streak on its own, like the picture, so it never
  /// holds up Home. The last known streak stays on failure. Badges follow,
  /// since logging is what earns them, and new ones are celebrated here.
  Future<void> _loadStreak(AuthController authController) async {
    try {
      await authController.withAuthenticatedSession(
        (session) => _streakService.fetchStreak(session: session),
      );
    } catch (_) {}
    if (!mounted) return;
    await AchievementCelebration.refresh(context, authController);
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

  List<WeightEntryData> _fallbackWeightEntries(UserProfile profile) {
    final weightKg = profile.weightKg;
    if (weightKg == null || weightKg <= 0) {
      return const [];
    }

    return <WeightEntryData>[
      WeightEntryData(
        id: 0,
        userId: profile.userId,
        weightKg: weightKg,
        recordedAt: DateTime.now(),
      ),
    ];
  }

  Future<void> _openLogWeightPage() async {
    final initialWeightKg = _weightEntries.isNotEmpty
        ? _weightEntries.last.weightKg
        : null;
    final result = await Navigator.push<LogWeightResult>(
      context,
      MaterialPageRoute<LogWeightResult>(
        builder: (_) => LogWeightPage(initialWeightKg: initialWeightKg),
      ),
    );

    if (!mounted || result == null) return;
    await _loadDashboard();
    if (!mounted) return;
    AppSnack.success(context, _weightResultMessage(result));
  }

  Future<void> _openWeightEntryEditor(WeightEntryData entry) async {
    if (entry.isPending) {
      AppSnack.show(
        context,
        'This weight is waiting to sync. You can edit it once it has synced.',
      );
      return;
    }
    final result = await Navigator.push<LogWeightResult>(
      context,
      MaterialPageRoute<LogWeightResult>(
        builder: (_) => LogWeightPage(entry: entry),
      ),
    );

    if (!mounted || result == null) return;
    await _loadDashboard();
    if (!mounted) return;
    AppSnack.success(context, _weightResultMessage(result));
  }

  void _showInitialSuccessMessage() {
    final message = widget.successMessage?.trim();
    if (message == null || message.isEmpty) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppSnack.success(context, message);
    });
  }

  String _weightResultMessage(LogWeightResult result) {
    return switch (result) {
      LogWeightResult.created => 'Weight entry logged.',
      LogWeightResult.updated => 'Weight entry updated.',
      LogWeightResult.deleted => 'Weight entry deleted.',
      LogWeightResult.queued => offlineSavedMessage('your weight'),
    };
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

  String _formattedToday() {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    final now = DateTime.now();
    final weekday = weekdays[now.weekday - 1];
    final month = months[now.month - 1];

    return '$weekday ${now.day} $month';
  }

  static String _formatMetric(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }

    return value.toStringAsFixed(1);
  }
}

class _ProgressStat {
  const _ProgressStat({
    required this.label,
    required this.icon,
    required this.value,
    required this.goal,
    required this.unit,
    required this.accent,
  });

  final String label;
  final IconData icon;
  final double value;
  final double? goal;
  final String unit;
  final Color accent;
}

class _DashboardSnapshot {
  const _DashboardSnapshot({
    required this.diary,
    required this.water,
    required this.nutritionTargets,
    required this.weightEntries,
    required this.initials,
  });

  final DiaryDayData diary;
  final WaterDayData water;
  final NutritionTargets? nutritionTargets;
  final List<WeightEntryData> weightEntries;
  final String initials;
}
