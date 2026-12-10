import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/health/activity_goals.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/activity_card.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';

/// Lets the user change their daily Workouts, Burned and Steps goals.
/// Returns the new goals, or null if dismissed.
Future<ActivityGoals?> showActivityGoalsSheet(
  BuildContext context,
  ActivityGoals goals,
) {
  return showModalBottomSheet<ActivityGoals>(
    context: context,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    builder: (context) => ActivityGoalsSheet(initial: goals),
  );
}

class ActivityGoalsSheet extends StatefulWidget {
  const ActivityGoalsSheet({super.key, required this.initial});

  final ActivityGoals initial;

  @override
  State<ActivityGoalsSheet> createState() => _ActivityGoalsSheetState();
}

class _ActivityGoalsSheetState extends State<ActivityGoalsSheet> {
  late ActivityGoals _goals = widget.initial;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Daily goals',
                    style: AppTextStyles.title.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('activity-goals-reset'),
                  onPressed: _goals.isDefault
                      ? null
                      : () => setState(() => _goals = const ActivityGoals()),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColours.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Reset'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Used for the bars on Home and the Activity page.',
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 16),
            _GoalStepper(
              keyName: 'workouts',
              icon: AppIcons.fitnessCenterRounded,
              colour: workoutColour,
              label: 'Workouts',
              unit: 'min',
              value: _goals.workoutMinutes,
              range: ActivityGoals.workoutMinutesRange,
              onChanged: (v) =>
                  setState(() => _goals = _goals.copyWith(workoutMinutes: v)),
            ),
            const SizedBox(height: 10),
            _GoalStepper(
              keyName: 'burned',
              icon: AppIcons.localFireDepartmentRounded,
              colour: burnedColour,
              label: 'Burned',
              unit: 'kcal',
              value: _goals.burnedKcal,
              range: ActivityGoals.burnedKcalRange,
              onChanged: (v) =>
                  setState(() => _goals = _goals.copyWith(burnedKcal: v)),
            ),
            const SizedBox(height: 10),
            _GoalStepper(
              keyName: 'steps',
              icon: AppIcons.directionsWalkRounded,
              colour: stepsColour,
              label: 'Steps',
              unit: 'steps',
              value: _goals.steps,
              range: ActivityGoals.stepsRange,
              onChanged: (v) =>
                  setState(() => _goals = _goals.copyWith(steps: v)),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('activity-goals-save'),
                onPressed: () => Navigator.of(context).pop(_goals),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalStepper extends StatelessWidget {
  const _GoalStepper({
    required this.keyName,
    required this.icon,
    required this.colour,
    required this.label,
    required this.unit,
    required this.value,
    required this.range,
    required this.onChanged,
  });

  final String keyName;
  final IconData icon;
  final Color colour;
  final String label;
  final String unit;
  final int value;
  final ({int min, int max, int step}) range;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final formatted = CalorieBreakdownCard.formatCalories(value.toDouble());
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          AppIconTile(icon: icon, colour: colour, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          _button(
            key: 'activity-goal-$keyName-minus',
            icon: AppIcons.removeRounded,
            tooltip: 'Lower $label goal',
            onPressed: value > range.min
                ? () => onChanged(
                    (value - range.step).clamp(range.min, range.max),
                  )
                : null,
          ),
          SizedBox(
            width: 92,
            child: Column(
              children: [
                Text(
                  formatted,
                  key: ValueKey('activity-goal-$keyName-value'),
                  maxLines: 1,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  unit,
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 12,
                    letterSpacing: 0,
                  ),
                ),
              ],
            ),
          ),
          _button(
            key: 'activity-goal-$keyName-plus',
            icon: AppIcons.addRounded,
            tooltip: 'Raise $label goal',
            onPressed: value < range.max
                ? () => onChanged(
                    (value + range.step).clamp(range.min, range.max),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _button({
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
