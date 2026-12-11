import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/create_account_details_page.dart';
import 'package:myhealthtrackr/pages/sign_in_page.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/google_sign_in_button.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

/// First step of signing up: an email, or Google instead.
class CreateAccountPage extends StatefulWidget {
  const CreateAccountPage({super.key});

  static const routeName = '/create-account';

  @override
  State<CreateAccountPage> createState() => _CreateAccountPageState();
}

class _CreateAccountPageState extends State<CreateAccountPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _canSubmit = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  static bool isValidEmail(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.trim());

  void _updateCanSubmit() {
    final canSubmit = isValidEmail(_emailController.text);
    if (canSubmit != _canSubmit) setState(() => _canSubmit = canSubmit);
  }

  /// Moves on to choosing a name and password for this email.
  void _continueWithEmail() {
    if (!_canSubmit) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            CreateAccountDetailsPage(email: _emailController.text.trim()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthSheetScaffold(
      title: 'Create your account',
      subtitle: 'Free, and it takes about a minute.',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const FieldLabel('Email'),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              style: AppTextStyles.body,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (value) {
                final text = value?.trim() ?? '';
                if (text.isEmpty) return 'Email is required';
                if (!isValidEmail(text)) return 'Enter a valid email';
                return null;
              },
              onChanged: (_) => _updateCanSubmit(),
              onFieldSubmitted: (_) => _continueWithEmail(),
              decoration: InputDecoration(
                hintText: 'Enter email',
                prefixIcon: Icon(
                  AppIcons.emailOutlined,
                  color: AppColours.textSubtle,
                ),
              ),
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: 'Continue with email',
              onPressed: _canSubmit ? _continueWithEmail : null,
            ),
            const SizedBox(height: 20),
            const GoogleSignInSection(),
            const SizedBox(height: 18),
            AuthSwitchLine(
              question: 'Already have an account?',
              action: 'Sign in',
              onTap: () =>
                  Navigator.pushReplacementNamed(context, SignInPage.routeName),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Already have an account? Sign in" under a sign-in or sign-up form.
class AuthSwitchLine extends StatelessWidget {
  const AuthSwitchLine({
    super.key,
    required this.question,
    required this.action,
    required this.onTap,
  });

  final String question;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          question,
          style: AppTextStyles.body.copyWith(color: AppColours.textSubtle),
        ),
        TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(44, 40),
          ),
          child: Text(action),
        ),
      ],
    );
  }
}
