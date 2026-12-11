import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/identity_provider.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

/// The word the user types to confirm, so the account can't go by accident.
const deleteConfirmationWord = 'DELETE';

/// Deletes the account for good, after the user types [deleteConfirmationWord]
/// and confirms it's them (password or Google), as Firebase requires.
class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key, this.onExportFirst});

  /// Starts a data export, offered before deleting.
  final Future<void> Function()? onExportFirst;

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  final TextEditingController _confirmController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  ReauthMethod? _method;
  bool _obscurePassword = true;
  bool _isDeleting = false;
  String? _errorMessage;
  bool _started = false;

  static const _whatGoes = [
    'Your profile, goals and calorie targets',
    'Your whole food diary, saved meals and favourites',
    'Your weight and water history',
    'Your sign-in, so you can no longer log in with it',
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _loadMethod();
  }

  Future<void> _loadMethod() async {
    ReauthMethod method;
    try {
      method = await AuthScope.of(context).accountReauthMethod();
    } catch (error) {
      debugPrint('Could not tell how to confirm the user: $error');
      method = ReauthMethod.none;
    }
    if (mounted) setState(() => _method = method);
  }

  @override
  void dispose() {
    _confirmController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool get _typedConfirmation =>
      _confirmController.text.trim().toUpperCase() == deleteConfirmationWord;

  bool get _canDelete =>
      !_isDeleting &&
      _method != null &&
      _typedConfirmation &&
      (_method != ReauthMethod.password || _passwordController.text.isNotEmpty);

  Future<void> _delete() async {
    if (!_canDelete) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isDeleting = true;
      _errorMessage = null;
    });

    final auth = AuthScope.of(context);
    try {
      switch (_method) {
        case ReauthMethod.password:
          await auth.reauthenticateWithPassword(_passwordController.text);
        case ReauthMethod.google:
          final confirmed = await auth.reauthenticateWithGoogle();
          if (!confirmed) {
            if (mounted) setState(() => _isDeleting = false);
            return;
          }
        case ReauthMethod.none || null:
          break;
      }
      await auth.deleteAccount();
    } on AuthFailure catch (error) {
      _fail(error.message);
      return;
    } on ApiFailure catch (error) {
      _fail(
        error.isNetworkError
            ? "You're offline, so nothing was deleted. Connect and try again."
            : error.message,
      );
      return;
    } catch (error) {
      debugPrint('Account deletion failed: $error');
      _fail("Your account couldn't be deleted. Please try again.");
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(
      StartPage.routeName,
      (_) => false,
      arguments: const StartPageMessage(
        'Your account and all of your data have been deleted',
      ),
    );
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _isDeleting = false;
      _errorMessage = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final method = _method;
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          behavior: HitTestBehavior.translucent,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              SubPageHeader(
                title: 'Delete account',
                onBack: _isDeleting ? null : () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 22),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIconTile(
                          icon: AppIcons.warningAmberRounded,
                          colour: AppColours.danger,
                          size: 38,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            "This can't be undone",
                            style: AppTextStyles.body.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Deleting your account permanently removes:',
                      style: _bodyStyle,
                    ),
                    const SizedBox(height: 8),
                    for (final line in _whatGoes)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                AppIcons.closeRounded,
                                size: 16,
                                color: AppColours.danger,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: Text(line, style: _bodyStyle)),
                          ],
                        ),
                      ),
                    const SizedBox(height: 14),
                    Text(
                      'Data in Apple Health or Health Connect stays there.',
                      style: _bodyStyle,
                    ),
                    if (widget.onExportFirst != null) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        key: const ValueKey('delete-export-first'),
                        onPressed: _isDeleting ? null : widget.onExportFirst,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColours.primary,
                          padding: EdgeInsets.zero,
                        ),
                        icon: const Icon(AppIcons.downloadRounded, size: 18),
                        label: const Text('Export a copy of your data first'),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'Type $deleteConfirmationWord to confirm',
                style: _labelStyle,
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('delete-confirm-field'),
                controller: _confirmController,
                enabled: !_isDeleting,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setState(() {}),
                style: _fieldTextStyle,
                decoration: _fieldDecoration(hint: deleteConfirmationWord),
              ),
              if (method == ReauthMethod.password) ...[
                const SizedBox(height: 18),
                Text('Enter your password', style: _labelStyle),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('delete-password-field'),
                  controller: _passwordController,
                  enabled: !_isDeleting,
                  obscureText: _obscurePassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _delete(),
                  style: _fieldTextStyle,
                  decoration: _fieldDecoration(
                    hint: 'Password',
                    suffix: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? AppIcons.visibility
                            : AppIcons.visibilityOff,
                        color: AppColours.textMuted,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                ),
              ] else if (method == ReauthMethod.google) ...[
                const SizedBox(height: 12),
                Text(
                  "Google will ask you to confirm it's you.",
                  style: _bodyStyle,
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                Text(
                  _errorMessage!,
                  key: const ValueKey('delete-error'),
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.danger,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('delete-account-button'),
                  onPressed: _canDelete ? _delete : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColours.danger,
                    foregroundColor: AppColours.onPrimary,
                    disabledBackgroundColor: AppColours.danger.withValues(
                      alpha: 0.28,
                    ),
                    disabledForegroundColor: AppColours.onPrimary.withValues(
                      alpha: 0.85,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.inner),
                    ),
                  ),
                  child: _isDeleting
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColours.onDark,
                          ),
                        )
                      : Text(
                          'Delete my account',
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static TextStyle get _bodyStyle => AppTextStyles.label.copyWith(
    color: AppColours.textSubtle,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  static TextStyle get _labelStyle => AppTextStyles.label.copyWith(
    color: AppColours.textMuted,
    fontWeight: FontWeight.w600,
  );

  static TextStyle get _fieldTextStyle =>
      TextStyle(fontFamily: AppTextStyles.fontFamily, color: AppColours.onDark);

  static InputDecoration _fieldDecoration({
    required String hint,
    Widget? suffix,
  }) {
    return InputDecoration(
      filled: true,
      fillColor: AppColours.inputFill,
      hintText: hint,
      hintStyle: TextStyle(
        fontFamily: AppTextStyles.fontFamily,
        color: AppColours.textFaint,
      ),
      suffixIcon: suffix,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: BorderSide(color: AppColours.danger, width: 2),
      ),
    );
  }
}
