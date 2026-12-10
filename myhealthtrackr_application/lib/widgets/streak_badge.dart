import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/streak_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// The flame is orange once something is logged today, and grey while the
/// streak is waiting for today's first log.
Color _flameColour(StreakData streak) =>
    streak.loggedToday ? AppColours.primary : AppColours.textSubtle;

String _daysLabel(int days) => days == 1 ? '1 day' : '$days days';

String _semanticsLabel(StreakData streak) {
  final base = '${_daysLabel(streak.currentDays)} logging streak';
  if (streak.isAtRisk) return '$base, log something today to keep it';
  return base;
}

/// The round-ended flame and day count shown beside the bell on Home.
/// Sized to sit level with the bell and profile picture.
class StreakChip extends StatelessWidget {
  const StreakChip({super.key, required this.userId, this.height = 44});

  final int? userId;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StreakData?>(
      valueListenable: StreakStore.instance,
      builder: (context, _, _) {
        final streak = StreakStore.instance.valueFor(userId);
        if (streak == null) return const SizedBox.shrink();
        return Semantics(
          button: true,
          label: _semanticsLabel(streak),
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('home-streak'),
            behavior: HitTestBehavior.opaque,
            onTap: () => showStreakSheet(context, streak),
            child: Container(
              height: height,
              padding: const EdgeInsets.only(left: 10, right: 14),
              decoration: BoxDecoration(
                color: AppColours.secondary,
                borderRadius: BorderRadius.circular(height / 2),
                border: Border.all(color: AppColours.panelBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.localFireDepartmentRounded,
                    color: _flameColour(streak),
                    size: height * 0.5,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${streak.currentDays}',
                    style: AppTextStyles.title.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The streak in the Profile header: a flame and the count over "day
/// streak", on the right of the name.
class ProfileStreakBadge extends StatelessWidget {
  const ProfileStreakBadge({super.key, required this.userId});

  final int? userId;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StreakData?>(
      valueListenable: StreakStore.instance,
      builder: (context, _, _) {
        final streak = StreakStore.instance.valueFor(userId);
        if (streak == null) return const SizedBox.shrink();
        return Semantics(
          button: true,
          label: _semanticsLabel(streak),
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('profile-streak'),
            behavior: HitTestBehavior.opaque,
            onTap: () => showStreakSheet(context, streak),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
              decoration: BoxDecoration(
                color: AppColours.background.withValues(alpha: 0.48),
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        AppIcons.localFireDepartmentRounded,
                        color: _flameColour(streak),
                        size: 20,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        '${streak.currentDays}',
                        style: AppTextStyles.title.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'day streak',
                    style: AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 11,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Explains the streak: current and best run, and what keeps it going.
Future<void> showStreakSheet(BuildContext context, StreakData streak) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    builder: (context) => StreakSheet(streak: streak),
  );
}

class StreakSheet extends StatelessWidget {
  const StreakSheet({super.key, required this.streak});

  final StreakData streak;

  String get _message {
    if (streak.loggedToday) {
      return "You've logged today. Come back tomorrow to keep it going.";
    }
    if (streak.currentDays > 0) {
      return 'Log a meal, a drink or your weight today to keep your streak.';
    }
    return 'Log a meal, a drink or your weight to start a streak.';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  AppIcons.localFireDepartmentRounded,
                  color: _flameColour(streak),
                  size: 32,
                ),
                const SizedBox(width: 8),
                Text(
                  '${_daysLabel(streak.currentDays)} in a row',
                  style: AppTextStyles.title.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _message,
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: AppColours.background.withValues(alpha: 0.48),
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
              child: Row(
                children: [
                  Text(
                    'Longest streak',
                    style: AppTextStyles.body.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 15,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _daysLabel(streak.longestDays),
                    style: AppTextStyles.title.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
