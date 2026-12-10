import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// A compact summary on Profile: weight with a small sparkline and progress
/// to the goal, then which daily goals were hit over the last seven days.
class ProfileProgressCard extends StatelessWidget {
  const ProfileProgressCard({
    super.key,
    required this.entries,
    required this.goal,
    required this.trends,
    required this.activity,
    required this.stepsGoal,
    required this.onOpenWeight,
    required this.onLogWeight,
    required this.onOpenWeek,
    this.fallbackWeightKg,
    this.today,
  });

  /// Oldest first.
  final List<WeightEntryData> entries;
  final UserGoal? goal;

  /// The last seven days of nutrition, or null if it couldn't load.
  final TrendsData? trends;

  /// The last seven days from the health app, or null when sync is off.
  final List<ActivityDay>? activity;
  final int stepsGoal;
  final double? fallbackWeightKg;
  final VoidCallback onOpenWeight;
  final VoidCallback onLogWeight;
  final VoidCallback onOpenWeek;

  /// For tests.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: AppCard.decoration,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            _buildWeight(context),
            const Divider(
              height: 1,
              thickness: 1,
              indent: 16,
              endIndent: 16,
              color: AppColours.panelBorder,
            ),
            _buildWeek(context),
          ],
        ),
      ),
    );
  }

  Widget _buildWeight(BuildContext context) {
    final latest = entries.isEmpty ? null : entries.last;
    final current = latest?.weightKg ?? fallbackWeightKg;
    final goal = this.goal;

    String? changeLabel;
    if (entries.length >= 2) {
      final change = entries.last.weightKg - entries.first.weightKg;
      final sign = change > 0.05
          ? '+'
          : change < -0.05
          ? '−'
          : '';
      changeLabel =
          '$sign${_kg(change.abs())} kg since ${_shortDate(entries.first.recordedAt)}';
    } else if (latest != null) {
      changeLabel = 'Logged ${_shortDate(latest.recordedAt)}';
    }

    double? goalFraction;
    if (goal != null && current != null) {
      final total = goal.goalStartWeightKg - goal.goalWeightKg;
      if (total.abs() >= 0.1) {
        goalFraction = ((goal.goalStartWeightKg - current) / total).clamp(
          0.0,
          1.0,
        );
      } else {
        goalFraction = 1;
      }
    }

    return InkWell(
      key: const ValueKey('open-weight-history'),
      onTap: onOpenWeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AppIconTile(
                  icon: AppIcons.monitorWeightOutlined,
                  colour: AppColours.accentHydration,
                  size: 30,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Weight',
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('log-weight'),
                  onPressed: onLogWeight,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColours.primary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(AppIcons.addRounded, size: 18),
                  label: Text(
                    'Log',
                    style: AppTextStyles.label.copyWith(
                      color: AppColours.primary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                    ),
                  ),
                ),
                const Icon(
                  AppIcons.chevronRightRounded,
                  color: AppColours.textSubtle,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        current == null
                            ? 'No weight yet'
                            : '${_kg(current)} kg',
                        style: AppTextStyles.title.copyWith(
                          fontSize: current == null ? 18 : 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (changeLabel != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          changeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.label.copyWith(
                            color: AppColours.textSubtle,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (entries.length >= 2)
                  SizedBox(
                    width: 110,
                    height: 40,
                    child: _Sparkline(entries: entries),
                  ),
              ],
            ),
            if (goal != null && goalFraction != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Spacer(),
                  Text(
                    '${(goalFraction * 100).round()}% of the way',
                    style: AppTextStyles.label.copyWith(
                      color: AppColours.primary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: goalFraction,
                  minHeight: 6,
                  backgroundColor: AppColours.surfaceTrack,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColours.primary,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    'Start ${_kg(goal.goalStartWeightKg)} kg',
                    style: AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Goal ${_kg(goal.goalWeightKg)} kg',
                    style: AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWeek(BuildContext context) {
    final end = dateOnly(today ?? DateTime.now());
    final days = [
      for (var i = 6; i >= 0; i--) DateTime(end.year, end.month, end.day - i),
    ];

    final trendByDay = {
      for (final day in trends?.days ?? const <TrendDayData>[])
        dateOnly(day.date): day,
    };
    final activityByDay = {
      for (final day in activity ?? const <ActivityDay>[])
        dateOnly(day.date): day,
    };

    List<bool> hits(bool Function(TrendDayData day) test) => [
      for (final day in days) trendByDay[day] != null && test(trendByDay[day]!),
    ];

    final rows = <Widget>[
      if (trends != null) ...[
        _WeekRow(
          icon: AppIcons.restaurantMenuRounded,
          colour: AppColours.accentMeal,
          label: 'Calories',
          hits: hits((day) => day.calorieGoalHit),
        ),
        _WeekRow(
          icon: AppIcons.kebabDiningRounded,
          colour: AppColours.accentProtein,
          label: 'Protein',
          hits: hits((day) => day.proteinGoalHit),
        ),
        _WeekRow(
          icon: AppIcons.waterDropRounded,
          colour: AppColours.accentHydration,
          label: 'Water',
          hits: hits((day) => day.waterGoalHit),
        ),
      ],
      if (activity != null)
        _WeekRow(
          icon: AppIcons.directionsWalkRounded,
          colour: AppColours.activitySteps,
          label: 'Steps',
          hits: [
            for (final day in days)
              (activityByDay[day]?.steps ?? 0) >= stepsGoal,
          ],
        ),
    ];

    return InkWell(
      key: const ValueKey('open-week-progress'),
      onTap: onOpenWeek,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Last 7 days',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final day in days)
                  SizedBox(
                    width: _WeekRow.dotSlot,
                    child: Text(
                      _weekdayLetter(day),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.label.copyWith(
                        color: day == end
                            ? AppColours.textPrimary
                            : AppColours.textSubtle,
                        fontSize: 11,
                        fontWeight: day == end
                            ? FontWeight.w800
                            : FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                const SizedBox(width: _WeekRow.countWidth + 24),
              ],
            ),
            const SizedBox(height: 4),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  "Couldn't load this week. Pull down to try again.",
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    letterSpacing: 0,
                  ),
                ),
              )
            else
              ...rows,
          ],
        ),
      ),
    );
  }

  static String _weekdayLetter(DateTime day) =>
      const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][day.weekday - 1];

  static String _kg(double value) =>
      UserGoal.formatWeight(double.parse(value.toStringAsFixed(1)));

  static String _shortDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day} ${months[date.month - 1]}';
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.icon,
    required this.colour,
    required this.label,
    required this.hits,
  });

  static const double dotSlot = 22;
  static const double countWidth = 28;

  final IconData icon;
  final Color colour;
  final String label;
  final List<bool> hits;

  @override
  Widget build(BuildContext context) {
    final count = hits.where((hit) => hit).length;
    return Semantics(
      label: '$label goal hit on $count of the last 7 days',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            AppIconTile(icon: icon, colour: colour, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textHigh,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                ),
              ),
            ),
            for (final hit in hits)
              SizedBox(
                width: dotSlot,
                child: Center(
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: hit ? colour : AppColours.surfaceTrack,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            SizedBox(
              width: countWidth,
              child: Text(
                '$count/7',
                textAlign: TextAlign.right,
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                ),
              ),
            ),
            const SizedBox(width: 24),
          ],
        ),
      ),
    );
  }
}

class _Sparkline extends StatelessWidget {
  const _Sparkline({required this.entries});

  final List<WeightEntryData> entries;

  @override
  Widget build(BuildContext context) {
    final recent = entries.length > 30
        ? entries.sublist(entries.length - 30)
        : entries;
    final values = [for (final entry in recent) entry.weightKg];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    final pad = math.max((high - low) * 0.15, 0.5);

    return IgnorePointer(
      child: LineChart(
        LineChartData(
          minY: low - pad,
          maxY: high + pad,
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (var i = 0; i < values.length; i++)
                  FlSpot(i.toDouble(), values[i]),
              ],
              isCurved: true,
              curveSmoothness: 0.25,
              color: AppColours.accentHydration,
              barWidth: 2.5,
              dotData: FlDotData(
                show: true,
                checkToShowDot: (spot, bar) => spot.x == bar.spots.last.x,
                getDotPainter: (spot, percent, bar, index) =>
                    FlDotCirclePainter(
                      radius: 3,
                      color: AppColours.accentHydration,
                      strokeWidth: 0,
                    ),
              ),
              belowBarData: BarAreaData(
                show: true,
                color: AppColours.accentHydration.withValues(alpha: 0.12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
