import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/pages/trends_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/weekly_summary_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

Color get _caloriesColour => AppColours.accentMeal;
Color get _proteinColour => AppColours.accentProtein;
Color get _carbsColour => AppColours.accentSleep;
Color get _fatColour => AppColours.accentFat;
Color get _waterColour => AppColours.accentHydration;

/// A look back over one Monday-to-Sunday week: days logged, streak, weight
/// change and daily averages. Opened from the Sunday notification, the
/// Notifications page and Profile, and worked out fresh each time it opens.
class WeeklySummaryPage extends StatefulWidget {
  const WeeklySummaryPage({
    super.key,
    this.weekStart,
    this.service = const WeeklySummaryService(),
    this.clock = DateTime.now,
  });

  /// Any day in the week to show. Defaults to [defaultSummaryWeek].
  final DateTime? weekStart;
  final WeeklySummaryService service;
  final DateTime Function() clock;

  @override
  State<WeeklySummaryPage> createState() => _WeeklySummaryPageState();
}

class _WeeklySummaryPageState extends State<WeeklySummaryPage> {
  late DateTime _weekStart = weekStartFor(
    widget.weekStart ?? defaultSummaryWeek(widget.clock()),
  );
  WeeklySummary? _summary;
  bool _isLoading = true;
  String? _errorMessage;
  bool _started = false;
  int _requestId = 0;

  DateTime get _thisWeek => weekStartFor(widget.clock());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    final weekStart = _weekStart;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final summary = await AuthScope.of(context).withAuthenticatedSession(
        (session) => widget.service.fetch(
          session: session,
          weekStart: weekStart,
          now: widget.clock(),
        ),
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _summary = summary;
        _isLoading = false;
      });
    } on AuthFailure catch (error) {
      if (!mounted) return;
      await AuthScope.of(context).logout();
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        StartPage.routeName,
        (_) => false,
        arguments: StartPageMessage(error.message),
      );
    } on ApiFailure catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Unable to load your week: $error';
      });
    }
  }

  void _moveWeek(int weeks) {
    final next = DateTime(
      _weekStart.year,
      _weekStart.month,
      _weekStart.day + 7 * weeks,
    );
    if (next.isAfter(_thisWeek)) return;
    setState(() {
      _weekStart = next;
      _summary = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColours.primary,
          onRefresh: _load,
          child: WeeklySummaryView(
            weekStart: _weekStart,
            thisWeek: _thisWeek,
            summary: _summary,
            isLoading: _isLoading,
            errorMessage: _errorMessage,
            onRetry: _load,
            onPreviousWeek: () => _moveWeek(-1),
            onNextWeek: _weekStart.isBefore(_thisWeek)
                ? () => _moveWeek(1)
                : null,
            onBack: () => Navigator.of(context).pop(),
            onOpenTrends: () => Navigator.of(
              context,
            ).push<void>(MaterialPageRoute(builder: (_) => const TrendsPage())),
          ),
        ),
      ),
    );
  }
}

/// The Weekly summary's content, separate from loading so it can be tested.
class WeeklySummaryView extends StatelessWidget {
  const WeeklySummaryView({
    super.key,
    required this.weekStart,
    required this.thisWeek,
    required this.summary,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
    this.onPreviousWeek,
    this.onNextWeek,
    this.onBack,
    this.onOpenTrends,
  });

  final DateTime weekStart;

  /// The Monday of the current week.
  final DateTime thisWeek;
  final WeeklySummary? summary;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final VoidCallback? onPreviousWeek;
  final VoidCallback? onNextWeek;
  final VoidCallback? onBack;
  final VoidCallback? onOpenTrends;

  @override
  Widget build(BuildContext context) {
    final summary = this.summary;
    final weekEnd = DateTime(
      weekStart.year,
      weekStart.month,
      weekStart.day + 6,
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        32 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        SubPageHeader(
          title: 'Weekly summary',
          subtitle: 'How your week went, Monday to Sunday.',
          onBack: onBack,
        ),
        const SizedBox(height: 18),
        _WeekSwitcher(
          label: _weekLabel(weekStart, thisWeek),
          range: _formatRange(weekStart, weekEnd),
          onPrevious: onPreviousWeek,
          onNext: onNextWeek,
        ),
        const SizedBox(height: 16),
        if (errorMessage != null)
          _MessageCard(
            icon: AppIcons.cloudOffRounded,
            message: errorMessage!,
            actionLabel: 'Try again',
            onAction: onRetry,
          )
        else if (summary == null || isLoading && summary.weekStart != weekStart)
          const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          ..._buildContent(summary),
      ],
    );
  }

  List<Widget> _buildContent(WeeklySummary summary) {
    return [
      _ConsistencyCard(summary: summary),
      const SizedBox(height: 16),
      _WeightCard(summary: summary),
      const SizedBox(height: 16),
      if (summary.week.hasFood || summary.week.hasWater) ...[
        _AveragesCard(summary: summary),
        const SizedBox(height: 16),
        _OnTargetCard(summary: summary),
      ] else
        _MessageCard(
          icon: AppIcons.queryStatsRounded,
          message: summary.isInProgress
              ? 'No meals or water logged this week yet. Log something and '
                    'your averages will show up here.'
              : 'No meals or water were logged this week.',
        ),
      if (onOpenTrends != null) ...[
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey('weekly-summary-open-trends'),
            onPressed: onOpenTrends,
            icon: const Icon(AppIcons.queryStatsRounded, size: 20),
            label: const Text('See all trends'),
          ),
        ),
      ],
    ];
  }
}

String _weekLabel(DateTime weekStart, DateTime thisWeek) {
  final weeksAgo = thisWeek.difference(weekStart).inDays ~/ 7;
  return switch (weeksAgo) {
    0 => 'This week',
    1 => 'Last week',
    _ => '$weeksAgo weeks ago',
  };
}

class _WeekSwitcher extends StatelessWidget {
  const _WeekSwitcher({
    required this.label,
    required this.range,
    this.onPrevious,
    this.onNext,
  });

  final String label;
  final String range;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppRoundIconButton(
          key: const ValueKey('weekly-summary-previous'),
          icon: AppIcons.chevronLeftRounded,
          tooltip: 'Previous week',
          size: 40,
          onPressed: onPrevious,
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                label,
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                range,
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        AppRoundIconButton(
          key: const ValueKey('weekly-summary-next'),
          icon: AppIcons.chevronRightRounded,
          tooltip: 'Next week',
          size: 40,
          onPressed: onNext,
        ),
      ],
    );
  }
}

/// Days logged as seven dots, with the streak beside them.
class _ConsistencyCard extends StatelessWidget {
  const _ConsistencyCard({required this.summary});

  final WeeklySummary summary;

  @override
  Widget build(BuildContext context) {
    final streak = summary.streak;
    final today = summary.today;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      key: const ValueKey('weekly-summary-days-logged'),
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${summary.daysLogged}',
                            style: AppTextStyles.headline.copyWith(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              height: 1,
                            ),
                          ),
                          TextSpan(
                            text: ' / ${summary.daysSoFar}',
                            style: AppTextStyles.title.copyWith(
                              fontSize: 20,
                              color: AppColours.textSubtle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'days logged',
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: AppColours.textSubtle,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              if (streak != null)
                _StreakBlock(
                  days: streak.currentDays,
                  best: streak.longestDays,
                  lit: streak.loggedToday,
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              for (final (index, day) in summary.weekDays.indexed) ...[
                if (index > 0) const SizedBox(width: 6),
                Expanded(
                  child: _DayDot(
                    letter: _weekdayLetters[index],
                    logged: summary.loggedDays.contains(day),
                    future: day.isAfter(today),
                    isToday: day == today,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _consistencyMessage(summary),
            style: AppTextStyles.bodyMuted.copyWith(fontSize: 14),
          ),
        ],
      ),
    );
  }
}

String _consistencyMessage(WeeklySummary summary) {
  final logged = summary.daysLogged;
  final soFar = summary.daysSoFar;
  if (logged == 0) {
    return summary.isInProgress
        ? 'Nothing logged yet this week. Today is a good day to start.'
        : 'Nothing was logged this week.';
  }
  if (logged == soFar) {
    return summary.isInProgress
        ? 'Every day logged so far. Keep it going!'
        : 'You logged every day this week. Brilliant!';
  }
  final missed = soFar - logged;
  return missed == 1
      ? 'Just one day missed. Nearly a perfect week.'
      : 'You logged $logged of $soFar days. Every log helps your trends.';
}

const _weekdayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

class _DayDot extends StatelessWidget {
  const _DayDot({
    required this.letter,
    required this.logged,
    required this.future,
    required this.isToday,
  });

  final String letter;
  final bool logged;
  final bool future;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final fill = logged
        ? AppColours.primary
        : future
        ? AppColours.transparent
        : AppColours.surfaceTrack;
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 36, maxHeight: 36),
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: future || isToday && !logged
                  ? Border.all(
                      color: isToday
                          ? AppColours.primary
                          : AppColours.borderLight,
                      width: 1.5,
                    )
                  : null,
            ),
            child: logged
                ? Icon(
                    AppIcons.checkRounded,
                    color: AppColours.onPrimary,
                    size: 18,
                  )
                : null,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          letter,
          style: AppTextStyles.label.copyWith(
            color: isToday ? AppColours.textPrimary : AppColours.textSubtle,
            fontSize: 12,
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _StreakBlock extends StatelessWidget {
  const _StreakBlock({
    required this.days,
    required this.best,
    required this.lit,
  });

  final int days;
  final int best;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$days day streak, best $best',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
        decoration: BoxDecoration(
          color: AppColours.surfaceRaised,
          borderRadius: BorderRadius.circular(AppRadii.inner),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              AppIcons.localFireDepartmentRounded,
              color: lit ? AppColours.primary : AppColours.textSubtle,
              size: 26,
            ),
            const SizedBox(width: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  days == 1 ? '1 day' : '$days days',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  'streak · best $best',
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WeightCard extends StatelessWidget {
  const _WeightCard({required this.summary});

  final WeeklySummary summary;

  @override
  Widget build(BuildContext context) {
    final change = summary.weightChangeKg;
    final onTrack = summary.weightOnTrack;
    final start = summary.weightStartKg;
    final end = summary.weightEndKg;
    final weighIns = summary.weighIns;

    final String detail;
    if (weighIns == 0) {
      detail = summary.isInProgress
          ? 'No weigh-ins yet this week'
          : 'No weigh-ins this week';
    } else if (start == null) {
      detail = 'Weighed in once at ${_formatKg(end!)}';
    } else {
      final times = weighIns == 1 ? '1 weigh-in' : '$weighIns weigh-ins';
      detail = '${_formatKg(start)} → ${_formatKg(end!)} · $times';
    }

    final changeColour = switch (onTrack) {
      true => AppColours.success,
      false => AppColours.accentAlert,
      null => AppColours.textPrimary,
    };

    return AppCard(
      child: Row(
        children: [
          AppIconTile(
            icon: AppIcons.monitorWeightOutlined,
            colour: AppColours.accentPink,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Weight change',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  detail,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            change == null ? '–' : _formatKgChange(change),
            key: const ValueKey('weekly-summary-weight-change'),
            style: AppTextStyles.title.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: change == null ? AppColours.textSubtle : changeColour,
            ),
          ),
        ],
      ),
    );
  }
}

class _AveragesCard extends StatelessWidget {
  const _AveragesCard({required this.summary});

  final WeeklySummary summary;

  @override
  Widget build(BuildContext context) {
    final week = summary.week;
    final targets = summary.targets;
    final tiles = [
      _AverageTile(
        label: 'Calories',
        value: _formatOptional(week.averageCaloriesKcal, 'kcal'),
        target: targets.caloriesKcal == null
            ? null
            : _formatOptional(targets.caloriesKcal, 'kcal'),
        change: summary.caloriesChangeKcal == null
            ? null
            : '${_signed(summary.caloriesChangeKcal!)} kcal',
        colour: _caloriesColour,
      ),
      _AverageTile(
        label: 'Water',
        value: week.averageWaterMl == null
            ? '–'
            : _formatWater(week.averageWaterMl!),
        target: targets.waterMl == null
            ? null
            : _formatWater(targets.waterMl!.toDouble()),
        change: summary.waterChangeMl == null
            ? null
            : '${summary.waterChangeMl! < 0 ? '−' : '+'}'
                  '${_formatWater(summary.waterChangeMl!.abs())}',
        colour: _waterColour,
      ),
      _AverageTile(
        label: 'Protein',
        value: _formatOptional(week.averageProteinG, 'g'),
        target: targets.proteinG == null
            ? null
            : _formatOptional(targets.proteinG, 'g'),
        colour: _proteinColour,
      ),
      _AverageTile(
        label: 'Carbs',
        value: _formatOptional(week.averageCarbsG, 'g'),
        target: targets.carbsG == null
            ? null
            : _formatOptional(targets.carbsG, 'g'),
        colour: _carbsColour,
      ),
      _AverageTile(
        label: 'Fat',
        value: _formatOptional(week.averageFatG, 'g'),
        target: targets.fatG == null
            ? null
            : _formatOptional(targets.fatG, 'g'),
        colour: _fatColour,
      ),
    ];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(
            title: 'Daily averages',
            subtitle: 'Per logged day, compared with the week before',
            icon: AppIcons.queryStatsRounded,
            colour: AppColours.primary,
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final tile in tiles)
                    SizedBox(width: tileWidth, child: tile),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AverageTile extends StatelessWidget {
  const _AverageTile({
    required this.label,
    required this.value,
    required this.target,
    required this.colour,
    this.change,
  });

  final String label;
  final String value;
  final String? target;
  final String? change;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final detail = [
      if (target != null) 'Target $target' else 'No target',
      if (change != null) '$change vs last week',
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColours.background.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colour,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTextStyles.title.copyWith(
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final line in detail)
            Text(
              line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.label.copyWith(
                color: AppColours.textSubtle,
                fontWeight: FontWeight.w500,
                fontSize: 12,
              ),
            ),
        ],
      ),
    );
  }
}

class _OnTargetCard extends StatelessWidget {
  const _OnTargetCard({required this.summary});

  final WeeklySummary summary;

  @override
  Widget build(BuildContext context) {
    final week = summary.week;
    final targets = summary.targets;
    final total = summary.daysSoFar;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(
            title: 'Days on target',
            icon: AppIcons.flagRounded,
            colour: AppColours.accentLime,
          ),
          const SizedBox(height: 16),
          _GoalRow(
            label: 'Calories',
            hit: week.daysCalorieGoalHit,
            total: total,
            colour: _caloriesColour,
            hasTarget: targets.caloriesKcal != null,
          ),
          const SizedBox(height: 12),
          _GoalRow(
            label: 'Protein',
            hit: week.daysProteinGoalHit,
            total: total,
            colour: _proteinColour,
            hasTarget: targets.proteinG != null,
          ),
          const SizedBox(height: 12),
          _GoalRow(
            label: 'Water',
            hit: week.daysWaterGoalHit,
            total: total,
            colour: _waterColour,
            hasTarget: targets.waterMl != null,
          ),
        ],
      ),
    );
  }
}

class _GoalRow extends StatelessWidget {
  const _GoalRow({
    required this.label,
    required this.hit,
    required this.total,
    required this.colour,
    required this.hasTarget,
  });

  final String label;
  final int hit;
  final int total;
  final Color colour;
  final bool hasTarget;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              hasTarget ? '$hit / $total days' : 'No target set',
              style: AppTextStyles.label.copyWith(fontSize: 14),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: hasTarget && total > 0 ? hit / total : 0,
            minHeight: 8,
            color: colour,
            backgroundColor: AppColours.surfaceTrack,
          ),
        ),
      ],
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle({
    required this.title,
    required this.icon,
    required this.colour,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppIconTile(icon: icon, colour: colour),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.title.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: [
          Icon(icon, size: 40, color: AppColours.primary),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMuted.copyWith(fontSize: 15),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

const _months = <String>[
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

String _formatRange(DateTime start, DateTime end) {
  if (start.month == end.month) {
    return '${start.day}–${end.day} ${_months[end.month - 1]}';
  }
  return '${start.day} ${_months[start.month - 1]} – '
      '${end.day} ${_months[end.month - 1]}';
}

String _formatWhole(double value) {
  final digits = value.round().abs().toString();
  final buffer = StringBuffer(value.round() < 0 ? '−' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String _signed(double value) =>
    value.round() > 0 ? '+${_formatWhole(value)}' : _formatWhole(value);

String _formatOptional(double? value, String unit) =>
    value == null ? '–' : '${_formatWhole(value)} $unit';

String _formatWater(double ml) {
  if (ml >= 1000) return '${(ml / 1000).toStringAsFixed(1)} L';
  return '${ml.round()} ml';
}

String _formatKg(double kg) => '${kg.toStringAsFixed(1)} kg';

String _formatKgChange(double kg) {
  final rounded = double.parse(kg.toStringAsFixed(1));
  if (rounded == 0) return '0.0 kg';
  return '${rounded > 0 ? '+' : '−'}${rounded.abs().toStringAsFixed(1)} kg';
}
