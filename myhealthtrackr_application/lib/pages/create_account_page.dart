import 'package:myhealthtrackr/pages/create_account_details_page.dart';
import 'package:flutter/material.dart';
import 'package:myhealthtrackr/widgets/google_sign_in_button.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/pages/sign_in_page.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

class CreateAccountPage extends StatefulWidget {
  const CreateAccountPage({super.key});

  static const routeName = '/create-account';

  @override
  State<CreateAccountPage> createState() => _CreateAccountPageState();
}

class _CreateAccountPageState extends State<CreateAccountPage> {
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();

  final _emailFocusNode = FocusNode();

  bool _canSubmit = false;

  @override
  void initState() {
    super.initState();

    _emailFocusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _emailController.dispose();

    _emailFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    setState(() {});
  }

  bool _isValidEmail(String email) {
    final trimmed = email.trim();
    final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    return emailRegex.hasMatch(trimmed);
  }

  void _updateCanSubmit() {
    setState(() {
      _canSubmit = _isValidEmail(_emailController.text);
    });
  }

  /// Moves on to choosing a name and password for this email.
  void _continueWithEmail() {
    if (!_canSubmit) return;
    final formIsValid = _formKey.currentState?.validate() ?? false;
    if (!formIsValid) return;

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
    final backgroundCacheWidth =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round();

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/background.jpg',
            fit: BoxFit.cover,
            cacheWidth: backgroundCacheWidth,
            filterQuality: FilterQuality.low,
          ),
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColours.overlayLight,
                  AppColours.transparent,
                  AppColours.overlayDark,
                ],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        decoration: const BoxDecoration(
                          color: AppColours.surfaceRaised,
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          icon: const Icon(
                            AppIcons.arrowBack,
                            color: AppColours.onDark,
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'MyHealthTrackr',
                              style: TextStyle(
                                fontFamily: AppTextStyles.fontFamily,
                                fontSize: 45,
                                fontWeight: FontWeight.bold,
                                color: AppColours.onDark,
                              ),
                            ),
                            TextSpan(
                              text: '.',
                              style: TextStyle(
                                fontFamily: AppTextStyles.fontFamily,
                                fontSize: 45,
                                fontWeight: FontWeight.bold,
                                color: AppColours.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.8,
              ),
              decoration: const BoxDecoration(
                color: AppColours.secondary,
                borderRadius: BorderRadius.vertical(top: Radius.circular(45)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
                  child: _buildCreateAccountForm(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateAccountForm(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(
            child: Text(
              'Create Account',
              style: TextStyle(
                fontFamily: AppTextStyles.fontFamily,
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: AppColours.onDark,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              'Set up your account and start tracking your health.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textMuted,
                fontSize: 16,
              ),
            ),
          ),
          const SizedBox(height: 24),
          _buildFieldLabel('Email'),
          const SizedBox(height: 8),
          _buildTextField(
            controller: _emailController,
            focusNode: _emailFocusNode,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            hintText: 'Enter email',
            prefixIcon: AppIcons.emailOutlined,
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return 'Email is required';
              if (!_isValidEmail(text)) return 'Enter a valid email';
              return null;
            },
            onChanged: (_) => _updateCanSubmit(),
            onFieldSubmitted: (_) => _continueWithEmail(),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _continueWithEmail,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                backgroundColor: _canSubmit
                    ? AppColours.primaryActive
                    : AppColours.primaryPressed,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.inner),
                ),
                elevation: _canSubmit ? 2 : 0,
              ),
              child: const Text(
                'Continue with email',
                style: TextStyle(
                  fontFamily: AppTextStyles.fontFamily,
                  fontSize: 16,
                  color: AppColours.onDark,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const GoogleSignInSection(),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'Already have an account?',
              style: AppTextStyles.body.copyWith(color: AppColours.onDark),
            ),
          ),
          GestureDetector(
            onTap: () {
              Navigator.pushReplacementNamed(context, SignInPage.routeName);
            },
            child: const Center(
              child: Text(
                'Sign In',
                style: TextStyle(
                  fontFamily: AppTextStyles.fontFamily,
                  color: AppColours.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFieldLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        fontFamily: AppTextStyles.fontFamily,
        color: AppColours.onDark,
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hintText,
    required IconData prefixIcon,
    required String? Function(String?) validator,
    required ValueChanged<String> onChanged,
    required ValueChanged<String> onFieldSubmitted,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    bool obscureText = false,
    Widget? suffix,
  }) {
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      style: const TextStyle(
        fontFamily: AppTextStyles.fontFamily,
        color: AppColours.onDark,
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      decoration: InputDecoration(
        filled: true,
        fillColor: AppColours.inputFill,
        prefixIcon: Icon(prefixIcon, color: AppColours.textMuted),
        suffixIcon: suffix,
        hintText: hintText,
        hintStyle: const TextStyle(
          fontFamily: AppTextStyles.fontFamily,
          color: AppColours.textFaint,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: AppColours.primary, width: 2),
        ),
      ),
    );
  }
}
