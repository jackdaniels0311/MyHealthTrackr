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
    // One equal slot each, so all five always fit across the screen.
    return Row(
      children: [
        for (final range in TrendRange.values) ...[
          Expanded(child: _buildChip(range)),
          if (range != TrendRange.values.last) const SizedBox(width: 6),
        ],
      ],
    );
  }

  Widget _buildChip(TrendRange range) {
    final isSelected = range == selected;
    final radius = BorderRadius.circular(AppRadii.chip);
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? AppColours.primary : AppColours.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: isSelected ? AppColours.primary : AppColours.panelBorder,
          ),
        ),
        child: InkWell(
          key: ValueKey('$keyPrefix-${range.name}'),
          borderRadius: radius,
          onTap: () => onChanged(range),
          child: SizedBox(
            height: 40,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    range.label,
                    maxLines: 1,
                    style: AppTextStyles.label.copyWith(
                      fontSize: 14,
                      fontWeight: isSelected ? FontWeight.w700 : null,
                      color: isSelected
                          ? AppColours.onPrimary
                          : AppColours.textMuted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
