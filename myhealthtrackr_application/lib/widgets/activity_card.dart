import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/widgets/health_workouts_card.dart';

const eatenColour = AppColours.accentMeal;
const burnedColour = AppColours.activityBurned;
const stepsColour = AppColours.activitySteps;
const workoutColour = AppColours.activityWorkout;

/// Daily step goal shown on progress bars.
const int dailyStepGoal = 10000;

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
    final stepCount = steps ?? 0;
    final workoutTime = workouts.fold(
      Duration.zero,
      (sum, w) => sum + w.duration,
    );
    return AppCard(
      key: const ValueKey('home-activity-card'),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 16),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _CompactStat(
                  icon: AppIcons.fitnessCenterRounded,
                  colour: workoutColour,
                  label: 'Workouts',
                  value: workouts.isEmpty
                      ? 'None'
                      : formatWorkoutDuration(workoutTime),
                  muted: workouts.isEmpty,
                ),
              ),
              Expanded(
                child: _CompactStat(
                  icon: AppIcons.localFireDepartmentRounded,
                  colour: burnedColour,
                  label: 'Burned',
                  value:
                      '${CalorieBreakdownCard.formatCalories(burnedKcal ?? 0)} kcal',
                ),
              ),
              Expanded(
                child: _CompactStat(
                  icon: AppIcons.directionsWalkRounded,
                  colour: stepsColour,
                  label: 'Steps',
                  value: CalorieBreakdownCard.formatCalories(
                    stepCount.toDouble(),
                  ),
                  suffix:
                      ' / ${CalorieBreakdownCard.formatCalories(dailyStepGoal.toDouble())}',
                  progress: stepCount / dailyStepGoal,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompactStat extends StatelessWidget {
  const _CompactStat({
    required this.icon,
    required this.colour,
    required this.label,
    required this.value,
    this.suffix,
    this.progress,
    this.muted = false,
  });

  /// Smaller muted text after the value, e.g. " / 10,000".
  final String? suffix;

  final IconData icon;
  final Color colour;
  final String label;
  final String value;
  final double? progress;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: colour),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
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
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: muted ? AppColours.textSubtle : AppColours.textPrimary,
              ),
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 6),
            ProgressTrack(fraction: progress!, colour: colour, height: 4),
          ],
        ],
      ),
    );
  }
}

/// Home's card when health sync is off: one line and a way to turn it on.
class ActivityConnectCard extends StatelessWidget {
  const ActivityConnectCard({
    super.key,
    required this.platformLabel,
    required this.onTap,
  });

  final String platformLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey('home-activity-connect'),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Row(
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
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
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
          const Icon(
            AppIcons.chevronRightRounded,
            color: AppColours.textSubtle,
          ),
        ],
      ),
    );
  }
}

/// Two bars on one scale: calories eaten and active calories burned.
class EatenBurnedBars extends StatelessWidget {
  const EatenBurnedBars({
    super.key,
    required this.eaten,
    required this.burned,
    this.barHeight = 10,
  });

  final double eaten;
  final double? burned;
  final double barHeight;

  @override
  Widget build(BuildContext context) {
    final burnt = burned ?? 0;
    final scale = math.max(math.max(eaten, burnt), 1);
    return Column(
      children: [
        _Bar(
          icon: AppIcons.restaurantMenuRounded,
          label: 'Eaten',
          value: eaten,
          fraction: eaten / scale,
          colour: eatenColour,
          height: barHeight,
        ),
        const SizedBox(height: 12),
        _Bar(
          icon: AppIcons.localFireDepartmentRounded,
          label: 'Burned',
          value: burnt,
          fraction: burnt / scale,
          colour: burnedColour,
          height: barHeight,
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.icon,
    required this.label,
    required this.value,
    required this.fraction,
    required this.colour,
    required this.height,
  });

  final IconData icon;
  final String label;
  final double value;
  final double fraction;
  final Color colour;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label ${value.round()} calories',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: colour),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '${CalorieBreakdownCard.formatCalories(value)} kcal',
                style: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ProgressTrack(fraction: fraction, colour: colour, height: height),
        ],
      ),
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

/// Today's steps against [dailyStepGoal].
class StepsSummary extends StatelessWidget {
  const StepsSummary({super.key, required this.steps});

  final int? steps;

  @override
  Widget build(BuildContext context) {
    final count = steps ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SummaryLabel(icon: AppIcons.directionsWalkRounded, text: 'Steps'),
        const SizedBox(height: 4),
        Text(
          CalorieBreakdownCard.formatCalories(count.toDouble()),
          style: AppTextStyles.body.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 17,
          ),
        ),
        const SizedBox(height: 6),
        ProgressTrack(
          fraction: count / dailyStepGoal,
          colour: stepsColour,
          height: 6,
        ),
        const SizedBox(height: 4),
        Text(
          'of ${CalorieBreakdownCard.formatCalories(dailyStepGoal.toDouble())}',
          style: AppTextStyles.label.copyWith(
            color: AppColours.textSubtle,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

/// How many workouts today and how long they took in total.
class WorkoutsSummary extends StatelessWidget {
  const WorkoutsSummary({super.key, required this.workouts});

  final List<HealthWorkout> workouts;

  @override
  Widget build(BuildContext context) {
    final total = workouts.fold(Duration.zero, (sum, w) => sum + w.duration);
    final latest = workouts.isEmpty ? null : workouts.last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SummaryLabel(icon: AppIcons.fitnessCenterRounded, text: 'Workouts'),
        const SizedBox(height: 4),
        Text(
          workouts.isEmpty ? 'None yet' : formatWorkoutDuration(total),
          style: AppTextStyles.body.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            color: workouts.isEmpty
                ? AppColours.textSubtle
                : AppColours.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          latest == null
              ? 'Logged ones show up here'
              : workouts.length == 1
              ? latest.kind.label
              : '${workouts.length} workouts today',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.label.copyWith(
            color: AppColours.textSubtle,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _SummaryLabel extends StatelessWidget {
  const _SummaryLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppColours.textSubtle),
        const SizedBox(width: 5),
        Text(
          text,
          style: AppTextStyles.label.copyWith(
            color: AppColours.textSubtle,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
