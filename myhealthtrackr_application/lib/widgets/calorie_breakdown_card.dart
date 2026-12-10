import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

class CalorieBreakdownCard extends StatelessWidget {
  const CalorieBreakdownCard({
    required this.title,
    required this.caloriesConsumed,
    required this.calorieGoal,
    required this.segments,
    required this.stats,
    this.helperText,
    super.key,
  });

  final String title;
  final double caloriesConsumed;
  final double? calorieGoal;
  final List<CalorieBreakdownSegment> segments;
  final List<CalorieBreakdownStat> stats;
  final String? helperText;

  static const Color _mutedText = AppColours.textSubtle;

  @override
  Widget build(BuildContext context) {
    final goal = calorieGoal;
    final double barDenominator = goal == null
        ? caloriesConsumed
        : math.max(goal, caloriesConsumed).toDouble();
    final double? left = goal == null ? null : goal - caloriesConsumed;
    final bool isOver = left != null && left < 0;

    final String heroValue = left == null
        ? formatCalories(caloriesConsumed)
        : formatCalories(left.abs());
    final String heroUnit = left == null
        ? 'kcal eaten'
        : isOver
        ? 'kcal over'
        : 'kcal left';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColours.panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.label.copyWith(
              color: _mutedText,
              fontSize: 14,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: heroValue,
                      style: AppTextStyles.headline.copyWith(
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        height: 1.05,
                        letterSpacing: -0.6,
                        color: isOver
                            ? AppColours.accentAlert
                            : AppColours.textPrimary,
                      ),
                    ),
                    TextSpan(
                      text: ' $heroUnit',
                      style: AppTextStyles.body.copyWith(
                        color: _mutedText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (goal != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${formatCalories(caloriesConsumed)} of ${formatCalories(goal)} eaten',
                    style: AppTextStyles.bodyMuted.copyWith(
                      color: _mutedText,
                      fontSize: 14,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _SegmentedBar(
            segments: [
              for (final segment in segments)
                _CardBarSegment(
                  value: barDenominator <= 0
                      ? 0
                      : segment.calories / barDenominator,
                  colour: segment.colour,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final segment in segments)
                _LegendItem(
                  label: segment.label,
                  value: formatCalories(segment.calories),
                  colour: segment.colour,
                ),
            ],
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppColours.panelBorder),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final stat in stats)
                  Expanded(
                    child: _SnapshotStat(label: stat.label, value: stat.value),
                  ),
              ],
            ),
          ],
          if (helperText != null) ...[
            const SizedBox(height: 14),
            Text(
              helperText!,
              style: AppTextStyles.bodyMuted.copyWith(
                color: _mutedText,
                fontSize: 14,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Whole calories with a thousands separator, e.g. 1,186.
  static String formatCalories(double value) {
    final digits = value.round().abs().toString();
    final buffer = StringBuffer(value.round() < 0 ? '-' : '');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}

class CalorieBreakdownSegment {
  const CalorieBreakdownSegment({
    required this.label,
    required this.calories,
    required this.colour,
  });

  final String label;
  final double calories;
  final Color colour;
}

class CalorieBreakdownStat {
  const CalorieBreakdownStat({required this.label, required this.value});

  final String label;
  final String value;
}

class _CardBarSegment {
  const _CardBarSegment({required this.value, required this.colour});

  final double value;
  final Color colour;
}

class _SegmentedBar extends StatelessWidget {
  const _SegmentedBar({required this.segments});

  final List<_CardBarSegment> segments;

  @override
  Widget build(BuildContext context) {
    final visibleSegments = segments
        .where((segment) => segment.value > 0)
        .toList(growable: false);
    final used = visibleSegments.fold<double>(
      0,
      (sum, segment) => sum + segment.value,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 8,
        child: Stack(
          children: [
            Container(color: AppColours.surfaceTrack),
            if (visibleSegments.isNotEmpty)
              Row(
                children: [
                  for (final segment in visibleSegments)
                    Flexible(
                      flex: math.max(1, (segment.value * 1000).round()),
                      child: Container(color: segment.colour),
                    ),
                  if (used < 1)
                    Flexible(
                      flex: math.max(
                        1,
                        ((1 - used).clamp(0.0, 1.0) * 1000).round(),
                      ),
                      child: Container(color: AppColours.transparent),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _SnapshotStat extends StatelessWidget {
  const _SnapshotStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyles.label.copyWith(
            color: AppColours.textSubtle,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _formattedValue,
          style: AppTextStyles.body.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ],
    );
  }

  String get _formattedValue {
    if (label != 'Remaining') {
      return value;
    }

    final match = RegExp(r'^(-?\d+(?:\.\d+)?)(.*)$').firstMatch(value.trim());
    if (match == null) {
      return value;
    }

    final numericValue = double.tryParse(match.group(1) ?? '');
    if (numericValue == null) {
      return value;
    }

    final suffix = match.group(2) ?? '';
    return '${numericValue.round()}$suffix';
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.label,
    required this.value,
    required this.colour,
  });

  final String label;
  final String value;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        // One flexible text so a long label wraps on narrow screens or at
        // large text sizes instead of overflowing the card.
        Flexible(
          child: Text(
            '$label $value',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}
