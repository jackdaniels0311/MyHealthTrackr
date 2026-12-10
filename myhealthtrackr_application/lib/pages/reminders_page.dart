import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

/// Turns each reminder on or off and sets when it goes off.
class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key, this.service});

  /// Defaults to [ReminderService.instance].
  final ReminderService? service;

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage>
    with WidgetsBindingObserver {
  ReminderService get _service => widget.service ?? ReminderService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may have just allowed notifications in Settings.
    if (state == AppLifecycleState.resumed) _service.refresh();
  }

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
                title: 'Reminders',
                subtitle: 'Get a nudge when it\'s time to log.',
                onBack: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 20),
              if (_service.anyEnabled &&
                  _service.permissionGranted == false) ...[
                _buildPermissionCard(),
                const SizedBox(height: 20),
              ],
              _buildSection('Meals', const [
                ReminderKind.breakfast,
                ReminderKind.lunch,
                ReminderKind.dinner,
              ]),
              const SizedBox(height: 24),
              _buildSection('Water', const [ReminderKind.water]),
              const SizedBox(height: 24),
              _buildSection('Weight', const [ReminderKind.weighIn]),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Reminders are skipped on days you\'ve already logged that '
                  'meal, hit your water goal or weighed in. Open the app '
                  'every few days to keep them coming.',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSection(String title, List<ReminderKind> kinds) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: title),
        DecoratedBox(
          decoration: AppCard.decoration,
          child: Column(
            children: [
              for (final (index, kind) in kinds.indexed) ...[
                if (index > 0)
                  const Divider(
                    height: 1,
                    indent: 64,
                    color: AppColours.panelBorder,
                  ),
                _buildRow(_service.settingFor(kind)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRow(ReminderSetting setting) {
    final kind = setting.kind;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('reminder-row-${kind.name}'),
        onTap: () => _editTime(setting),
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              AppIconTile(icon: kind.icon, colour: kind.colour),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind.label,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      _describe(setting),
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: setting.enabled
                            ? AppColours.textPrimary
                            : AppColours.textSubtle,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              AppRoundIconButton(
                key: ValueKey('reminder-edit-${kind.name}'),
                icon: AppIcons.editOutlined,
                tooltip: kind.isWeekly
                    ? 'Edit ${kind.label} day and time'
                    : kind.maxTimesPerDay > 1
                    ? 'Edit ${kind.label} times'
                    : 'Edit ${kind.label} time',
                onPressed: () => _editTime(setting),
              ),
              const SizedBox(width: 6),
              Switch(
                key: ValueKey('reminder-switch-${kind.name}'),
                value: setting.enabled,
                activeThumbColor: AppColours.onDark,
                activeTrackColor: AppColours.primary,
                inactiveThumbColor: AppColours.textSubtle,
                inactiveTrackColor: AppColours.surfaceTrack,
                trackOutlineColor: const WidgetStatePropertyAll(
                  AppColours.transparent,
                ),
                onChanged: (value) => _toggle(setting, value),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPermissionCard() {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIconTile(
                icon: AppIcons.notificationsOffRounded,
                colour: AppColours.warning,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Notifications are turned off for MyHealthTrackr',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Your reminders are saved, but they won\'t pop up until you allow '
            'notifications in Settings.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _service.openSystemSettings,
              child: const Text('Open Settings'),
            ),
          ),
        ],
      ),
    );
  }

  String _describe(ReminderSetting setting) {
    final time = _joinTimes(setting.times);
    final when = setting.kind.isWeekly
        ? '${_weekdayNames[setting.weekday - 1]}s at $time'
        : 'Every day at $time';
    return setting.enabled ? when : 'Off · $when';
  }

  String _joinTimes(List<TimeOfDay> times) {
    final labels = [for (final time in times) time.format(context)];
    if (labels.length == 1) return labels.single;
    return '${labels.sublist(0, labels.length - 1).join(', ')} and '
        '${labels.last}';
  }

  Future<void> _toggle(ReminderSetting setting, bool enabled) async {
    await _service.updateSetting(setting.copyWith(enabled: enabled));
    if (!enabled || _service.permissionGranted == true) return;
    final granted = await _service.requestPermission();
    if (!mounted || granted) return;
    AppSnack.warning(
      context,
      'Allow notifications in Settings to get reminders.',
    );
  }

  Future<void> _editTime(ReminderSetting setting) async {
    if (setting.kind.isWeekly) {
      await _editWeekly(setting);
      return;
    }
    if (setting.kind.maxTimesPerDay > 1) {
      await _editTimes(setting);
      return;
    }
    final picked = await showTimePicker(
      context: context,
      initialTime: setting.time,
      helpText: '${setting.kind.label} reminder',
    );
    if (picked == null || !mounted) return;
    await _service.updateSetting(setting.copyWith(time: picked));
    if (!setting.enabled) await _toggle(setting.copyWith(time: picked), true);
  }

  Future<void> _editTimes(ReminderSetting setting) async {
    final result = await showModalBottomSheet<ReminderSetting>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _DailyTimesSheet(setting: setting),
    );
    if (result == null || !mounted) return;
    await _service.updateSetting(result);
    if (!setting.enabled) await _toggle(result, true);
  }

  Future<void> _editWeekly(ReminderSetting setting) async {
    final result = await showModalBottomSheet<ReminderSetting>(
      context: context,
      builder: (context) => _WeeklyReminderSheet(setting: setting),
    );
    if (result == null || !mounted) return;
    await _service.updateSetting(result);
    if (!setting.enabled) await _toggle(result, true);
  }
}

class _WeeklyReminderSheet extends StatefulWidget {
  const _WeeklyReminderSheet({required this.setting});

  final ReminderSetting setting;

  @override
  State<_WeeklyReminderSheet> createState() => _WeeklyReminderSheetState();
}

class _WeeklyReminderSheetState extends State<_WeeklyReminderSheet> {
  late int _weekday = widget.setting.weekday;
  late TimeOfDay _time = widget.setting.time;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.setting.kind.label} reminder',
              style: AppTextStyles.title.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (var day = 1; day <= 7; day++) ...[
                  if (day > 1) const SizedBox(width: 6),
                  Expanded(child: _buildDay(day)),
                ],
              ],
            ),
            const SizedBox(height: 16),
            AppCard(
              onTap: _pickTime,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  const Icon(
                    AppIcons.scheduleRounded,
                    color: AppColours.textSubtle,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Time',
                    style: AppTextStyles.body.copyWith(
                      color: AppColours.textSubtle,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _time.format(context),
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(
                  context,
                ).pop(widget.setting.copyWith(weekday: _weekday, time: _time)),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDay(int day) {
    final selected = day == _weekday;
    return Semantics(
      button: true,
      selected: selected,
      label: _weekdayNames[day - 1],
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => setState(() => _weekday = day),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColours.primary : AppColours.surfaceRaised,
            borderRadius: BorderRadius.circular(AppRadii.chip),
          ),
          child: Text(
            _weekdayNames[day - 1].substring(0, 1),
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.w700,
              color: selected ? AppColours.onDark : AppColours.textSubtle,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }
}

/// Sets one, two or three times a day for a reminder such as water.
class _DailyTimesSheet extends StatefulWidget {
  const _DailyTimesSheet({required this.setting});

  final ReminderSetting setting;

  @override
  State<_DailyTimesSheet> createState() => _DailyTimesSheetState();
}

class _DailyTimesSheetState extends State<_DailyTimesSheet> {
  late final List<TimeOfDay> _times = [...widget.setting.times];

  int get _max => widget.setting.kind.maxTimesPerDay;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.setting.kind.label} reminders',
              style: AppTextStyles.title.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Up to $_max a day. Tap a time to change it.',
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),
            for (final (index, time) in _times.indexed) ...[
              if (index > 0) const SizedBox(height: 8),
              _buildTimeRow(index, time),
            ],
            if (_times.length < _max) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('reminder-times-add'),
                  onPressed: _addTime,
                  icon: const Icon(AppIcons.addRounded, size: 20),
                  label: const Text('Add another time'),
                ),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('reminder-times-save'),
                onPressed: () =>
                    Navigator.of(context).pop(widget.setting.withTimes(_times)),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeRow(int index, TimeOfDay time) {
    return AppCard(
      key: ValueKey('reminder-time-$index'),
      onTap: () => _pickTime(index),
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      child: Row(
        children: [
          const Icon(
            AppIcons.scheduleRounded,
            color: AppColours.textSubtle,
            size: 20,
          ),
          const SizedBox(width: 12),
          Text(
            'Reminder ${index + 1}',
            style: AppTextStyles.body.copyWith(color: AppColours.textSubtle),
          ),
          const Spacer(),
          Text(
            time.format(context),
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 4),
          if (_times.length > 1)
            IconButton(
              key: ValueKey('reminder-time-remove-$index'),
              tooltip: 'Remove this time',
              onPressed: () => setState(() => _times.removeAt(index)),
              icon: const Icon(
                AppIcons.closeRounded,
                color: AppColours.textSubtle,
                size: 20,
              ),
            )
          else
            const SizedBox(width: 48, height: 48),
        ],
      ),
    );
  }

  Future<void> _pickTime(int index) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _times[index],
      helpText: 'Reminder ${index + 1}',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _times[index] = picked;
      _sort();
    });
  }

  Future<void> _addTime() async {
    final last = _times.last;
    final suggested = TimeOfDay(
      hour: (last.hour + 3).clamp(0, 21),
      minute: last.minute,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: suggested,
      helpText: 'Reminder ${_times.length + 1}',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _times.add(picked);
      _sort();
    });
  }

  void _sort() {
    final sorted = ReminderSetting.sortedUniqueTimes(_times);
    _times
      ..clear()
      ..addAll(sorted);
  }
}

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
