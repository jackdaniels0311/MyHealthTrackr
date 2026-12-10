import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// Chips for 7 days, Month, 3 months, 6 months and Year, shared by the
/// Trends and Activity pages.
class TrendRangeSelector extends StatelessWidget {
  const TrendRangeSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.keyPrefix = 'trend-range',
  });

  /// Chips are keyed `prefix-range` for tests, e.g. `trend-range-week`.
  final String keyPrefix;

  final TrendRange selected;
  final ValueChanged<TrendRange> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final range in TrendRange.values) ...[
            ChoiceChip(
              key: ValueKey('$keyPrefix-${range.name}'),
              label: Text(range.label),
              selected: range == selected,
              onSelected: (_) => onChanged(range),
              showCheckmark: false,
              backgroundColor: AppColours.transparent,
              selectedColor: AppColours.surfaceRaised,
              side: BorderSide(
                color: range == selected
                    ? AppColours.surfaceRaised
                    : AppColours.panelBorder,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.chip),
              ),
              labelStyle: AppTextStyles.label.copyWith(
                fontSize: 14,
                color: range == selected
                    ? AppColours.onDark
                    : AppColours.textMuted,
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}
