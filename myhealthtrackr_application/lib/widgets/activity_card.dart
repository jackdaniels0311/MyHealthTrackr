import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/health/activity_goals.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';

const eatenColour = AppColours.accentMeal;
const burnedColour = AppColours.activityBurned;
const stepsColour = AppColours.activitySteps;
const workoutColour = AppColours.activityWorkout;

/// Home's compact summary of today's activity: calories burned, steps
/// and workout time in one row. Tapping it opens the Activity page, which
/// sets burned against eaten.
class ActivityCard extends StatelessWidget {
  const ActivityCard({
    super.key,
    required this.burnedKcal,
    required this.steps,
    required this.workouts,
    required this.onTap,
  });

  final double? burnedKcal;
  final int? steps;
  final List<HealthWorkout> workouts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey('home-activity-card'),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Activity',
                  style: AppTextStyles.title.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(
                AppIcons.chevronRightRounded,
                color: AppColours.textSubtle,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ActivityStatsRow(
            burnedKcal: burnedKcal,
            steps: steps,
            workouts: workouts,
          ),
        ],
      ),
    );
  }
}

/// Workouts, Burned and Steps side by side, each against the user's daily
/// goal, as on Home's Activity card and the Activity page's Today section.
class ActivityStatsRow extends StatefulWidget {
  const ActivityStatsRow({
    super.key,
    required this.burnedKcal,
    required this.steps,
    required this.workouts,
    this.goals,
  });

  final double? burnedKcal;
  final int? steps;
  final List<HealthWorkout> workouts;

  /// Defaults to [ActivityGoalsService.instance].
  final ActivityGoalsService? goals;

  @override
  State<ActivityStatsRow> createState() => _ActivityStatsRowState();
}

class _ActivityStatsRowState extends State<ActivityStatsRow> {
  ActivityGoalsService get _goals =>
      widget.goals ?? ActivityGoalsService.instance;

  @override
  void initState() {
    super.initState();
    _goals.initialize();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _goals,
      builder: (context, _) => _buildRow(_goals.goals),
    );
  }

  Widget _buildRow(ActivityGoals goals) {
    final stepCount = widget.steps ?? 0;
    final burned = widget.burnedKcal ?? 0;
    final workoutMinutes = widget.workouts
        .fold(Duration.zero, (sum, w) => sum + w.duration)
        .inMinutes;
    String number(num value) =>
        CalorieBreakdownCard.formatCalories(value.toDouble());
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _CompactStat(
            key: const ValueKey('activity-stat-workouts'),
            icon: AppIcons.fitnessCenterRounded,
            colour: workoutColour,
            label: 'Workouts',
            value: number(workoutMinutes),
            suffix: ' / ${number(goals.workoutMinutes)} min',
            progress: workoutMinutes / goals.workoutMinutes,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _CompactStat(
            key: const ValueKey('activity-stat-burned'),
            icon: AppIcons.localFireDepartmentRounded,
            colour: burnedColour,
            label: 'Burned',
            value: number(burned),
            suffix: ' / ${number(goals.burnedKcal)} kcal',
            progress: burned / goals.burnedKcal,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _CompactStat(
            key: const ValueKey('activity-stat-steps'),
            icon: AppIcons.directionsWalkRounded,
            colour: stepsColour,
            label: 'Steps',
            value: number(stepCount),
            suffix: ' / ${number(goals.steps)}',
            progress: stepCount / goals.steps,
          ),
        ),
      ],
    );
  }
}

class _CompactStat extends StatelessWidget {
  const _CompactStat({
    super.key,
    required this.icon,
    required this.colour,
    required this.label,
    required this.value,
    this.suffix,
    required this.progress,
  });

  /// Smaller muted text after the value, e.g. " / 10,000".
  final String? suffix;

  final IconData icon;
  final Color colour;
  final String label;
  final String value;
  final double progress;

  /// Laid out like the protein, carbs and fat columns on Home: a tinted
  /// icon tile and label, a large value with a muted suffix, then a bar.
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AppIconTile(icon: icon, colour: colour, size: 26),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 13,
                  letterSpacing: 0,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              text: value,
              children: [
                if (suffix != null)
                  TextSpan(
                    text: suffix,
                    style: AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            style: AppTextStyles.title.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColours.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 10),
        ProgressTrack(fraction: progress, colour: colour, height: 4),
      ],
    );
  }
}

/// Home's card when health sync is off: one line and a way to turn it on,
/// and optionally a way to log a workout by hand instead.
class ActivityConnectCard extends StatelessWidget {
  const ActivityConnectCard({
    super.key,
    required this.platformLabel,
    required this.onTap,
    this.onLogWorkout,
  });

  final String platformLabel;
  final VoidCallback onTap;
  final VoidCallback? onLogWorkout;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey('home-activity-connect'),
      onTap: onTap,
      padding: EdgeInsets.fromLTRB(14, 14, 14, onLogWorkout == null ? 14 : 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildConnectRow(),
          if (onLogWorkout != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 50),
              child: TextButton(
                key: const ValueKey('home-activity-log-workout'),
                onPressed: onLogWorkout,
                style: TextButton.styleFrom(
                  foregroundColor: AppColours.primary,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('Or log a workout yourself'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConnectRow() {
    return Row(
      children: [
        const AppIconTile(
          icon: AppIcons.localFireDepartmentRounded,
          colour: burnedColour,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Connect $platformLabel',
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                'See steps, workouts and calories burned next to what '
                'you\'ve eaten.',
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        const Icon(AppIcons.chevronRightRounded, color: AppColours.textSubtle),
      ],
    );
  }
}

/// A rounded track filled to [fraction].
class ProgressTrack extends StatelessWidget {
  const ProgressTrack({
    super.key,
    required this.fraction,
    required this.colour,
    this.height = 8,
  });

  final double fraction;
  final Color colour;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height / 2);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: AppColours.surfaceTrack,
        borderRadius: radius,
      ),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0.0, 1.0),
        child: Container(
          decoration: BoxDecoration(color: colour, borderRadius: radius),
        ),
      ),
    );
  }
}
