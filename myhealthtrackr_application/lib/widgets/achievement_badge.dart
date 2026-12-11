import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/achievement_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

/// The icon on each badge, by its key.
IconData achievementIcon(Achievement achievement) {
  final key = achievement.key;
  if (key.startsWith('streak_')) return AppIcons.localFireDepartmentRounded;
  if (key == 'first_log') return AppIcons.editNoteRounded;
  if (key.startsWith('days_logged_')) return AppIcons.calendarMonthRounded;
  if (key.startsWith('calorie_goal_')) return AppIcons.trackChangesRounded;
  if (key.startsWith('protein_goal_')) return AppIcons.eggAltRounded;
  if (key.startsWith('water_goal_')) return AppIcons.waterDropRounded;
  if (key == 'first_weigh_in') return AppIcons.monitorWeightOutlined;
  if (key == 'weight_halfway') return AppIcons.trendingFlatRounded;
  if (key == 'weight_goal') return AppIcons.emojiEventsRounded;
  return AppIcons.militaryTechRounded;
}

const _months = [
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

/// "5 Dec 2026".
String formatEarnedOn(DateTime day) =>
    '${day.day} ${_months[day.month - 1]} ${day.year}';

/// A round badge: solid orange with a white icon once earned, otherwise a
/// dark disc with an orange ring showing how far along it is.
class AchievementMedal extends StatelessWidget {
  const AchievementMedal({
    super.key,
    required this.achievement,
    this.size = 56,
    this.selected = false,
  });

  final Achievement achievement;
  final double size;

  /// Outlined, for badges picked for the profile.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final earned = achievement.earned;
    final icon = achievementIcon(achievement);
    final ring = size * 0.06;

    final Widget disc;
    if (earned) {
      disc = Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF07A45), AppColours.primary],
          ),
        ),
        child: Icon(icon, color: AppColours.onDark, size: size * 0.5),
      );
    } else {
      disc = SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: size,
              height: size,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColours.surfaceTrack,
              ),
            ),
            if (achievement.fraction > 0)
              SizedBox(
                width: size - ring,
                height: size - ring,
                child: CircularProgressIndicator(
                  value: achievement.fraction,
                  strokeWidth: ring,
                  strokeCap: StrokeCap.round,
                  color: AppColours.primary,
                  backgroundColor: AppColours.transparent,
                ),
              ),
            Icon(
              icon,
              color: AppColours.textSubtle.withValues(
                alpha: achievement.available ? 0.9 : 0.45,
              ),
              size: size * 0.46,
            ),
          ],
        ),
      );
    }

    if (!selected) return disc;
    return Container(
      padding: EdgeInsets.all(size * 0.05),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColours.textPrimary, width: 2),
      ),
      child: disc,
    );
  }
}

/// A medal with its title and either the earned date or progress below.
class AchievementTile extends StatelessWidget {
  const AchievementTile({
    super.key,
    required this.achievement,
    required this.onTap,
    this.selectedPosition,
    this.dimmed = false,
  });

  final Achievement achievement;
  final VoidCallback? onTap;

  /// 1 to 3 when picked for the profile while choosing.
  final int? selectedPosition;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    final detail = a.earned
        ? (a.earnedOn == null ? 'Earned' : formatEarnedOn(a.earnedOn!))
        : a.available
        ? a.progressLabel
        : 'Set a weight goal';
    return Semantics(
      button: onTap != null,
      label:
          '${a.title}, ${a.earned ? 'earned' : 'locked'}, $detail'
          '${selectedPosition != null ? ', picked $selectedPosition of 3' : ''}',
      excludeSemantics: true,
      child: Opacity(
        opacity: dimmed ? 0.4 : 1,
        child: InkWell(
          key: ValueKey('achievement-${a.key}'),
          borderRadius: BorderRadius.circular(AppRadii.inner),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AchievementMedal(
                      achievement: a,
                      selected: selectedPosition != null,
                    ),
                    if (selectedPosition != null)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: _PositionDot(position: selectedPosition!),
                      )
                    else if (a.isNew)
                      const Positioned(right: -2, top: -2, child: _NewDot()),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  a.title,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    color: a.earned
                        ? AppColours.textPrimary
                        : AppColours.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    fontSize: 11,
                    letterSpacing: 0,
                    color: AppColours.textSubtle,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NewDot extends StatelessWidget {
  const _NewDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: AppColours.textPrimary,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'NEW',
        style: AppTextStyles.label.copyWith(
          color: AppColours.background,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _PositionDot extends StatelessWidget {
  const _PositionDot({required this.position});

  final int position;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AppColours.textPrimary,
        shape: BoxShape.circle,
      ),
      child: Text(
        '$position',
        style: AppTextStyles.label.copyWith(
          color: AppColours.background,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// The Profile's achievements card: the three badges on show, or the next
/// three to earn while none are earned, and the overall count.
class ProfileAchievementsCard extends StatelessWidget {
  const ProfileAchievementsCard({
    super.key,
    required this.userId,
    required this.onOpen,
    required this.onChoose,
  });

  final int? userId;
  final VoidCallback onOpen;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AchievementsData?>(
      valueListenable: AchievementsStore.instance,
      builder: (context, _, _) {
        final data = AchievementsStore.instance.valueFor(userId);
        return AppCard(
          key: const ValueKey('profile-achievements'),
          onTap: onOpen,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: data == null ? _loading() : _content(context, data),
        );
      },
    );
  }

  Widget _loading() => const SizedBox(
    height: 132,
    child: Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: AppColours.primary,
        ),
      ),
    ),
  );

  Widget _content(BuildContext context, AchievementsData data) {
    final featured = data.featured;
    final showingNext = featured.isEmpty;
    final shown = showingNext ? nextToEarn(data, 3) : featured;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < AchievementsData.maxFeatured; i++)
              Expanded(
                child: i < shown.length
                    ? AchievementTile(achievement: shown[i], onTap: onOpen)
                    : _EmptySlot(onTap: onChoose),
              ),
          ],
        ),
        const SizedBox(height: 6),
        const Divider(height: 1, color: AppColours.panelBorder),
        const SizedBox(height: 8),
        Row(
          children: [
            const SizedBox(width: 6),
            const Icon(
              AppIcons.emojiEventsRounded,
              color: AppColours.primary,
              size: 18,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                showingNext
                    ? 'Up next · ${data.earnedCount} of ${data.totalCount} earned'
                    : '${data.earnedCount} of ${data.totalCount} badges earned',
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                  fontSize: 13,
                ),
              ),
            ),
            if (data.earnedCount > 0)
              TextButton(
                key: const ValueKey('profile-achievements-choose'),
                onPressed: onChoose,
                style: TextButton.styleFrom(
                  foregroundColor: AppColours.primary,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Choose top 3'),
              ),
          ],
        ),
      ],
    );
  }
}

/// The badges closest to being earned, for when none are earned yet.
List<Achievement> nextToEarn(AchievementsData data, int count) {
  final locked =
      data.achievements.where((a) => !a.earned && a.available).toList()
        ..sort((a, b) => b.fraction.compareTo(a.fraction));
  return locked.take(count).toList();
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.inner),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColours.borderLight, width: 1.5),
              ),
              child: const Icon(
                AppIcons.addRounded,
                color: AppColours.textSubtle,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Pick a badge',
              style: AppTextStyles.body.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColours.textSubtle,
              ),
            ),
            const SizedBox(height: 15),
          ],
        ),
      ),
    );
  }
}

/// One badge in full: what it's for, and when it was earned or how far
/// along it is. Earned badges can be added to or taken off the profile.
Future<void> showAchievementSheet(
  BuildContext context,
  Achievement achievement, {
  bool? onProfile,
  VoidCallback? onToggleProfile,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => AchievementSheet(
      achievement: achievement,
      onProfile: onProfile,
      onToggleProfile: onToggleProfile,
    ),
  );
}

class AchievementSheet extends StatelessWidget {
  const AchievementSheet({
    super.key,
    required this.achievement,
    this.onProfile,
    this.onToggleProfile,
  });

  final Achievement achievement;
  final bool? onProfile;
  final VoidCallback? onToggleProfile;

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AchievementMedal(achievement: a, size: 96),
            const SizedBox(height: 14),
            Text(
              a.title,
              textAlign: TextAlign.center,
              style: AppTextStyles.title.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              a.description,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: AppColours.background.withValues(alpha: 0.48),
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
              child: a.earned
                  ? Row(
                      children: [
                        Text(
                          'Earned',
                          style: AppTextStyles.body.copyWith(
                            color: AppColours.textSubtle,
                            fontSize: 15,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          a.earnedOn == null
                              ? 'Yes'
                              : formatEarnedOn(a.earnedOn!),
                          style: AppTextStyles.title.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    )
                  : !a.available
                  ? Text(
                      'Set a weight goal in Profile to start on this badge.',
                      style: AppTextStyles.body.copyWith(
                        color: AppColours.textSubtle,
                        fontSize: 15,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Progress',
                              style: AppTextStyles.body.copyWith(
                                color: AppColours.textSubtle,
                                fontSize: 15,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              a.progressLabel,
                              style: AppTextStyles.title.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: a.fraction,
                            minHeight: 8,
                            color: AppColours.primary,
                            backgroundColor: AppColours.surfaceTrack,
                          ),
                        ),
                      ],
                    ),
            ),
            if (a.earned && onToggleProfile != null && onProfile != null) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: onProfile!
                    ? OutlinedButton(
                        key: const ValueKey('achievement-toggle-profile'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          onToggleProfile!();
                        },
                        child: const Text('Remove from profile'),
                      )
                    : FilledButton(
                        key: const ValueKey('achievement-toggle-profile'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          onToggleProfile!();
                        },
                        child: const Text('Show on profile'),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Celebrates badges earned since the app last showed them.
Future<void> showNewAchievementsSheet(
  BuildContext context,
  List<Achievement> achievements, {
  VoidCallback? onSeeAll,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) =>
        NewAchievementsSheet(achievements: achievements, onSeeAll: onSeeAll),
  );
}

class NewAchievementsSheet extends StatelessWidget {
  const NewAchievementsSheet({
    super.key,
    required this.achievements,
    this.onSeeAll,
  });

  /// How many medals fit before "and N more".
  static const int maxShown = 6;

  final List<Achievement> achievements;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final single = achievements.length == 1;
    final shown = achievements.take(maxShown).toList();
    final more = achievements.length - shown.length;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              single ? 'New badge' : '${achievements.length} new badges',
              style: AppTextStyles.label.copyWith(
                color: AppColours.primary,
                fontWeight: FontWeight.w800,
                fontSize: 13,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 14),
            if (single) ...[
              AchievementMedal(achievement: achievements.first, size: 104),
              const SizedBox(height: 14),
              Text(
                achievements.first.title,
                textAlign: TextAlign.center,
                style: AppTextStyles.title.copyWith(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                achievements.first.description,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 15,
                ),
              ),
            ] else ...[
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final a in shown)
                    SizedBox(
                      width: 96,
                      child: AchievementTile(achievement: a, onTap: null),
                    ),
                ],
              ),
              if (more > 0) ...[
                const SizedBox(height: 6),
                Text(
                  'and $more more',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('new-achievements-done'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Nice'),
              ),
            ),
            if (onSeeAll != null) ...[
              const SizedBox(height: 6),
              TextButton(
                key: const ValueKey('new-achievements-see-all'),
                onPressed: () {
                  Navigator.of(context).pop();
                  onSeeAll!();
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppColours.textSubtle,
                ),
                child: const Text('See all achievements'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
