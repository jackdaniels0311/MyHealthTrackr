import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/delete_account_page.dart';
import 'package:myhealthtrackr/services/account_data_service.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the share sheet for an exported file. [origin] is where the sheet
/// points from on iPad.
typedef ShareExport = Future<void> Function(DataExport export, Rect? origin);

Future<void> _shareWithSystemSheet(DataExport export, Rect? origin) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(export.file.path, mimeType: 'application/json')],
      subject: 'My MyHealthTrackr data',
      sharePositionOrigin: origin,
    ),
  );
}

/// Profile > Your data and account: download a copy of everything, or delete
/// the account.
class AccountDataPage extends StatefulWidget {
  const AccountDataPage({
    super.key,
    this.service = const AccountDataService(),
    this.share = _shareWithSystemSheet,
  });

  final AccountDataService service;
  final ShareExport share;

  @override
  State<AccountDataPage> createState() => _AccountDataPageState();
}

class _AccountDataPageState extends State<AccountDataPage> {
  final GlobalKey _exportButtonKey = GlobalKey();
  bool _isExporting = false;

  Rect? _exportButtonRect() {
    final box =
        _exportButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _export() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final export = await AuthScope.of(context).withAuthenticatedSession(
        (session) => widget.service.exportToFile(session: session),
      );
      if (!mounted) return;
      await widget.share(export, _exportButtonRect());
    } on ApiFailure catch (error) {
      if (mounted) AppSnack.error(context, error.message);
    } on AuthFailure catch (error) {
      if (mounted) AppSnack.error(context, error.message);
    } catch (error) {
      debugPrint('Data export failed: $error');
      if (mounted) {
        AppSnack.error(context, "Your data couldn't be exported. Try again.");
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _openDelete() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DeleteAccountPage(onExportFirst: _export),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = AuthScope.of(context).currentEmail;
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            SubPageHeader(
              title: 'Your data and account',
              subtitle: email == null ? null : 'Signed in as $email',
              onBack: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 22),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppIconTile(
                        icon: AppIcons.downloadRounded,
                        colour: AppColours.accentHydration,
                        size: 38,
                      ),
                      SizedBox(width: 12),
                      Expanded(child: _CardTitle('Export your data')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const _CardBody(
                    'Get a copy of everything MyHealthTrackr stores for you: '
                    'your profile, goals, food diary, saved and favourite '
                    'meals, weight and water history. It comes as one JSON '
                    'file you can save to Files, AirDrop or email.',
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: _exportButtonKey,
                      onPressed: _isExporting ? null : _export,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColours.primary,
                        foregroundColor: AppColours.onPrimary,
                        disabledBackgroundColor: AppColours.primaryPressed,
                        disabledForegroundColor: AppColours.onPrimary
                            .withValues(alpha: 0.85),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadii.inner),
                        ),
                      ),
                      icon: _isExporting
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColours.onDark,
                              ),
                            )
                          : const Icon(AppIcons.downloadRounded, size: 20),
                      label: Text(
                        _isExporting ? 'Preparing your data…' : 'Export data',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              onTap: _openDelete,
              child: Row(
                children: [
                  AppIconTile(
                    icon: AppIcons.deleteForeverRounded,
                    colour: AppColours.danger,
                    size: 38,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CardTitle('Delete account', colour: AppColours.danger),
                        SizedBox(height: 2),
                        _CardBody('Permanently remove your account and data'),
                      ],
                    ),
                  ),
                  Icon(
                    AppIcons.chevronRightRounded,
                    color: AppColours.textSubtle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.text, {this.colour});

  final String text;
  final Color? colour;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyles.body.copyWith(
        fontWeight: FontWeight.w700,
        color: colour,
      ),
    );
  }
}

class _CardBody extends StatelessWidget {
  const _CardBody(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyles.label.copyWith(
        color: AppColours.textSubtle,
        fontWeight: FontWeight.w500,
        height: 1.35,
      ),
    );
  }
}
