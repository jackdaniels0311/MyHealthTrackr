import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/pages/account_created_page.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';

class ProfileDetailsPage extends StatefulWidget {
  const ProfileDetailsPage({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<ProfileDetailsPage> createState() => _ProfileDetailsPageState();
}

class _ProfileDetailsPageState extends State<ProfileDetailsPage> {
  static const Color _mutedText = AppColours.textSubtle;

  late UserProfile _profile;

  @override
  void initState() {
    super.initState();
    _profile = widget.profile;
  }

  Future<void> _openUpdateProfileWizard() async {
    final updatedProfile = await Navigator.push<UserProfile>(
      context,
      MaterialPageRoute(
        builder: (_) => AccountCreatedPage(
          email: _profile.email,
          name: _profile.fullName ?? '',
          isEditingProfile: true,
        ),
      ),
    );

    if (!mounted || updatedProfile == null) return;

    setState(() => _profile = updatedProfile);
    AppSnack.success(context, 'Profile updated successfully');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: Stack(
        children: [
          SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(context),
                  const SizedBox(height: 18),
                  _buildIdentityCard(),
                  const SizedBox(height: 22),
                  _buildSection(
                    title: 'Account overview',
                    subtitle: 'A summary of your account details.',
                    child: Column(
                      children: [
                        _DetailRow(
                          label: 'Display name',
                          value: _profile.displayName,
                          icon: AppIcons.badgeOutlined,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Email',
                          value: _profile.email,
                          icon: AppIcons.alternateEmailRounded,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Status',
                          value: _profile.isActive
                              ? 'Active account'
                              : 'Inactive account',
                          icon: AppIcons.shieldOutlined,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  _buildSection(
                    title: 'Health details',
                    subtitle: 'An overview of your health details.',
                    child: Column(
                      children: [
                        _DetailRow(
                          label: 'Date of birth',
                          value: _formatDate(_profile.dateOfBirth),
                          icon: AppIcons.calendarMonthRounded,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Age',
                          value: _profile.age?.toString() ?? 'Not set',
                          icon: AppIcons.cakeOutlined,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Gender',
                          value: _displayValue(_profile.gender),
                          icon: AppIcons.wcRounded,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Height',
                          value: _profile.heightCm == null
                              ? 'Not set'
                              : '${_formatNumber(_profile.heightCm!)} cm',
                          icon: AppIcons.heightRounded,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Weight',
                          value: _profile.weightKg == null
                              ? 'Not set'
                              : '${_formatNumber(_profile.weightKg!)} kg',
                          icon: AppIcons.monitorWeightOutlined,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Activity level',
                          value: _displayValue(_profile.activityLevel),
                          icon: AppIcons.directionsRunRounded,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  _buildSection(
                    title: 'Dietary profile',
                    subtitle: 'Your allergies and dietary preferences.',
                    child: Column(
                      children: [
                        _DetailRow(
                          label: 'Dietary preferences',
                          value: _displayValue(_profile.dietaryPreferences),
                          icon: AppIcons.restaurantMenuRounded,
                          isMultiline: true,
                        ),
                        const AppRowDivider(),
                        _DetailRow(
                          label: 'Allergies',
                          value: _displayValue(_profile.allergies),
                          icon: AppIcons.warningAmberRounded,
                          isMultiline: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _openUpdateProfileWizard,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColours.primary,
                        foregroundColor: AppColours.onDark,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadii.inner),
                        ),
                      ),
                      child: Text(
                        'Edit Profile',
                        style: AppTextStyles.button.copyWith(fontSize: 17),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColours.surfaceRaised,
                        foregroundColor: AppColours.onDark,
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadii.inner),
                        ),
                      ),
                      child: Text(
                        'Back',
                        style: AppTextStyles.button.copyWith(fontSize: 17),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      color: AppColours.background.withValues(alpha: 0.96),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: const BoxDecoration(
              color: AppColours.surfaceRaised,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(
                AppIcons.arrowBackRounded,
                color: AppColours.onDark,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your profile',
                  style: AppTextStyles.headline.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'An overview of your profile details.',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: _mutedText,
                    fontSize: 15,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIdentityCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: AppCard.decoration,
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColours.primary.withValues(alpha: 0.16),
            ),
            child: Center(
              child: Text(
                _profile.initials,
                style: AppTextStyles.headline.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppColours.primary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _profile.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _profile.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return AppDetailSection(title: title, subtitle: subtitle, child: child);
  }

  String _displayValue(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? 'Not set' : trimmed;
  }

  String _formatDate(DateTime? value) {
    if (value == null) return 'Not set';
    final month = _monthName(value.month);
    return '${value.day} $month ${value.year}';
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(1);
  }

  String _monthName(int month) {
    return switch (month) {
      1 => 'January',
      2 => 'February',
      3 => 'March',
      4 => 'April',
      5 => 'May',
      6 => 'June',
      7 => 'July',
      8 => 'August',
      9 => 'September',
      10 => 'October',
      11 => 'November',
      12 => 'December',
      _ => '',
    };
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    required this.icon,
    this.isMultiline = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool isMultiline;

  @override
  Widget build(BuildContext context) {
    return AppDetailRow(
      label: label,
      value: value,
      icon: icon,
      isMultiline: isMultiline,
    );
  }
}
