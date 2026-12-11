import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/pages/create_account_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/google_sign_in_button.dart';

// Stateful widget that represents the sign-in screen.
class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  static const routeName = '/sign-in';

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  // default password to be hidden when entering
  bool _obscurePassword = true;
  // default login button to be disabled
  bool _canSubmit = false;
  //  Prevent double-taps + allow showing loading UI
  bool _isSigningIn = false;

  // Ensure valid email is entered so login button can be enabled
  bool _isValidEmail(String email) {
    final trimmed = email.trim();
    final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    return emailRegex.hasMatch(trimmed);
  }

  // function to check that email is valid & password is provided to enable login
  void _updateCanSubmit() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    final emailValid = _isValidEmail(email);
    final passwordFilled = password.isNotEmpty;

    setState(() {
      _canSubmit = emailValid && passwordFilled;
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();

    _emailFocusNode.addListener(_onFocusChange);
    _passwordFocusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    setState(() {});
  }

  ///  Called when the Log In button is pressed
  Future<void> _handleLogin() async {
    // Do nothing if not ready or already signing in
    if (!_canSubmit || _isSigningIn) return;

    // Validate the form fields (email validator + any others)
    final ok = _formKey.currentState?.validate() ?? false;
    if (!ok) return;

    setState(() => _isSigningIn = true);

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    try {
      final authController = AuthScope.of(context);
      await authController.login(email: email, password: password);

      if (!mounted) return;

      // Navigate to Home and remove everything else from the stack.
      Navigator.pushNamedAndRemoveUntil(
        context,
        HomePage.routeName,
        (_) => false,
      );
    } on AuthFailure catch (e) {
      if (!mounted) return;
      AppSnack.error(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnack.error(context, 'Sign in error: $e');
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  /// Asks Firebase to email a password reset link.
  Future<void> _handleForgotPassword() async {
    final email = await showDialog<String>(
      context: context,
      builder: (_) =>
          _ResetPasswordDialog(initialEmail: _emailController.text.trim()),
    );

    if (!mounted || email == null) return;
    if (!_isValidEmail(email)) {
      AppSnack.error(context, 'Enter a valid email');
      return;
    }

    try {
      await AuthScope.of(context).sendPasswordReset(email);
      if (!mounted) return;
      AppSnack.show(
        context,
        "If there's an account for $email, a reset link is on its way.",
        type: AppSnackType.success,
      );
    } on AuthFailure catch (e) {
      if (!mounted) return;
      AppSnack.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthSheetScaffold(
      title: 'Welcome back',
      subtitle: 'Sign in to pick up where you left off.',
      child: _buildLoginForm(),
    );
  }

  Widget _buildLoginForm() {
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const FieldLabel('Email'),
            TextFormField(
              controller: _emailController,
              focusNode: _emailFocusNode,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              style: AppTextStyles.body,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (value) {
                final v = value?.trim() ?? '';
                if (v.isEmpty) return 'Email is required';
                if (!_isValidEmail(v)) return 'Enter a valid email';
                return null;
              },
              onChanged: (_) => _updateCanSubmit(),
              onFieldSubmitted: (_) => _passwordFocusNode.requestFocus(),
              decoration: InputDecoration(
                hintText: 'Enter email',
                prefixIcon: Icon(
                  AppIcons.emailOutlined,
                  color: AppColours.textSubtle,
                ),
              ),
            ),
            const SizedBox(height: 18),
            const FieldLabel('Password'),
            TextFormField(
              controller: _passwordController,
              focusNode: _passwordFocusNode,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              style: AppTextStyles.body,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (value) {
                final v = value ?? '';
                if (v.isEmpty) return 'Password is required';
                if (v.trim().length < 8) {
                  return 'Password must be at least 8 characters';
                }
                return null;
              },
              onChanged: (_) => _updateCanSubmit(),
              onFieldSubmitted: (_) => _handleLogin(),
              decoration: InputDecoration(
                hintText: 'Enter password',
                prefixIcon: Icon(
                  AppIcons.lockOutlineRounded,
                  color: AppColours.textSubtle,
                ),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword
                        ? AppIcons.visibility
                        : AppIcons.visibilityOff,
                    color: AppColours.textSubtle,
                  ),
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _isSigningIn ? null : _handleForgotPassword,
                style: TextButton.styleFrom(
                  foregroundColor: AppColours.textSubtle,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                child: const Text('Forgot password?'),
              ),
            ),
            const SizedBox(height: 6),
            PrimaryButton(
              label: 'Log In',
              busy: _isSigningIn,
              onPressed: _canSubmit ? _handleLogin : null,
            ),
            const SizedBox(height: 20),
            GoogleSignInSection(enabled: !_isSigningIn),
            const SizedBox(height: 18),
            AuthSwitchLine(
              question: 'New to MyHealthTrackr?',
              action: 'Create an account',
              onTap: () => Navigator.pushReplacementNamed(
                context,
                CreateAccountPage.routeName,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the email to send a password reset link to.
class _ResetPasswordDialog extends StatefulWidget {
  const _ResetPasswordDialog({required this.initialEmail});

  final String initialEmail;

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialEmail,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColours.secondary,
      title: Text(
        'Reset password',
        style: TextStyle(
          fontFamily: AppTextStyles.fontFamily,
          color: AppColours.onDark,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Enter your email and we'll send you a link to set a new password.",
              style: TextStyle(
                fontFamily: AppTextStyles.fontFamily,
                color: AppColours.onDark,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.send,
              autofocus: true,
              onSubmitted: (_) => _submit(),
              style: TextStyle(
                fontFamily: AppTextStyles.fontFamily,
                color: AppColours.onDark,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: AppColours.inputFill,
                hintText: 'Email',
                hintStyle: TextStyle(color: AppColours.textFaint),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: TextStyle(color: AppColours.textMuted)),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(
            'Send link',
            style: TextStyle(
              color: AppColours.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
