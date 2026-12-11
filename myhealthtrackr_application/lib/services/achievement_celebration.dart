import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/achievements_page.dart';
import 'package:myhealthtrackr/services/achievement_service.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/widgets/achievement_badge.dart';

/// Refreshes the badges and, when any were earned since the app last
/// showed them, celebrates them once and marks them seen.
class AchievementCelebration {
  AchievementCelebration._();

  static bool _showing = false;

  /// Never throws: badges are extra, so a failed load is ignored and the
  /// last known badges stay in [AchievementsStore].
  static Future<void> refresh(
    BuildContext context,
    AuthController authController, {
    AchievementService service = const AchievementService(),
  }) async {
    final AchievementsData data;
    try {
      data = await authController.withAuthenticatedSession(
        (session) => service.fetchAchievements(session: session),
      );
    } catch (_) {
      return;
    }
    final fresh = data.newlyEarned;
    if (fresh.isEmpty || _showing || !context.mounted) return;

    _showing = true;
    try {
      // Most recent first, so the badge just earned leads.
      fresh.sort((a, b) {
        final byDay = (b.earnedOn ?? DateTime(0)).compareTo(
          a.earnedOn ?? DateTime(0),
        );
        return byDay != 0
            ? byDay
            : data.achievements
                  .indexOf(b)
                  .compareTo(data.achievements.indexOf(a));
      });
      await showNewAchievementsSheet(
        context,
        fresh,
        onSeeAll: () {
          if (!context.mounted) return;
          Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const AchievementsPage()),
          );
        },
      );
      try {
        await authController.withAuthenticatedSession(
          (session) => service.markSeen(session: session),
        );
      } catch (_) {}
    } finally {
      _showing = false;
    }
  }
}
