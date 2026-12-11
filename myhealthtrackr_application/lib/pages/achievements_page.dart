import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/achievement_service.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/achievement_badge.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

/// Every badge, grouped by kind, with the three shown on the profile at the
/// top. "Choose" lets the user pick which three, in order.
class AchievementsPage extends StatefulWidget {
  const AchievementsPage({
    super.key,
    this.startChoosing = false,
    this.service = const AchievementService(),
  });

  /// Opens straight into picking the top three.
  final bool startChoosing;
  final AchievementService service;

  @override
  State<AchievementsPage> createState() => _AchievementsPageState();
}

class _AchievementsPageState extends State<AchievementsPage> {
  late bool _choosing = widget.startChoosing;
  List<String> _picked = [];
  bool _seededPick = false;
  bool _saving = false;
  bool _started = false;
  String? _errorMessage;

  int? get _userId => AuthScope.of(context).session?.userId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    setState(() => _errorMessage = null);
    try {
      await AuthScope.of(context).withAuthenticatedSession(
        (session) => widget.service.fetchAchievements(session: session),
      );
    } on ApiFailure catch (error) {
      if (!mounted) return;
      if (AchievementsStore.instance.valueFor(_userId) == null) {
        setState(() => _errorMessage = error.message);
      }
    } catch (_) {
      if (!mounted) return;
      if (AchievementsStore.instance.valueFor(_userId) == null) {
        setState(() => _errorMessage = "Couldn't load your achievements.");
      }
    }
  }

  void _startChoosing(AchievementsData data) {
    setState(() {
      _choosing = true;
      _picked = data.featuredChosen ? [...data.featuredKeys] : [];
      _seededPick = true;
    });
  }

  void _togglePick(Achievement achievement) {
    if (!achievement.earned) return;
    setState(() {
      if (_picked.contains(achievement.key)) {
        _picked.remove(achievement.key);
      } else if (_picked.length < AchievementsData.maxFeatured) {
        _picked.add(achievement.key);
      }
    });
  }

  Future<void> _saveFeatured(List<String> keys) async {
    setState(() => _saving = true);
    try {
      await AuthScope.of(context).withAuthenticatedSession(
        (session) => widget.service.setFeatured(session: session, keys: keys),
      );
      if (!mounted) return;
      setState(() {
        _choosing = false;
        _saving = false;
      });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnack.error(context, "Couldn't save your badges. Try again.");
    }
  }

  /// From a badge's sheet: add it to the end of the profile's three, or
  /// take it off. Adding a fourth drops the oldest pick.
  void _toggleOnProfile(AchievementsData data, Achievement achievement) {
    final current = [...data.featuredKeys];
    if (current.contains(achievement.key)) {
      current.remove(achievement.key);
    } else {
      if (current.length >= AchievementsData.maxFeatured) current.removeLast();
      current.add(achievement.key);
    }
    _saveFeatured(current);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        bottom: false,
        child: ValueListenableBuilder<AchievementsData?>(
          valueListenable: AchievementsStore.instance,
          builder: (context, _, _) {
            final data = AchievementsStore.instance.valueFor(_userId);
            if (data != null && _choosing && !_seededPick) {
              _picked = data.featuredChosen ? [...data.featuredKeys] : [];
              _seededPick = true;
            }
            return RefreshIndicator(
              color: AppColours.primary,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  (_choosing ? 110 : 32) + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  SubPageHeader(
                    title: 'Achievements',
                    subtitle: data == null
                        ? 'Badges for streaks, targets and weight goals.'
                        : '${data.earnedCount} of ${data.totalCount} badges earned',
                    onBack: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(height: 18),
                  if (data == null)
                    _errorMessage == null
                        ? const Padding(
                            padding: EdgeInsets.only(top: 80),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: AppColours.primary,
                              ),
                            ),
                          )
                        : _ErrorCard(message: _errorMessage!, onRetry: _load)
                  else
                    ..._content(data),
                ],
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: _choosing ? _buildChooseBar() : null,
    );
  }

  List<Widget> _content(AchievementsData data) {
    return [
      _buildShowcase(data),
      const SizedBox(height: 24),
      for (final category in AchievementCategory.values)
        if (data.inCategory(category).isNotEmpty) ...[
          AppSectionHeader(
            title: category.label,
            action: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                '${data.inCategory(category).where((a) => a.earned).length}'
                ' / ${data.inCategory(category).length}',
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 14,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
          _buildGrid(data, data.inCategory(category)),
          const SizedBox(height: 22),
        ],
    ];
  }

  Widget _buildShowcase(AchievementsData data) {
    final shown = _choosing
        ? [
            for (final key in _picked)
              ?data.achievements.where((a) => a.key == key).firstOrNull,
          ]
        : data.featured;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'On your profile',
                        style: AppTextStyles.title.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _choosing
                            ? 'Tap up to 3 earned badges below, in order.'
                            : data.featuredChosen
                            ? 'Your top 3, picked by you.'
                            : 'Your most recent badges. Choose your own top 3.',
                        style: AppTextStyles.label.copyWith(
                          color: AppColours.textSubtle,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_choosing && data.earnedCount > 0)
                  TextButton(
                    key: const ValueKey('achievements-choose'),
                    onPressed: () => _startChoosing(data),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColours.primary,
                    ),
                    child: const Text('Choose'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < AchievementsData.maxFeatured; i++)
                Expanded(
                  child: i < shown.length
                      ? AchievementTile(
                          achievement: shown[i],
                          selectedPosition: _choosing ? i + 1 : null,
                          onTap: _choosing
                              ? () => _togglePick(shown[i])
                              : () => _openSheet(data, shown[i]),
                        )
                      : _ShowcaseSlot(position: i + 1),
                ),
            ],
          ),
          if (data.earnedCount == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Text(
                'Log a meal, a drink or your weight to earn your first badge.',
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 14,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGrid(AchievementsData data, List<Achievement> items) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth / 3;
          return Wrap(
            children: [
              for (final a in items)
                SizedBox(
                  width: width,
                  child: AchievementTile(
                    achievement: a,
                    dimmed: _choosing && !a.earned,
                    selectedPosition: _choosing && _picked.contains(a.key)
                        ? _picked.indexOf(a.key) + 1
                        : null,
                    onTap: _choosing
                        ? (a.earned ? () => _togglePick(a) : null)
                        : () => _openSheet(data, a),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  void _openSheet(AchievementsData data, Achievement achievement) {
    showAchievementSheet(
      context,
      achievement,
      onProfile: data.featuredChosen
          ? data.featuredKeys.contains(achievement.key)
          : false,
      onToggleProfile: () {
        // Until the user picks, the profile shows the most recent; the
        // first pick from a sheet starts their own list.
        if (!data.featuredChosen) {
          _saveFeatured([achievement.key]);
        } else {
          _toggleOnProfile(data, achievement);
        }
      },
    );
  }

  Widget _buildChooseBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: const BoxDecoration(
          color: AppColours.secondary,
          border: Border(top: BorderSide(color: AppColours.panelBorder)),
        ),
        child: Row(
          children: [
            TextButton(
              key: const ValueKey('achievements-choose-recent'),
              onPressed: _saving ? null : () => _saveFeatured(const []),
              style: TextButton.styleFrom(
                foregroundColor: AppColours.textSubtle,
              ),
              child: const Text('Use most recent'),
            ),
            const Spacer(),
            TextButton(
              key: const ValueKey('achievements-choose-cancel'),
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _choosing = false;
                      _seededPick = false;
                    }),
              style: TextButton.styleFrom(
                foregroundColor: AppColours.textPrimary,
              ),
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey('achievements-choose-save'),
              onPressed: _saving || _picked.isEmpty
                  ? null
                  : () => _saveFeatured([..._picked]),
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColours.onDark,
                      ),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShowcaseSlot extends StatelessWidget {
  const _ShowcaseSlot({required this.position});

  final int position;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColours.borderLight, width: 1.5),
            ),
            child: Text(
              '$position',
              style: AppTextStyles.title.copyWith(
                color: AppColours.textSubtle,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Empty',
            style: AppTextStyles.body.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColours.textSubtle,
            ),
          ),
          const SizedBox(height: 15),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: [
          const Icon(
            AppIcons.cloudOffRounded,
            color: AppColours.textSubtle,
            size: 32,
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
