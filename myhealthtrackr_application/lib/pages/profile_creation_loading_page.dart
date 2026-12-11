import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/goals_setup_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/onboarding_progress.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

class ProfileCreationLoadingPage extends StatefulWidget {
  const ProfileCreationLoadingPage({
    super.key,
    required this.profile,
    this.isEditingProfile = false,
    this.profileService,
  });

  final UserProfile profile;
  final bool isEditingProfile;

  /// Defaults to the real API.
  final ProfileService? profileService;

  @override
  State<ProfileCreationLoadingPage> createState() =>
      _ProfileCreationLoadingPageState();
}

class _ProfileCreationLoadingPageState
    extends State<ProfileCreationLoadingPage> {
  ProfileService get _profileService =>
      widget.profileService ?? const ProfileService();

  bool _hasStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasStarted) return;
    _hasStarted = true;
    _saveProfile();
  }

  Future<void> _saveProfile() async {
    final authController = AuthScope.of(context);

    try {
      final savedProfile = await authController.withAuthenticatedSession(
        (session) => _profileService.updateProfile(
          session: session,
          profile: widget.profile,
        ),
      );

      if (!mounted) return;

      if (widget.isEditingProfile) {
        Navigator.of(context).pop<UserProfile>(savedProfile);
        return;
      }

      await OnboardingProgressStore.instance.save(
        authController.session?.userId,
        OnboardingProgress(
          stage: OnboardingStage.goal,
          answers: {'profileWeightKg': savedProfile.weightKg},
        ),
      );
      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => GoalsSetupPage(
            isOnboarding: true,
            initialStartingWeightKg: savedProfile.weightKg,
          ),
        ),
        (_) => false,
      );
    } on AuthFailure catch (error) {
      await _handleUnauthorizedSession(message: error.message);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop<String>(error.message);
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop<String>(
        widget.isEditingProfile
            ? 'Unable to update profile: $error'
            : 'Unable to create profile: $error',
      );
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
    return OnboardingLoadingView(
      title: widget.isEditingProfile
          ? 'Updating your profile'
          : 'Saving your profile',
      body: widget.isEditingProfile
          ? 'This only takes a moment.'
          : 'Working out your daily targets.',
    );
  }
}
