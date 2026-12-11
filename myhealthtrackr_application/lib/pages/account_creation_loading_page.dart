import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/account_created_page.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/onboarding_progress.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

class AccountCreationLoadingPage extends StatefulWidget {
  const AccountCreationLoadingPage({
    super.key,
    required this.name,
    required this.email,
    required this.password,
  });

  final String name;
  final String email;
  final String password;

  @override
  State<AccountCreationLoadingPage> createState() =>
      _AccountCreationLoadingPageState();
}

class _AccountCreationLoadingPageState
    extends State<AccountCreationLoadingPage> {
  bool _hasStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasStarted) return;
    _hasStarted = true;
    _createAccount();
  }

  Future<void> _createAccount() async {
    try {
      final session = await AuthScope.of(context).createAccount(
        name: widget.name,
        email: widget.email,
        password: widget.password,
      );
      // Until setup is finished, opening the app comes back to it.
      await OnboardingProgressStore.instance.save(
        session.userId,
        const OnboardingProgress(stage: OnboardingStage.profile),
      );

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) =>
              AccountCreatedPage(email: widget.email, name: widget.name),
        ),
        (_) => false,
      );
    } on AuthFailure catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop<String>(error.message);
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop<String>('Create account error: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingLoadingView(
      title: 'Creating your account',
      body: 'This only takes a moment.',
    );
  }
}
