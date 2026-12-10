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
    final double ringTotal = goal == null || goal <= 0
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

    final ring = _CalorieRing(
      size: 132,
      fractions: [
        for (final segment in segments)
          (ringTotal <= 0 ? 0.0 : segment.calories / ringTotal, segment.colour),
      ],
      value: heroValue,
      unit: heroUnit,
      isOver: isOver,
    );

    final mealList = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, segment) in segments.indexed) ...[
          if (index > 0) const SizedBox(height: 10),
          _MealLine(
            label: segment.label,
            value: formatCalories(segment.calories),
            colour: segment.colour,
          ),
        ],
        if (goal != null) ...[
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColours.panelBorder),
          const SizedBox(height: 10),
          _MealLine(
            label: 'Eaten',
            value:
                '${formatCalories(caloriesConsumed)} / ${formatCalories(goal)}',
            emphasise: true,
          ),
        ],
      ],
    );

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
            style: AppTextStyles.title.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              // Side by side on phones; stacked when the card is very
              // narrow or the text is very large.
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final stack = constraints.maxWidth < 300 || textScale > 1.3;
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: ring),
                    const SizedBox(height: 16),
                    mealList,
                  ],
                );
              }
              return Row(
                children: [
                  ring,
                  const SizedBox(width: 22),
                  Expanded(child: mealList),
                ],
              );
            },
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

/// A ring split into one coloured arc per meal, with the headline number in
/// the middle.
class _CalorieRing extends StatelessWidget {
  const _CalorieRing({
    required this.size,
    required this.fractions,
    required this.value,
    required this.unit,
    required this.isOver,
  });

  final double size;
  final List<(double, Color)> fractions;
  final String value;
  final String unit;
  final bool isOver;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(fractions: fractions, stroke: 11),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value,
                    style: AppTextStyles.headline.copyWith(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                      letterSpacing: -0.4,
                      color: isOver
                          ? AppColours.accentAlert
                          : AppColours.textPrimary,
                    ),
                  ),
                  Text(
                    unit,
                    style: AppTextStyles.label.copyWith(
                      color: _mutedText,
                      fontSize: 12,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const Color _mutedText = AppColours.textSubtle;
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.fractions, required this.stroke});

  final List<(double, Color)> fractions;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = AppColours.surfaceTrack;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);

    final visible = fractions.where((f) => f.$1 > 0).toList();
    if (visible.isEmpty) return;

    // A small gap between meals so each arc reads on its own.
    const gap = 0.05;
    final useGaps = visible.length > 1;
    var start = -math.pi / 2;
    for (final (fraction, colour) in visible) {
      final sweep = fraction.clamp(0.0, 1.0) * math.pi * 2;
      final drawn = useGaps ? math.max(0.0, sweep - gap) : sweep;
      if (drawn > 0) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt
          ..color = colour;
        canvas.drawArc(rect, start, drawn, false, paint);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.stroke != stroke || old.fractions != fractions;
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

/// One label and kcal value line next to the ring.
class _MealLine extends StatelessWidget {
  const _MealLine({
    required this.label,
    required this.value,
    this.colour,
    this.emphasise = false,
  });

  final String label;
  final String value;
  final Color? colour;
  final bool emphasise;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          if (colour != null) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // The value may take up to 60% of the line, then shrinks to fit.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: AppTextStyles.body.copyWith(
                  fontSize: 14,
                  fontWeight: emphasise ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
