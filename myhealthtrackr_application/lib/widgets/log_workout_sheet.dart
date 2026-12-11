import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/manual_workouts.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/activity_card.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/confirmation_dialog.dart';
import 'package:myhealthtrackr/widgets/health_workouts_card.dart';

/// Logs a workout the phone or watch didn't record, or edits or deletes
/// one logged earlier when [existing] is given. True when something
/// changed.
Future<bool> showLogWorkoutSheet(
  BuildContext context, {
  HealthWorkout? existing,
  ManualWorkoutsService? service,
}) async {
  final workouts = service ?? ManualWorkoutsService.instance;
  await workouts.initialize();
  if (!context.mounted) return false;
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    builder: (context) =>
        LogWorkoutSheet(existing: existing, service: workouts),
  );
  return changed ?? false;
}

class LogWorkoutSheet extends StatefulWidget {
  const LogWorkoutSheet({super.key, this.existing, required this.service});

  final HealthWorkout? existing;
  final ManualWorkoutsService service;

  @override
  State<LogWorkoutSheet> createState() => _LogWorkoutSheetState();
}

class _LogWorkoutSheetState extends State<LogWorkoutSheet> {
  static const _range = ManualWorkoutsService.durationRange;

  late WorkoutKind _kind;
  late int _minutes;
  late DateTime _start;
  final _kcalController = TextEditingController();

  /// Once the user types their own number, changing the type or length no
  /// longer overwrites it.
  late bool _kcalEdited;
  bool _saving = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _kind = existing.kind;
      _minutes = existing.duration.inMinutes.clamp(_range.min, _range.max);
      _start = existing.start;
      _kcalController.text = '${existing.kcal?.round() ?? 0}';
      _kcalEdited = true;
    } else {
      _kind = WorkoutKind.strength;
      _minutes = 30;
      // Most people log straight after finishing.
      final now = DateTime.now();
      final ended = DateTime(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute - now.minute % 5,
      );
      _start = ended.subtract(Duration(minutes: _minutes));
      _kcalEdited = false;
      _refreshEstimate();
    }
  }

  @override
  void dispose() {
    _kcalController.dispose();
    super.dispose();
  }

  void _refreshEstimate() {
    if (_kcalEdited) return;
    final kcal = widget.service.estimateCalories(
      _kind,
      Duration(minutes: _minutes),
    );
    _kcalController.text = '${kcal.round()}';
  }

  double get _kcal => double.tryParse(_kcalController.text.trim()) ?? 0;

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _start.isAfter(now) ? now : _start,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start),
    );
    if (time == null || !mounted) return;
    setState(() {
      _start = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await widget.service.save(
      id: widget.existing?.id,
      kind: _kind,
      start: _start,
      duration: Duration(minutes: _minutes),
      kcal: _kcal,
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete workout?',
      message: 'Its calories come off today\'s Burned total.',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await widget.service.delete(widget.existing!.id);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _editing ? 'Edit workout' : 'Log a workout',
                      style: AppTextStyles.title.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (_editing)
                    TextButton(
                      key: const ValueKey('log-workout-delete'),
                      onPressed: _saving ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColours.danger,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Delete'),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'For exercise your phone or watch didn\'t record. Its '
                'calories are added to Burned.',
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 16),
              _label('Type'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final kind in WorkoutKind.values)
                    ChoiceChip(
                      key: ValueKey('log-workout-kind-${kind.name}'),
                      avatar: Icon(
                        workoutIcon(kind),
                        size: 18,
                        color: kind == _kind
                            ? AppColours.onDark
                            : AppColours.textSubtle,
                      ),
                      label: Text(kind.label),
                      selected: kind == _kind,
                      showCheckmark: false,
                      selectedColor: workoutColour.withValues(alpha: 0.35),
                      backgroundColor: AppColours.surfaceRaised,
                      side: BorderSide(
                        color: kind == _kind
                            ? workoutColour
                            : Colors.transparent,
                      ),
                      labelStyle: AppTextStyles.label.copyWith(
                        color: kind == _kind
                            ? AppColours.onDark
                            : AppColours.textPrimary,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                      onSelected: (_) => setState(() {
                        _kind = kind;
                        _refreshEstimate();
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _buildDuration(),
              const SizedBox(height: 10),
              _buildStart(),
              const SizedBox(height: 10),
              _buildCalories(),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('log-workout-save'),
                  onPressed: _saving ? null : _save,
                  child: Text(_editing ? 'Save' : 'Log workout'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8),
    child: Text(
      text,
      style: AppTextStyles.label.copyWith(
        color: AppColours.textSubtle,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _buildDuration() {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          const AppIconTile(
            icon: AppIcons.scheduleRounded,
            colour: workoutColour,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Length',
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          _stepButton(
            key: 'log-workout-minutes-minus',
            icon: AppIcons.removeRounded,
            tooltip: 'Shorter',
            onPressed: _minutes > _range.min
                ? () => _setMinutes(_minutes - _range.step)
                : null,
          ),
          SizedBox(
            width: 92,
            child: Text(
              formatWorkoutDuration(Duration(minutes: _minutes)),
              key: const ValueKey('log-workout-minutes-value'),
              textAlign: TextAlign.center,
              maxLines: 1,
              style: AppTextStyles.title.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          _stepButton(
            key: 'log-workout-minutes-plus',
            icon: AppIcons.addRounded,
            tooltip: 'Longer',
            onPressed: _minutes < _range.max
                ? () => _setMinutes(_minutes + _range.step)
                : null,
          ),
        ],
      ),
    );
  }

  void _setMinutes(int minutes) {
    setState(() {
      _minutes = minutes.clamp(_range.min, _range.max);
      _refreshEstimate();
    });
  }

  Widget _buildStart() {
    final time = TimeOfDay.fromDateTime(_start).format(context);
    return AppCard(
      key: const ValueKey('log-workout-start'),
      onTap: _pickStart,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          const AppIconTile(
            icon: AppIcons.calendarMonthRounded,
            colour: workoutColour,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Started',
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            '${_dayLabel(_start)}, $time',
            style: AppTextStyles.body.copyWith(color: AppColours.textSubtle),
          ),
          const SizedBox(width: 4),
          const Icon(
            AppIcons.chevronRightRounded,
            color: AppColours.textSubtle,
          ),
        ],
      ),
    );
  }

  Widget _buildCalories() {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIconTile(
                icon: AppIcons.localFireDepartmentRounded,
                colour: burnedColour,
                size: 32,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Calories burned',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              SizedBox(
                width: 110,
                child: TextField(
                  key: const ValueKey('log-workout-kcal'),
                  controller: _kcalController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  textAlign: TextAlign.end,
                  onChanged: (_) => setState(() => _kcalEdited = true),
                  style: AppTextStyles.title.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: AppColours.inputFill,
                    suffixText: ' kcal',
                    suffixStyle: AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      letterSpacing: 0,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.chip),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _kcalEdited
                ? 'Your own number. Leave at 0 to log the time only.'
                : 'Estimated from the type, length and your weight. Change '
                      'it if your machine or class gave you a number.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepButton({
    required String key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    return IconButton(
      key: ValueKey(key),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: AppColours.surfaceRaised,
        foregroundColor: AppColours.textPrimary,
        disabledBackgroundColor: AppColours.surfaceRaised.withValues(
          alpha: 0.4,
        ),
        disabledForegroundColor: AppColours.textSubtle,
      ),
      icon: Icon(icon, size: 20),
    );
  }
}

String _dayLabel(DateTime day) {
  final today = DateTime.now();
  final midnight = DateTime(today.year, today.month, today.day);
  final gap = midnight
      .difference(DateTime(day.year, day.month, day.day))
      .inDays;
  if (gap == 0) return 'Today';
  if (gap == 1) return 'Yesterday';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${day.day} ${months[day.month - 1]}';
}
