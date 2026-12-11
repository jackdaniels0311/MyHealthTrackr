import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// A day's workouts from Apple Health or Health Connect and logged by
/// hand, one row each.
class HealthWorkoutsCard extends StatelessWidget {
  const HealthWorkoutsCard({super.key, required this.workouts, this.onEdit});

  final List<HealthWorkout> workouts;

  /// Called when a workout logged by hand is tapped. Health app workouts
  /// can't be changed here.
  final ValueChanged<HealthWorkout>? onEdit;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: AppCard.decoration,
      child: Column(
        children: [
          for (final (index, workout) in workouts.indexed) ...[
            if (index > 0)
              const Divider(
                height: 1,
                indent: 64,
                color: AppColours.panelBorder,
              ),
            _WorkoutRow(
              workout: workout,
              onTap: workout.manual && onEdit != null
                  ? () => onEdit!(workout)
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _WorkoutRow extends StatelessWidget {
  const _WorkoutRow({required this.workout, this.onTap});

  final HealthWorkout workout;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = _buildRow(context);
    if (onTap == null) return row;
    return InkWell(
      key: ValueKey('workout-row-${workout.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: row,
    );
  }

  Widget _buildRow(BuildContext context) {
    final kcal = workout.kcal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      child: Row(
        children: [
          AppIconTile(
            icon: workoutIcon(workout.kind),
            colour: AppColours.activityWorkout,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  workout.kind.label,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  describeWorkout(workout, context),
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (kcal != null) ...[
            const SizedBox(width: 12),
            Text(
              '${kcal.round()} kcal',
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

IconData workoutIcon(WorkoutKind kind) => switch (kind) {
  WorkoutKind.running => AppIcons.directionsRunRounded,
  WorkoutKind.walking => AppIcons.directionsWalkRounded,
  WorkoutKind.hiking => AppIcons.hikingRounded,
  WorkoutKind.cycling => AppIcons.directionsBikeRounded,
  WorkoutKind.swimming => AppIcons.poolRounded,
  WorkoutKind.yoga || WorkoutKind.pilates => AppIcons.selfImprovementRounded,
  WorkoutKind.rowing => AppIcons.rowingRounded,
  WorkoutKind.dance => AppIcons.nightlifeRounded,
  WorkoutKind.sport => AppIcons.sportsSoccerRounded,
  WorkoutKind.hiit => AppIcons.sportsGymnasticsRounded,
  WorkoutKind.strength ||
  WorkoutKind.elliptical ||
  WorkoutKind.other => AppIcons.fitnessCenterRounded,
};

/// E.g. "7:05 AM · 42 min · 5.2 km", or "6:00 PM · 45 min · Logged by
/// you" for one logged by hand.
String describeWorkout(HealthWorkout workout, BuildContext context) {
  final parts = <String>[
    TimeOfDay.fromDateTime(workout.start.toLocal()).format(context),
    formatWorkoutDuration(workout.duration),
    if (workout.distanceMetres case final metres?)
      metres >= 1000
          ? '${(metres / 1000).toStringAsFixed(1)} km'
          : '${metres.round()} m',
    if (workout.manual) 'Logged by you',
  ];
  return parts.join(' · ');
}

/// E.g. "42 min" or "1 h 5 min".
String formatWorkoutDuration(Duration duration) {
  final minutes = duration.inMinutes;
  if (minutes < 60) return '${minutes < 1 ? 1 : minutes} min';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours h' : '$hours h $rest min';
}
