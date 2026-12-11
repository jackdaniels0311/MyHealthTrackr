import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/account_created_page.dart';
import 'package:myhealthtrackr/pages/goals_setup_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/onboarding_finish_page.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/onboarding_progress.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';

/// After signing in: Home, or [SetupGate] when setup wasn't finished on
/// this device. Clears the navigation stack either way.
Future<void> openHomeOrSetup(BuildContext context) async {
  final userId = AuthScope.of(context).session?.userId;
  final progress = await OnboardingProgressStore.instance.load(userId);
  if (!context.mounted) return;
  if (progress == null) {
    Navigator.pushNamedAndRemoveUntil(
      context,
      HomePage.routeName,
      (_) => false,
    );
  } else {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const SetupGate()),
      (_) => false,
    );
  }
}

/// Where a signed-in person lands: Home, or back in first-run setup at the
/// step they left if they closed the app before finishing it.
class SetupGate extends StatefulWidget {
  const SetupGate({super.key, this.store});

  /// Defaults to [OnboardingProgressStore.instance].
  final OnboardingProgressStore? store;

  @override
  State<SetupGate> createState() => _SetupGateState();
}

class _SetupGateState extends State<SetupGate> {
  bool _loaded = false;
  bool _started = false;
  OnboardingProgress? _progress;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final userId = AuthScope.of(context).session?.userId;
    (widget.store ?? OnboardingProgressStore.instance).load(userId).then((
      progress,
    ) {
      if (!mounted) return;
      setState(() {
        _progress = progress;
        _loaded = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return Scaffold(
        backgroundColor: AppColours.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColours.primary),
        ),
      );
    }
    final progress = _progress;
    if (progress == null) return const HomePage();
    final auth = AuthScope.of(context);
    return switch (progress.stage) {
      OnboardingStage.profile => AccountCreatedPage(
        email: auth.currentEmail ?? '',
        name: '',
        resume: progress,
      ),
      OnboardingStage.goal => GoalsSetupPage(
        isOnboarding: true,
        resume: progress,
        initialStartingWeightKg: _number(progress.answers['profileWeightKg']),
      ),
      OnboardingStage.finish => OnboardingFinishPage(resume: progress),
    };
  }

  static double? _number(Object? value) =>
      value is num ? value.toDouble() : null;
}
