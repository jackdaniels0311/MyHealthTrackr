import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/pages/account_data_page.dart';
import 'package:myhealthtrackr/pages/activity_page.dart';
import 'package:myhealthtrackr/pages/appearance_page.dart';
import 'package:myhealthtrackr/pages/notifications_page.dart';
import 'package:myhealthtrackr/pages/reminders_page.dart';
import 'package:myhealthtrackr/pages/goal_details_page.dart';
import 'package:myhealthtrackr/pages/health_sync_page.dart';
import 'package:myhealthtrackr/pages/log_weight_page.dart';
import 'package:myhealthtrackr/pages/nutrition_goals_page.dart';
import 'package:myhealthtrackr/pages/profile_details_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/pages/trends_page.dart';
import 'package:myhealthtrackr/pages/achievements_page.dart';
import 'package:myhealthtrackr/pages/weight_history_page.dart';
import 'package:myhealthtrackr/pages/weekly_summary_page.dart';
import 'package:myhealthtrackr/services/achievement_celebration.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/avatar_service.dart';
import 'package:myhealthtrackr/services/external_links.dart';
import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/health/activity_goals.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/nutrition_targets_service.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/activity_goals_sheet.dart';
import 'package:myhealthtrackr/widgets/app_bottom_nav.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/avatar_picker_sheet.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';
import 'package:myhealthtrackr/widgets/profile_avatar.dart';
import 'package:myhealthtrackr/widgets/confirmation_dialog.dart';
import 'package:myhealthtrackr/widgets/profile_progress_card.dart';
import 'package:myhealthtrackr/widgets/streak_badge.dart';
import 'package:myhealthtrackr/widgets/achievement_badge.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  static const routeName = '/profile';

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with ReloadAfterOfflineSync<ProfilePage> {
  static Color get _panelBorder => AppColours.panelBorder;
  static Color get _mutedText => AppColours.textSubtle;

  final ProfileService _profileService = const ProfileService();
  final GoalService _goalService = const GoalService();
  final NutritionTargetsService _nutritionTargetsService =
      const NutritionTargetsService();
  final WeightHistoryService _weightHistoryService =
      const WeightHistoryService();
  final AvatarService _avatarService = const AvatarService();
  final StreakService _streakService = const StreakService();
  final TrendsService _trendsService = const TrendsService();

  UserProfile? _profile;
  UserGoal? _goal;
  NutritionTargets? _nutritionTargets;
  List<WeightEntryData> _weightEntries = const [];
  TrendsData? _weekTrends;
  List<ActivityDay>? _weekActivity;
  bool _isLoading = true;
  bool _isSavingAvatar = false;
  bool _hasLoadedProfile = false;
  String? _errorMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_hasLoadedProfile) return;
    _hasLoadedProfile = true;
    ActivityGoalsService.instance.initialize();
    _loadProfile();
    _loadWeekActivity();
    _loadAchievements();
  }

  /// Badges load on their own so they never hold up the profile.
  Future<void> _loadAchievements() =>
      AchievementCelebration.refresh(context, AuthScope.of(context));

  @override
  void onOfflineLogsSynced() => _loadProfile(showLoader: false);

  Future<void> _loadProfile({bool showLoader = true}) async {
    if (showLoader) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    final authController = AuthScope.of(context);

    try {
      final snapshot = await authController.withAuthenticatedSession((
        session,
      ) async {
        final profileFuture = _profileService.fetchProfile(session: session);
        final goalFuture = _goalService.fetchCurrentGoal(session: session);
        final nutritionTargetsFuture = _fetchNutritionTargetsOrNull(
          session: session,
        );
        final weightEntriesFuture = _weightHistoryService.fetchWeightEntries(
          session: session,
        );
        // The picture is a nice-to-have: if it fails, keep the last one.
        // The weekly summary is extra too: without it the card just shows
        // weight.
        final trendsFuture = _trendsService
            .fetchTrends(session: session, range: TrendRange.week)
            .then<TrendsData?>((data) => data, onError: (_) => null);
        final avatarFuture = _avatarService
            .fetchAvatar(session: session)
            .then<void>((_) {}, onError: (_) {});
        // The streak lives in StreakStore; on failure the last one stays.
        final streakFuture = _streakService
            .fetchStreak(session: session)
            .then<void>((_) {}, onError: (_) {});

        final profile = await profileFuture;
        final goal = await goalFuture;
        final nutritionTargets = await nutritionTargetsFuture;
        final weightEntries = await weightEntriesFuture;
        final weekTrends = await trendsFuture;
        await avatarFuture;
        await streakFuture;

        return _ProfileSnapshot(
          profile: profile,
          goal: goal,
          nutritionTargets: nutritionTargets,
          weightEntries: weightEntries,
          weekTrends: weekTrends,
        );
      });

      if (!mounted) return;

      setState(() {
        _profile = snapshot.profile;
        _goal = snapshot.goal;
        _nutritionTargets = snapshot.nutritionTargets;
        _weightEntries = snapshot.weightEntries;
        _weekTrends = snapshot.weekTrends ?? _weekTrends;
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
        _errorMessage = 'Unable to load profile: $error';
      });
    }
  }

  Future<void> _loadWeekActivity() async {
    try {
      final days = await HealthSyncService.instance.fetchRecentActivity(
        days: 7,
      );
      if (!mounted) return;
      setState(() => _weekActivity = days);
    } catch (_) {
      // Steps are optional on this card.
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

  Future<void> _openFullProfile(UserProfile profile) async {
    final updatedProfile = await Navigator.push<UserProfile>(
      context,
      MaterialPageRoute(builder: (_) => ProfileDetailsPage(profile: profile)),
    );

    if (!mounted) return;

    if (updatedProfile != null) {
      setState(() => _profile = updatedProfile);
      return;
    }

    await _loadProfile(showLoader: false);
  }

  Future<void> _openGoalOverview() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const GoalDetailsPage()),
    );

    if (!mounted) return;
    await _loadProfile(showLoader: false);
  }

  Future<void> _openNutritionGoalsOverview() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const NutritionGoalsPage()),
    );

    if (!mounted) return;
    await _loadProfile(showLoader: false);
  }

  Future<void> _openLogWeightPage() async {
    final initialWeightKg = _weightEntries.isNotEmpty
        ? _weightEntries.last.weightKg
        : _profile?.weightKg;
    final result = await Navigator.push<LogWeightResult>(
      context,
      MaterialPageRoute<LogWeightResult>(
        builder: (_) => LogWeightPage(initialWeightKg: initialWeightKg),
      ),
    );

    if (!mounted || result == null) return;
    await _loadProfile(showLoader: false);
    if (!mounted) return;
    AppSnack.success(context, weightResultMessage(result));
  }

  Future<void> _openWeightHistory() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => WeightHistoryPage(initialEntries: _weightEntries),
      ),
    );
    if (!mounted) return;
    await _loadProfile(showLoader: false);
  }

  Future<void> _changeAvatar() async {
    if (_isSavingAvatar) return;
    final authController = AuthScope.of(context);
    final current = AvatarStore.instance.valueFor(
      authController.session?.userId,
    );
    final pick = await showAvatarPickerSheet(
      context,
      currentPresetId: current.hasImage ? null : current.presetId,
      hasPicture: current.isSet,
    );
    if (!mounted || pick == null) return;

    Future<void> Function(AuthSession session) save;
    String successMessage;
    switch (pick) {
      case AvatarPickPhoto(:final fromCamera):
        final bytes = await _pickPhoto(fromCamera: fromCamera);
        if (!mounted || bytes == null) return;
        save = (session) =>
            _avatarService.setImage(session: session, imageBytes: bytes);
        successMessage = 'Profile picture updated.';
      case AvatarPickPreset(:final preset):
        save = (session) =>
            _avatarService.setPreset(session: session, presetId: preset.id);
        successMessage = 'Profile picture updated.';
      case AvatarPickRemove():
        save = (session) => _avatarService.clear(session: session);
        successMessage = 'Profile picture removed.';
    }

    setState(() => _isSavingAvatar = true);
    try {
      await authController.withAuthenticatedSession(save);
      if (!mounted) return;
      AppSnack.success(context, successMessage);
    } on AuthFailure catch (error) {
      await _handleUnauthorizedSession(message: error.message);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      AppSnack.error(
        context,
        error.isNetworkError
            ? "You're offline. Connect to change your profile picture."
            : error.message,
      );
    } finally {
      if (mounted) setState(() => _isSavingAvatar = false);
    }
  }

  Future<Uint8List?> _pickPhoto({required bool fromCamera}) async {
    try {
      final file = await ImagePicker().pickImage(
        source: fromCamera ? ImageSource.camera : ImageSource.gallery,
        preferredCameraDevice: CameraDevice.front,
        // Small and square-ish is plenty for a profile picture, and keeps
        // the upload well under the API's limit.
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 82,
        requestFullMetadata: false,
      );
      return await file?.readAsBytes();
    } on PlatformException catch (error) {
      if (!mounted) return null;
      AppSnack.error(
        context,
        error.code.contains('access_denied')
            ? 'Allow access in Settings to use a photo.'
            : fromCamera
            ? "Couldn't open the camera."
            : "Couldn't open your photos.",
      );
      return null;
    }
  }

  Future<void> _logout() async {
    final shouldSignOut = await showConfirmationDialog(
      context: context,
      title: 'Sign out?',
      message:
          "You'll be returned to the start screen, and you can sign back in any time.",
      confirmLabel: 'Sign out',
      cancelLabel: 'Stay signed in',
      isDestructive: true,
      emphasizeCancelAction: true,
    );

    if (!mounted || !shouldSignOut) return;

    await AuthScope.of(context).logout();

    if (!mounted) return;

    Navigator.pushNamedAndRemoveUntil(
      context,
      StartPage.routeName,
      (_) => false,
      arguments: const StartPageMessage('Successfully signed out'),
    );
  }

  Future<void> _handleUnauthorizedSession({
    String message = 'Your session is no longer valid. Please sign in again.',
  }) async {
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
    final profile = _profile;
    final bottomPadding = 140.0 + MediaQuery.paddingOf(context).bottom;

    final List<Widget> content;
    if (_isLoading && profile == null) {
      content = [_buildLoadingState()];
    } else if (_errorMessage != null || profile == null) {
      content = [_buildErrorState()];
    } else {
      content = [
        _buildProfileHero(profile),
        const SizedBox(height: 24),
        AppSectionHeader(
          title: 'Achievements',
          action: TextButton(
            key: const ValueKey('open-achievements'),
            onPressed: () => _push(const AchievementsPage()),
            style: TextButton.styleFrom(foregroundColor: AppColours.primary),
            child: const Text('See all'),
          ),
        ),
        ProfileAchievementsCard(
          userId: AuthScope.of(context).session?.userId,
          onOpen: () => _push(const AchievementsPage()),
          onChoose: () => _push(const AchievementsPage(startChoosing: true)),
        ),
        // What you've done first, then the settings, most used first, with
        // account and sign out at the bottom.
        const SizedBox(height: 24),
        const AppSectionHeader(title: 'Progress'),
        ListenableBuilder(
          listenable: Listenable.merge([
            ActivityGoalsService.instance,
            HealthSyncService.instance,
          ]),
          builder: (context, _) => ProfileProgressCard(
            entries: _weightEntries,
            goal: _goal,
            fallbackWeightKg: profile.weightKg,
            trends: _weekTrends,
            activity: HealthSyncService.instance.enabled ? _weekActivity : null,
            stepsGoal: ActivityGoalsService.instance.goals.steps,
            onOpenWeight: _openWeightHistory,
            onLogWeight: _openLogWeightPage,
            onOpenWeek: () => _push(const TrendsPage()),
          ),
        ),
        const SizedBox(height: 12),
        _buildInsightsGroup(),
        const SizedBox(height: 32),
        const AppSectionHeader(title: 'Settings'),
        const _SettingsHeader('Goals and targets'),
        _buildGoalsGroup(),
        const _SettingsFooter(
          'Your targets set the calories, macros and steps on Home.',
        ),
        const SizedBox(height: 22),
        const _SettingsHeader('Preferences'),
        _buildPreferencesGroup(),
        const SizedBox(height: 28),
        const _SettingsHeader('Connected apps'),
        _buildConnectedAppsGroup(),
        const SizedBox(height: 28),
        const _SettingsHeader('Account'),
        _buildAccountGroup(profile),
        const SizedBox(height: 28),
        _buildSignOutAction(),
        const SizedBox(height: 18),
        Center(
          child: Text(
            'MyHealthTrackr',
            style: AppTextStyles.label.copyWith(
              color: AppColours.textSubtle,
              fontWeight: FontWeight.w500,
              letterSpacing: 0,
            ),
          ),
        ),
      ];
    }

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColours.background,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: AppColours.primary,
            onRefresh: () => Future.wait([
              _loadProfile(showLoader: false),
              _loadWeekActivity(),
              _loadAchievements(),
            ]),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.fromLTRB(22, 18, 22, bottomPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(),
                  const SizedBox(height: 26),
                  ...content,
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: const AppBottomNav(current: AppTab.profile),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: CircularProgressIndicator(color: AppColours.primary),
    );
  }

  Future<void> _push(Widget page) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
  }

  Future<void> _editActivityGoals() async {
    final service = ActivityGoalsService.instance;
    await service.initialize();
    if (!mounted) return;
    final goals = await showActivityGoalsSheet(context, service.goals);
    if (goals != null) await service.update(goals);
  }

  Widget _buildGoalsGroup() {
    final goal = _goal;
    final targets = _nutritionTargets;
    final activity = ActivityGoalsService.instance;

    return _SettingsGroup(
      children: [
        _SettingsRow(
          key: const ValueKey('open-goal'),
          icon: AppIcons.flagRounded,
          colour: AppColours.accentProtein,
          title: 'Weight goal',
          subtitle: goal == null
              ? 'Set a target weight and date'
              : '${_weeklyPace(goal.weeklyGoal)} · '
                    '${UserGoal.formatWeight(goal.goalWeightKg)} kg by '
                    '${_shortDate(goal.goalDate)}',
          onTap: _openGoalOverview,
        ),
        _SettingsRow(
          key: const ValueKey('open-nutrition-goals'),
          icon: AppIcons.restaurantMenuRounded,
          colour: AppColours.accentMeal,
          title: 'Nutrition targets',
          subtitle: targets == null
              ? 'Daily calories, macros and smart goals'
              : '${CalorieBreakdownCard.formatCalories(targets.recommendedCaloriesKcal)} kcal · '
                    '${targets.recommendedProteinG.round()}P / '
                    '${targets.recommendedCarbsG.round()}C / '
                    '${targets.recommendedFatG.round()}F',
          onTap: _openNutritionGoalsOverview,
        ),
        ListenableBuilder(
          listenable: activity,
          builder: (context, _) {
            final goals = activity.goals;
            return _SettingsRow(
              key: const ValueKey('edit-activity-goals'),
              icon: AppIcons.directionsWalkRounded,
              colour: AppColours.accentHydration,
              title: 'Activity goals',
              subtitle:
                  '${_thousands(goals.steps)} steps · '
                  '${goals.workoutMinutes} min · '
                  '${_thousands(goals.burnedKcal)} kcal',
              onTap: _editActivityGoals,
            );
          },
        ),
      ],
    );
  }

  Widget _buildInsightsGroup() {
    final health = HealthSyncService.instance;
    return ListenableBuilder(
      listenable: health,
      builder: (context, _) => _SettingsGroup(
        children: [
          _SettingsRow(
            key: const ValueKey('open-trends'),
            icon: AppIcons.queryStatsRounded,
            colour: AppColours.accentSleep,
            title: 'Trends',
            subtitle: 'Calories, macros and water over time',
            onTap: () => _push(const TrendsPage()),
          ),
          _SettingsRow(
            key: const ValueKey('open-weekly-summary'),
            icon: AppIcons.insightsRounded,
            colour: AppColours.accentFat,
            title: 'Weekly summary',
            subtitle: 'Days logged, averages and weight',
            onTap: () => _push(const WeeklySummaryPage()),
          ),
          _SettingsRow(
            key: const ValueKey('open-activity'),
            icon: AppIcons.localFireDepartmentRounded,
            colour: AppColours.activityBurned,
            title: 'Activity',
            subtitle: health.enabled
                ? 'Steps, workouts and calories burned'
                : health.platform == HealthPlatform.none
                ? 'Log workouts and calories burned'
                : 'Log workouts, or connect ${health.platform.label}',
            onTap: () => _push(const ActivityPage()),
          ),
        ],
      ),
    );
  }

  /// Look, reminders and the inbox: how the app behaves on this phone.
  Widget _buildPreferencesGroup() {
    final theme = ThemeController.instance;
    final reminders = ReminderService.instance;
    return ListenableBuilder(
      listenable: reminders,
      builder: (context, _) {
        final unread = reminders.unreadCount;
        return _SettingsGroup(
          children: [
            _SettingsRow(
              key: const ValueKey('open-appearance'),
              icon: AppIcons.paletteOutlined,
              colour: AppColours.primary,
              title: 'Appearance',
              subtitle:
                  '${theme.mode.label} mode · '
                  '${theme.accent.label} accent',
              onTap: () => _push(const AppearancePage()),
            ),
            _SettingsRow(
              key: const ValueKey('open-reminders'),
              icon: AppIcons.notificationsActiveRounded,
              colour: AppColours.activityBurned,
              title: 'Notification reminders',
              subtitle: 'Meals, water, weigh-in and weekly summary',
              onTap: () => _push(const RemindersPage()),
            ),
            _SettingsRow(
              key: const ValueKey('open-notifications'),
              icon: unread > 0
                  ? AppIcons.notificationsRounded
                  : AppIcons.notificationsNoneRounded,
              colour: AppColours.accentSleep,
              title: 'Notification inbox',
              subtitle: 'Recent and upcoming reminders',
              trailing: unread == 0 ? null : _CountBadge(count: unread),
              onTap: () => _push(const NotificationsPage()),
            ),
          ],
        );
      },
    );
  }

  Widget _buildConnectedAppsGroup() {
    final health = HealthSyncService.instance;
    return ListenableBuilder(
      listenable: health,
      builder: (context, _) {
        final last = health.lastSyncedAt;
        final String subtitle;
        if (!health.enabled) {
          subtitle = 'Sync weight, steps and workouts';
        } else if (health.syncing) {
          subtitle = 'Syncing…';
        } else if (last != null) {
          subtitle = 'Synced ${_describeAgo(last)}';
        } else {
          subtitle = 'Syncing weight, steps and workouts';
        }
        return _SettingsGroup(
          children: [
            _SettingsRow(
              key: const ValueKey('open-health-sync'),
              icon: AppIcons.favoriteRounded,
              colour: AppColours.accentPink,
              title: health.platform.label,
              subtitle: subtitle,
              trailing: _StatusPill(
                label: health.enabled ? 'On' : 'Off',
                on: health.enabled,
              ),
              onTap: () => _push(const HealthSyncPage()),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAccountGroup(UserProfile profile) {
    return _SettingsGroup(
      children: [
        _SettingsRow(
          key: const ValueKey('open-personal-details'),
          icon: AppIcons.personRounded,
          colour: AppColours.textSubtle,
          title: 'Personal details',
          subtitle: 'Name, age, height and activity level',
          onTap: () => _openFullProfile(profile),
        ),
        _SettingsRow(
          key: const ValueKey('open-account-data'),
          icon: AppIcons.downloadRounded,
          colour: AppColours.textSubtle,
          title: 'Your data',
          subtitle: 'Export a copy, or delete your account',
          onTap: () => _push(const AccountDataPage()),
        ),
        _SettingsRow(
          key: const ValueKey('open-privacy-policy'),
          icon: AppIcons.privacyTipRounded,
          colour: AppColours.textSubtle,
          title: 'Privacy policy',
          subtitle: 'What we collect and how it's used',
          onTap: () => _openWebPage(AppConfig.privacyPolicyUri),
        ),
        _SettingsRow(
          key: const ValueKey('open-support'),
          icon: AppIcons.helpRounded,
          colour: AppColours.textSubtle,
          title: 'Support',
          subtitle: 'Help, FAQs and how to contact us',
          onTap: () => _openWebPage(AppConfig.supportUri),
        ),
      ],
    );
  }

  Future<void> _openWebPage(Uri uri) async {
    final opened = await ExternalLinks.open(uri);
    if (opened || !mounted) return;
    AppSnack.error(context, "That page couldn't be opened. Please try again.");
  }

  static String _describeAgo(DateTime time) {
    final gap = DateTime.now().difference(time);
    if (gap.inMinutes < 1) return 'just now';
    if (gap.inMinutes < 60) return '${gap.inMinutes} min ago';
    if (gap.inHours < 24) {
      return gap.inHours == 1 ? '1 hour ago' : '${gap.inHours} hours ago';
    }
    return gap.inDays == 1 ? 'yesterday' : '${gap.inDays} days ago';
  }

  /// "Lose 0.5 kg a week", kept short so the row's date still fits.
  static String _weeklyPace(double weeklyGoal) {
    if (weeklyGoal == 0) return 'Maintain weight';
    final direction = weeklyGoal < 0 ? 'Lose' : 'Gain';
    final amount = UserGoal.formatWeight(
      double.parse(weeklyGoal.abs().toStringAsFixed(2)),
    );
    return '$direction $amount kg a week';
  }

  static String _thousands(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  static String _shortDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final month = months[date.month - 1];
    return date.year == DateTime.now().year
        ? '${date.day} $month'
        : '${date.day} $month ${date.year}';
  }

  Widget _buildSignOutAction() {
    return _SettingsGroup(
      children: [
        InkWell(
          key: const ValueKey('sign-out'),
          onTap: _logout,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Center(
              child: Text(
                'Sign out',
                style: AppTextStyles.body.copyWith(
                  color: AppColours.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Container(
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
              'Unable to load profile',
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
                onPressed: () => _loadProfile(),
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
      ),
    );
  }

  Widget _buildHeader() {
    return const AppPageHeader(title: 'Profile');
  }

  Widget _buildProfileHero(UserProfile profile) {
    final completion = (profile.completionRatio * 100).round();
    final showCompletionWidget = !profile.isProfileComplete;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: AppCard.decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildEditableAvatar(profile),
              const SizedBox(width: 14),
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('open-full-profile'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openFullProfile(profile),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        profile.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.title.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        profile.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMuted.copyWith(
                          color: _mutedText,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ProfileStreakBadge(userId: AuthScope.of(context).session?.userId),
            ],
          ),
          if (showCompletionWidget) ...[
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColours.background.withValues(alpha: 0.48),
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Profile completion',
                        style: AppTextStyles.label.copyWith(
                          color: _mutedText,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '$completion%',
                        style: AppTextStyles.label.copyWith(
                          color: AppColours.onDark,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: profile.completionRatio.clamp(0.0, 1.0),
                      minHeight: 6,
                      backgroundColor: AppColours.surfaceTrack,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColours.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          _buildStatsStrip(profile),
        ],
      ),
    );
  }

  Widget _buildEditableAvatar(UserProfile profile) {
    final userId = AuthScope.of(context).session?.userId;

    return Semantics(
      button: true,
      label: 'Change profile picture',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('change-avatar'),
        onTap: _changeAvatar,
        child: SizedBox(
          width: 64,
          height: 64,
          child: Stack(
            children: [
              ValueListenableBuilder<ProfileAvatar>(
                valueListenable: AvatarStore.instance,
                builder: (context, _, _) => ProfileAvatarView(
                  avatar: AvatarStore.instance.valueFor(userId),
                  initials: profile.initials,
                  size: 64,
                ),
              ),
              if (_isSavingAvatar)
                Positioned.fill(
                  child: ClipOval(
                    child: ColoredBox(
                      color: AppColours.overlayDark,
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: AppColours.onDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: AppColours.surfaceRaised,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColours.secondary, width: 2),
                  ),
                  child: Icon(
                    Icons.photo_camera_rounded,
                    size: 13,
                    color: AppColours.onDark,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatsStrip(UserProfile profile) {
    final currentWeight = _weightEntries.isNotEmpty
        ? _weightEntries.last.weightKg
        : profile.weightKg ?? _goal?.goalStartWeightKg;
    final targetWeight = _goal?.goalWeightKg;
    final height = profile.heightCm;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: AppColours.background.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(AppRadii.inner),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _HeroStat(
                label: 'Weight',
                value: currentWeight == null
                    ? '–'
                    : '${_formatNumber(currentWeight)} kg',
              ),
            ),
            VerticalDivider(width: 1, color: AppColours.dividerLight),
            Expanded(
              child: _HeroStat(
                label: 'Target',
                value: targetWeight == null
                    ? '–'
                    : '${_formatNumber(targetWeight)} kg',
              ),
            ),
            VerticalDivider(width: 1, color: AppColours.dividerLight),
            Expanded(
              child: _HeroStat(
                label: 'Height',
                value: height == null ? '–' : '${height.round()} cm',
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }

    return value.toStringAsFixed(1);
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: AppTextStyles.label.copyWith(
            color: AppColours.textSubtle,
            fontSize: 12,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.title.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

/// A small caption above a settings group, as in iOS Settings.
class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
      child: Text(
        text.toUpperCase(),
        style: AppTextStyles.label.copyWith(
          color: AppColours.textSubtle,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// A short explanation under a settings group.
class _SettingsFooter extends StatelessWidget {
  const _SettingsFooter(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
      child: Text(
        text,
        style: AppTextStyles.label.copyWith(
          color: AppColours.textSubtle,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// A card holding a list of rows separated by hairlines that start after
/// the icon, as in iOS Settings.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(AppRadii.inner + 2),
        border: Border.all(color: AppColours.panelBorder),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 58,
                  color: AppColours.dividerLightSubtle,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One tappable line in a [_SettingsGroup]: a solid icon tile, title, a
/// short summary, an optional status and a chevron.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.icon,
    required this.colour,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color colour;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 19, color: AppColours.onPrimary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            const SizedBox(width: 2),
            Icon(
              AppIcons.chevronRightRounded,
              size: 22,
              color: AppColours.textSubtle,
            ),
          ],
        ),
      ),
    );
  }
}

/// "On" / "Off" / "4 on": green when something is switched on.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.on});

  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: AppColours.surfaceRaised,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: AppTextStyles.label.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          color: on ? AppColours.success : AppColours.textSubtle,
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColours.primary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: AppTextStyles.label.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          color: AppColours.onPrimary,
        ),
      ),
    );
  }
}

class _ProfileSnapshot {
  const _ProfileSnapshot({
    required this.profile,
    required this.goal,
    required this.nutritionTargets,
    required this.weightEntries,
    required this.weekTrends,
  });

  final UserProfile profile;
  final UserGoal? goal;
  final NutritionTargets? nutritionTargets;
  final List<WeightEntryData> weightEntries;
  final TrendsData? weekTrends;
}
