import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/account_creation_loading_page.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

/// Second step of creating an email account: name and password for the email
/// entered on [CreateAccountPage].
class CreateAccountDetailsPage extends StatefulWidget {
  const CreateAccountDetailsPage({super.key, required this.email});

  final String email;

  @override
  State<CreateAccountDetailsPage> createState() =>
      _CreateAccountDetailsPageState();
}

class _CreateAccountDetailsPageState extends State<CreateAccountDetailsPage> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _canSubmit = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();
    super.dispose();
  }

  void _updateCanSubmit() {
    final password = _passwordController.text;
    setState(() {
      _canSubmit =
          _nameController.text.trim().isNotEmpty &&
          password.length >= 8 &&
          password == _confirmPasswordController.text;
    });
  }

  Future<void> _handleCreateAccount() async {
    if (_isSubmitting || !_canSubmit) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSubmitting = true);

    final errorMessage = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => AccountCreationLoadingPage(
          name: _nameController.text.trim(),
          email: widget.email,
          password: _passwordController.text,
        ),
      ),
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (errorMessage != null) AppSnack.error(context, errorMessage);
  }

  Widget _visibilityToggle(bool obscured, VoidCallback onPressed) {
    return IconButton(
      tooltip: obscured ? 'Show password' : 'Hide password',
      icon: Icon(
        obscured ? AppIcons.visibility : AppIcons.visibilityOff,
        color: AppColours.textSubtle,
      ),
      onPressed: onPressed,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthSheetScaffold(
      title: 'Your details',
      subtitle: 'Creating an account for ${widget.email}',
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FieldLabel('Name'),
              TextFormField(
                controller: _nameController,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                style: AppTextStyles.body,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return 'Full name is required';
                  if (text.length > 255) return 'Full name is too long';
                  return null;
                },
                onChanged: (_) => _updateCanSubmit(),
                onFieldSubmitted: (_) => _passwordFocusNode.requestFocus(),
                decoration: InputDecoration(
                  hintText: 'Enter full name',
                  prefixIcon: Icon(
                    AppIcons.personOutlineRounded,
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
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                style: AppTextStyles.body,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) {
                  final text = value ?? '';
                  if (text.isEmpty) return 'Password is required';
                  if (text.length < 8) {
                    return 'Password must be at least 8 characters';
                  }
                  return null;
                },
                onChanged: (_) => _updateCanSubmit(),
                onFieldSubmitted: (_) =>
                    _confirmPasswordFocusNode.requestFocus(),
                decoration: InputDecoration(
                  hintText: 'Create password',
                  helperText: 'At least 8 characters',
                  helperStyle: AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    fontWeight: FontWeight.w400,
                    letterSpacing: 0,
                  ),
                  prefixIcon: Icon(
                    AppIcons.lockOutlineRounded,
                    color: AppColours.textSubtle,
                  ),
                  suffixIcon: _visibilityToggle(
                    _obscurePassword,
                    () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const FieldLabel('Confirm password'),
              TextFormField(
                controller: _confirmPasswordController,
                focusNode: _confirmPasswordFocusNode,
                obscureText: _obscureConfirmPassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                style: AppTextStyles.body,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) {
                  final text = value ?? '';
                  if (text.isEmpty) return 'Please confirm your password';
                  if (text != _passwordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
                onChanged: (_) => _updateCanSubmit(),
                onFieldSubmitted: (_) => _handleCreateAccount(),
                decoration: InputDecoration(
                  hintText: 'Confirm password',
                  prefixIcon: Icon(
                    AppIcons.lockResetRounded,
                    color: AppColours.textSubtle,
                  ),
                  suffixIcon: _visibilityToggle(
                    _obscureConfirmPassword,
                    () => setState(
                      () => _obscureConfirmPassword = !_obscureConfirmPassword,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              PrimaryButton(
                label: 'Create account',
                busy: _isSubmitting,
                onPressed: _canSubmit ? _handleCreateAccount : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
