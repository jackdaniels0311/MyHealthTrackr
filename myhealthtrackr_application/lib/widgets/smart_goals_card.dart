import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/smart_goals_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// Smart goals on the Nutrition targets screen: the on/off switch, where the
/// weekly check is up to, and its recent changes.
class SmartGoalsCard extends StatelessWidget {
  const SmartGoalsCard({
    super.key,
    required this.smartGoals,
    required this.onToggle,
    required this.onReset,
    this.busy = false,
  });

  /// How many past checks to list.
  static const int historyShown = 4;

  final SmartGoals smartGoals;
  final ValueChanged<bool> onToggle;
  final VoidCallback onReset;

  /// True while a change is being saved.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final canToggle = !busy && smartGoals.state != SmartGoalsState.needsProfile;
    final history = smartGoals.history.take(historyShown).toList();

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIconTile(
                icon: AppIcons.insightsRounded,
                colour: AppColours.primary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Adjust my target automatically',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColours.primary,
                    ),
                  ),
                )
              else
                Switch(
                  key: const ValueKey('smart-goals-switch'),
                  value: smartGoals.enabled,
                  activeThumbColor: AppColours.onDark,
                  activeTrackColor: AppColours.primary,
                  inactiveThumbColor: AppColours.textSubtle,
                  inactiveTrackColor: AppColours.surfaceTrack,
                  trackOutlineColor: const WidgetStatePropertyAll(
                    AppColours.transparent,
                  ),
                  onChanged: canToggle ? onToggle : null,
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(50, 2, 6, 0),
            child: Text(
              smartGoals.statusText,
              key: const ValueKey('smart-goals-status'),
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 14,
              ),
            ),
          ),
          if (smartGoals.enabled && smartGoals.hasCorrection) ...[
            Padding(
              padding: const EdgeInsets.only(left: 38, top: 4),
              child: TextButton(
                key: const ValueKey('smart-goals-reset'),
                onPressed: busy ? null : onReset,
                style: TextButton.styleFrom(
                  foregroundColor: AppColours.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(
                  'Reset to the standard target',
                  style: AppTextStyles.body.copyWith(
                    color: AppColours.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ],
          if (history.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, indent: 50, color: AppColours.panelBorder),
            const SizedBox(height: 10),
            for (final record in history)
              _HistoryRow(
                key: ValueKey('smart-goals-${record.id}'),
                record: record,
              ),
          ],
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({super.key, required this.record});

  final GoalAdjustmentRecord record;

  static const _months = [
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

  @override
  Widget build(BuildContext context) {
    final date = record.createdAt;
    return Padding(
      padding: const EdgeInsets.fromLTRB(50, 4, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${date.day} ${_months[date.month - 1]}: ${record.title}',
            style: AppTextStyles.body.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            record.detail,
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
