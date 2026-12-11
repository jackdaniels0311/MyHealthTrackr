import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_runner.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

/// Turns Apple Health or Health Connect sync on or off, and shows what syncs.
class HealthSyncPage extends StatefulWidget {
  const HealthSyncPage({super.key, this.service});

  /// Defaults to [HealthSyncService.instance].
  final HealthSyncService? service;

  @override
  State<HealthSyncPage> createState() => _HealthSyncPageState();
}

class _HealthSyncPageState extends State<HealthSyncPage>
    with WidgetsBindingObserver {
  HealthSyncService get _service =>
      widget.service ?? HealthSyncService.instance;
  bool _turningOn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service.initialize();
    _service.checkAvailability();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may have just installed Health Connect.
    if (state == AppLifecycleState.resumed) _service.checkAvailability();
  }

  HealthPlatform get _platform => _service.platform;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _service,
          builder: (context, _) => ListView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              SubPageHeader(
                title: _platform.label,
                subtitle: 'Keep your weight in step with ${_platform.appName}.',
                onBack: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 20),
              if (_service.availability == HealthAvailability.unsupported)
                _buildUnsupportedCard()
              else if (_service.availability == HealthAvailability.needsInstall)
                _buildInstallCard()
              else ...[
                _buildSyncCard(),
                const SizedBox(height: 24),
                _buildWhatSyncs(),
                const SizedBox(height: 16),
                _buildFootnote(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSyncCard() {
    final enabled = _service.enabled;
    return DecoratedBox(
      decoration: AppCard.decoration,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              children: [
                const AppIconTile(
                  icon: AppIcons.favoriteRounded,
                  colour: AppColours.accentAlert,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sync with ${_platform.label}',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        _statusLine(),
                        style: AppTextStyles.bodyMuted.copyWith(
                          color: _service.lastError != null
                              ? AppColours.warning
                              : enabled
                              ? AppColours.textPrimary
                              : AppColours.textSubtle,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_turningOn)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColours.primary,
                      ),
                    ),
                  )
                else
                  Switch(
                    key: const ValueKey('health-sync-switch'),
                    value: enabled,
                    activeThumbColor: AppColours.onDark,
                    activeTrackColor: AppColours.primary,
                    inactiveThumbColor: AppColours.textSubtle,
                    inactiveTrackColor: AppColours.surfaceTrack,
                    trackOutlineColor: const WidgetStatePropertyAll(
                      AppColours.transparent,
                    ),
                    onChanged: _toggle,
                  ),
              ],
            ),
          ),
          if (enabled) ...[
            const Divider(height: 1, indent: 64, color: AppColours.panelBorder),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('health-sync-now'),
                onTap: _service.syncing ? null : _syncNow,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppRadii.card),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                  child: Row(
                    children: [
                      const AppIconTile(
                        icon: AppIcons.syncRounded,
                        colour: AppColours.primary,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          _service.syncing ? 'Syncing…' : 'Sync now',
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _service.syncing
                                ? AppColours.textSubtle
                                : AppColours.textPrimary,
                          ),
                        ),
                      ),
                      const Icon(
                        AppIcons.chevronRightRounded,
                        color: AppColours.textSubtle,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWhatSyncs() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppSectionHeader(title: 'What syncs'),
        DecoratedBox(
          decoration: AppCard.decoration,
          child: Column(
            children: [
              _buildInfoRow(
                icon: AppIcons.monitorWeightOutlined,
                colour: AppColours.accentProtein,
                title: 'Weight',
                body:
                    'Both ways. Weigh-ins from ${_platform.appName} and smart '
                    'scales are added here, and weights you log here are '
                    'saved there.',
              ),
              const Divider(
                height: 1,
                indent: 64,
                color: AppColours.panelBorder,
              ),
              _buildInfoRow(
                icon: AppIcons.localFireDepartmentRounded,
                colour: AppColours.activityBurned,
                title: 'Active calories',
                body: _activeBody(),
              ),
              const Divider(
                height: 1,
                indent: 64,
                color: AppColours.panelBorder,
              ),
              _buildInfoRow(
                icon: AppIcons.directionsWalkRounded,
                colour: AppColours.activitySteps,
                title: 'Steps',
                body: _stepsBody(),
              ),
              const Divider(
                height: 1,
                indent: 64,
                color: AppColours.panelBorder,
              ),
              _buildInfoRow(
                icon: AppIcons.fitnessCenterRounded,
                colour: AppColours.activityWorkout,
                title: 'Workouts',
                body: _workoutsBody(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _activeBody() {
    final kcal = _service.healthActiveCaloriesToday;
    const base =
        'Read only. Shown on Home next to what you\'ve eaten. It doesn\'t '
        'change your calorie goal.';
    if (kcal == null) return base;
    return '${kcal.round()} kcal so far today. $base';
  }

  String _stepsBody() {
    final steps = _service.stepsToday;
    const base = 'Read only. Today\'s count is shown on Home.';
    if (steps == null) return base;
    final count = CalorieBreakdownCard.formatCalories(steps.toDouble());
    return '$count steps so far today. $base';
  }

  String _workoutsBody() {
    final count = _service.healthWorkoutsToday.length;
    const base =
        'Read only. Listed on the Activity page with their time, length '
        'and calories.';
    if (count == 0) return base;
    return '$count workout${count == 1 ? '' : 's'} today. $base';
  }

  Widget _buildInfoRow({
    required IconData icon,
    required Color colour,
    required String title,
    required String body,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIconTile(icon: icon, colour: colour),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFootnote() {
    final where = _platform == HealthPlatform.appleHealth
        ? 'In the Health app, tap your picture, then Apps, then '
              'MyHealthTrackr to change what it can read or write.'
        : 'Open Health Connect, then App permissions, then MyHealthTrackr to '
              'change what it can read or write.';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        'The first sync brings in the last 30 days of weigh-ins. Home checks '
        'for new ones each time you open it. $where',
        style: AppTextStyles.bodyMuted.copyWith(
          color: AppColours.textSubtle,
          fontSize: 13,
        ),
      ),
    );
  }

  Widget _buildInstallCard() {
    return _buildNoticeCard(
      icon: AppIcons.favoriteRounded,
      colour: AppColours.accentAlert,
      title: 'Health Connect isn\'t set up',
      body:
          'Install or update Health Connect from Google Play, then come back '
          'here to turn on sync.',
      action: OutlinedButton(
        onPressed: _service.openInstall,
        child: const Text('Get Health Connect'),
      ),
    );
  }

  Widget _buildUnsupportedCard() {
    return _buildNoticeCard(
      icon: AppIcons.warningAmberRounded,
      colour: AppColours.warning,
      title: 'Not available on this device',
      body:
          'Health sync works on an iPhone with Apple Health, or an Android '
          'phone with Health Connect.',
    );
  }

  Widget _buildNoticeCard({
    required IconData icon,
    required Color colour,
    required String title,
    required String body,
    Widget? action,
  }) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconTile(icon: icon, colour: colour),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: action),
          ],
        ],
      ),
    );
  }

  String _statusLine() {
    if (_service.lastError != null) return _service.lastError!;
    if (!_service.enabled) return 'Off';
    if (_service.syncing) return 'Syncing…';
    final last = _service.lastSyncedAt;
    if (last == null) return 'On';
    return 'On · Last synced ${_describeAgo(last)}';
  }

  String _describeAgo(DateTime time) {
    final gap = DateTime.now().difference(time);
    if (gap.inMinutes < 1) return 'just now';
    if (gap.inMinutes < 60) return '${gap.inMinutes} min ago';
    if (gap.inHours < 24) {
      return gap.inHours == 1 ? '1 hour ago' : '${gap.inHours} hours ago';
    }
    return TimeOfDay.fromDateTime(time).format(context) +
        (gap.inDays == 1 ? ' yesterday' : ', ${gap.inDays} days ago');
  }

  Future<void> _toggle(bool on) async {
    if (!on) {
      await _service.turnOff();
      return;
    }
    setState(() => _turningOn = true);
    final turnedOn = await _service.turnOn();
    if (!mounted) return;
    setState(() => _turningOn = false);
    if (!turnedOn) {
      AppSnack.warning(
        context,
        'Allow MyHealthTrackr in ${_platform.appName} to turn on sync.',
      );
      return;
    }
    await _syncNow();
  }

  Future<void> _syncNow() async {
    final runner = HealthSyncRunner(auth: AuthScope.of(context));
    try {
      final result = await runner.syncNow();
      if (!mounted) return;
      final count = result.importedWeights;
      AppSnack.success(
        context,
        count == 0
            ? 'Up to date with ${_platform.label}.'
            : 'Added $count weigh-in${count == 1 ? '' : 's'} from '
                  '${_platform.label}.',
      );
    } on ApiFailure catch (error) {
      if (!mounted) return;
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      AppSnack.error(
        context,
        'Couldn\'t sync with ${_platform.label}. Please try again.',
      );
    }
  }
}
