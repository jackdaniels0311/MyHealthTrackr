import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/pages/reminders_page.dart';
import 'package:myhealthtrackr/pages/goal_details_page.dart';
import 'package:myhealthtrackr/pages/health_sync_page.dart';
import 'package:myhealthtrackr/pages/log_weight_page.dart';
import 'package:myhealthtrackr/pages/nutrition_goals_page.dart';
import 'package:myhealthtrackr/pages/profile_details_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/pages/trends_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/avatar_service.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/nutrition_targets_service.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/app_bottom_nav.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/avatar_picker_sheet.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';
import 'package:myhealthtrackr/widgets/profile_avatar.dart';
import 'package:myhealthtrackr/widgets/confirmation_dialog.dart';
import 'package:myhealthtrackr/widgets/weight_progress_card.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  static const routeName = '/profile';

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with ReloadAfterOfflineSync<ProfilePage> {
  static const Color _panelBorder = AppColours.panelBorder;
  static const Color _mutedText = AppColours.textSubtle;

  final ProfileService _profileService = const ProfileService();
  final GoalService _goalService = const GoalService();
  final NutritionTargetsService _nutritionTargetsService =
      const NutritionTargetsService();
  final WeightHistoryService _weightHistoryService =
      const WeightHistoryService();
  final AvatarService _avatarService = const AvatarService();

  UserProfile? _profile;
  UserGoal? _goal;
  NutritionTargets? _nutritionTargets;
  List<WeightEntryData> _weightEntries = const [];
  bool _isLoading = true;
  bool _isSavingAvatar = false;
  bool _hasLoadedProfile = false;
  String? _errorMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_hasLoadedProfile) return;
    _hasLoadedProfile = true;
    _loadProfile();
  }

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
        final avatarFuture = _avatarService
            .fetchAvatar(session: session)
            .then<void>((_) {}, onError: (_) {});

        final profile = await profileFuture;
        final goal = await goalFuture;
        final nutritionTargets = await nutritionTargetsFuture;
        final weightEntries = await weightEntriesFuture;
        await avatarFuture;

        return _ProfileSnapshot(
          profile: profile,
          goal: goal,
          nutritionTargets: nutritionTargets,
          weightEntries: weightEntries,
        );
      });

      if (!mounted) return;

      setState(() {
        _profile = snapshot.profile;
        _goal = snapshot.goal;
        _nutritionTargets = snapshot.nutritionTargets;
        _weightEntries = snapshot.weightEntries;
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
    await _loadProfile(showLoader: false);
    if (!mounted) return;
    AppSnack.success(context, _weightResultMessage(result));
  }

  String _weightResultMessage(LogWeightResult result) {
    return switch (result) {
      LogWeightResult.created => 'Weight entry logged.',
      LogWeightResult.updated => 'Weight entry updated.',
      LogWeightResult.deleted => 'Weight entry deleted.',
      LogWeightResult.queued => offlineSavedMessage('your weight'),
    };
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
        const SizedBox(height: 22),
        _buildSectionTitle(
          title: 'Overview',
          subtitle:
              'Your current weight, target, and daily calorie goal in one place.',
        ),
        const SizedBox(height: 16),
        _buildPlanOverviewCard(
          profile,
          goal: _goal,
          nutritionTargets: _nutritionTargets,
        ),
        const SizedBox(height: 16),
        _buildTrendsAction(),
        const SizedBox(height: 12),
        _buildRemindersAction(),
        const SizedBox(height: 12),
        _buildHealthSyncAction(),
        const SizedBox(height: 12),
        WeightProgressCard(
          entries: _weightEntries,
          onLogCurrentWeight: _openLogWeightPage,
          onSelectEntry: _openWeightEntryEditor,
        ),
        const SizedBox(height: 24),
        _buildSignOutAction(),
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
            onRefresh: () => _loadProfile(showLoader: false),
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
      child: const CircularProgressIndicator(color: AppColours.primary),
    );
  }

  Widget _buildTrendsAction() => _buildLinkAction(
    key: const ValueKey('open-trends'),
    icon: AppIcons.queryStatsRounded,
    title: 'Trends',
    subtitle: 'Calories, macros and water over time',
    onTap: () => Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const TrendsPage()),
    ),
  );

  Widget _buildRemindersAction() => _buildLinkAction(
    key: const ValueKey('open-reminders'),
    icon: AppIcons.notificationsNoneRounded,
    title: 'Reminders',
    subtitle: 'Nudges to log meals, water and weight',
    onTap: () => Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const RemindersPage()),
    ),
  );

  Widget _buildHealthSyncAction() {
    final service = HealthSyncService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => _buildLinkAction(
        key: const ValueKey('open-health-sync'),
        icon: AppIcons.favoriteRounded,
        title: service.platform.label,
        subtitle: service.enabled
            ? 'Syncing weight, activity and workouts'
            : 'Sync weight, activity and workouts',
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const HealthSyncPage()),
        ),
      ),
    );
  }

  Widget _buildLinkAction({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    const borderRadius = BorderRadius.all(Radius.circular(18));

    return Material(
      color: AppColours.secondary,
      borderRadius: borderRadius,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: borderRadius,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: Border.all(color: _panelBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColours.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 21, color: AppColours.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: AppTextStyles.label.copyWith(
                        color: _mutedText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(AppIcons.chevronRightRounded, color: _mutedText),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSignOutAction() {
    const borderRadius = BorderRadius.all(Radius.circular(18));

    return Material(
      color: AppColours.secondary,
      borderRadius: borderRadius,
      child: InkWell(
        onTap: _logout,
        borderRadius: borderRadius,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: Border.all(
              color: AppColours.danger.withValues(alpha: 0.46),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColours.danger.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  AppIcons.logoutRounded,
                  size: 21,
                  color: AppColours.danger,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Sign out',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
            const Icon(
              AppIcons.cloudOffRounded,
              size: 42,
              color: AppColours.primary,
            ),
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
                  foregroundColor: AppColours.onDark,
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
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColours.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              onPressed: () => _openFullProfile(profile),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColours.surfaceRaised,
                foregroundColor: AppColours.onDark,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.inner),
                ),
              ),
              child: Text(
                'View full profile',
                style: AppTextStyles.button.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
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
                      child: const Center(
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
                  child: const Icon(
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

  Widget _buildSectionTitle({required String title, required String subtitle}) {
    return AppSectionHeader(
      title: title,
      padding: const EdgeInsets.only(left: 4),
    );
  }

  Widget _buildPlanOverviewCard(
    UserProfile profile, {
    required UserGoal? goal,
    required NutritionTargets? nutritionTargets,
  }) {
    final currentWeight = profile.weightKg ?? goal?.goalStartWeightKg;
    final targetWeight = goal?.goalWeightKg;
    final calorieTarget = nutritionTargets?.recommendedCaloriesKcal;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: AppCard.decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final availableWidth = constraints.maxWidth;
              final spacing = availableWidth >= 420 ? 16.0 : 10.0;

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _OverviewCard(
                      label: 'Weight',
                      value: currentWeight == null
                          ? 'Not set'
                          : '${_formatNumber(currentWeight)} kg',
                    ),
                  ),
                  SizedBox(width: spacing),
                  Expanded(
                    child: _OverviewCard(
                      label: 'Target',
                      value: targetWeight == null
                          ? 'Not set'
                          : '${_formatNumber(targetWeight)} kg',
                    ),
                  ),
                  SizedBox(width: spacing),
                  Expanded(
                    child: _OverviewCard(
                      label: 'Daily target',
                      value: calorieTarget == null
                          ? 'Not set'
                          : '${CalorieBreakdownCard.formatCalories(calorieTarget)} kcal',
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _openGoalOverview,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColours.primary,
                      foregroundColor: AppColours.onDark,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.inner),
                      ),
                    ),
                    child: Text(
                      goal == null ? 'Set goal' : 'Goal',
                      style: AppTextStyles.button.copyWith(fontSize: 15),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _openNutritionGoalsOverview,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColours.surfaceRaised,
                      foregroundColor: AppColours.onDark,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.inner),
                      ),
                    ),
                    child: Text(
                      'Nutrition',
                      style: AppTextStyles.button.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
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

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyles.label.copyWith(
            color: AppColours.textSubtle,
            fontSize: 13,
            letterSpacing: 0,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: AppTextStyles.title.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _ProfileSnapshot {
  const _ProfileSnapshot({
    required this.profile,
    required this.goal,
    required this.nutritionTargets,
    required this.weightEntries,
  });

  final UserProfile profile;
  final UserGoal? goal;
  final NutritionTargets? nutritionTargets;
  final List<WeightEntryData> weightEntries;
}
