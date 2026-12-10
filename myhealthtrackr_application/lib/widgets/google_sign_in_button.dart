import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/account_created_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';

/// "or" divider followed by a "Continue with Google" button.
///
/// Signs in or up with Google. New accounts go on to profile setup and
/// existing ones go home.
class GoogleSignInSection extends StatefulWidget {
  const GoogleSignInSection({super.key, this.enabled = true});

  /// False while the page's own form is submitting.
  final bool enabled;

  @override
  State<GoogleSignInSection> createState() => _GoogleSignInSectionState();
}

class _GoogleSignInSectionState extends State<GoogleSignInSection> {
  bool _busy = false;

  Future<void> _continueWithGoogle() async {
    if (_busy || !widget.enabled) return;
    setState(() => _busy = true);

    try {
      final controller = AuthScope.of(context);
      final session = await controller.signInWithGoogle();
      if (!mounted || session == null) return;

      if (session.isNewUser) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => AccountCreatedPage(
              email: controller.currentEmail ?? '',
              name: controller.lastSignInName ?? '',
              successMessage: 'Account created successfully',
            ),
          ),
          (_) => false,
        );
      } else {
        Navigator.pushNamedAndRemoveUntil(
          context,
          HomePage.routeName,
          (_) => false,
        );
      }
    } on AuthFailure catch (error) {
      if (!mounted) return;
      AppSnack.error(context, error.message);
    } catch (error) {
      if (!mounted) return;
      AppSnack.error(context, 'Google sign-in error: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const dividerColour = AppColours.textFaint;
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Divider(color: dividerColour)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'or',
                style: AppTextStyles.body.copyWith(color: AppColours.textMuted),
              ),
            ),
            const Expanded(child: Divider(color: dividerColour)),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: _busy || !widget.enabled ? null : _continueWithGoogle,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              backgroundColor: AppColours.inputFill,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
            ),
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: AppColours.onDark,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/icons/google.png',
                        width: 20,
                        height: 20,
                      ),
                      const SizedBox(width: 10),
                      const Flexible(
                        child: Text(
                          'Continue with Google',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTextStyles.fontFamily,
                            fontSize: 16,
                            color: AppColours.onDark,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
