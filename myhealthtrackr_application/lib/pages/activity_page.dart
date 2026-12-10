import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/health_sync_page.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/activity_card.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/widgets/health_workouts_card.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

/// Steps, workouts and calories burned from Apple Health or Health Connect,
/// next to calories eaten: today, then the last 7 days.
class ActivityPage extends StatefulWidget {
  const ActivityPage({
    super.key,
    this.service,
    this.trendsService = const TrendsService(),
    this.loadEaten,
  });

  /// Defaults to [HealthSyncService.instance].
  final HealthSyncService? service;
  final TrendsService trendsService;

  /// Calories eaten per day for the last 7 days, oldest first. Defaults to
  /// the Trends API; tests pass their own.
  final Future<List<double?>> Function()? loadEaten;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  static const _days = 7;

  HealthSyncService get _service =>
      widget.service ?? HealthSyncService.instance;

  List<ActivityDay>? _activity;
  List<double?>? _eaten;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final eatenFuture = _fetchEaten();
    final activity = await _service.fetchRecentActivity(days: _days);
    final eaten = await eatenFuture;
    if (!mounted) return;
    setState(() {
      _activity = activity;
      _eaten = eaten;
    });
  }

  /// Null when it couldn't load; the page then shows burned on its own.
  Future<List<double?>?> _fetchEaten() async {
    try {
      final custom = widget.loadEaten;
      if (custom != null) return await custom();
      final data = await AuthScope.of(context).withAuthenticatedSession(
        (session) => widget.trendsService.fetchTrends(
          session: session,
          range: TrendRange.week,
        ),
      );
      final byDay = {
        for (final day in data.days)
          dateOnly(day.date): day.foodLogged ? day.caloriesKcal : null,
      };
      final today = dateOnly(DateTime.now());
      return [
        for (var i = _days - 1; i >= 0; i--)
          byDay[DateTime(today.year, today.month, today.day - i)],
      ];
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _service,
          builder: (context, _) => RefreshIndicator(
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
                32 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                SubPageHeader(
                  title: 'Activity',
                  subtitle: 'From ${_service.platform.label}',
                  onBack: () => Navigator.of(context).pop(),
                ),
                const SizedBox(height: 20),
                ..._buildBody(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBody() {
    if (!_service.enabled) {
      return [
        ActivityConnectCard(
          platformLabel: _service.platform.label,
          onTap: () async {
            await Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const HealthSyncPage()),
            );
            if (mounted) _load();
          },
        ),
      ];
    }
    final activity = _activity;
    if (activity == null || activity.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(
            child: CircularProgressIndicator(color: AppColours.primary),
          ),
        ),
      ];
    }

    final today = activity.last;
    final eaten = _eaten;
    final weekWorkouts = [
      for (final day in activity.reversed)
        if (day.workouts.isNotEmpty) day,
    ];

    return [
      const AppSectionHeader(title: 'Today'),
      AppCard(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          children: [
            EatenBurnedBars(
              eaten: eaten?.last ?? 0,
              burned: today.activeKcal,
              barHeight: 12,
            ),
            const SizedBox(height: 10),
            _NetLine(eaten: eaten?.last, burned: today.activeKcal),
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppColours.panelBorder),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: StepsSummary(steps: today.steps)),
                const SizedBox(width: 18),
                Expanded(child: WorkoutsSummary(workouts: today.workouts)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 28),
      const AppSectionHeader(title: 'Last 7 days'),
      _ChartPanel(
        title: 'Eaten vs burned',
        legend: [
          if (eaten != null)
            const _LegendDot(colour: eatenColour, label: 'Eaten'),
          const _LegendDot(colour: burnedColour, label: 'Burned'),
        ],
        child: _DayBarChart(
          days: [for (final day in activity) day.date],
          series: [
            if (eaten != null) (eaten, eatenColour, 'Eaten'),
            (
              [for (final day in activity) day.activeKcal],
              burnedColour,
              'Burned',
            ),
          ],
          unit: 'kcal',
          emptyText: 'No meals or activity logged this week yet.',
        ),
      ),
      if (eaten == null) ...[
        const SizedBox(height: 8),
        _footnote('Calories eaten couldn\'t load. Pull down to try again.'),
      ],
      const SizedBox(height: 12),
      _ChartPanel(
        title: 'Steps',
        trailing: _averageSteps(activity),
        child: _DayBarChart(
          days: [for (final day in activity) day.date],
          series: [
            (
              [for (final day in activity) day.steps?.toDouble()],
              stepsColour,
              'Steps',
            ),
          ],
          unit: 'steps',
          goal: dailyStepGoal.toDouble(),
          emptyText: 'No steps recorded this week yet.',
        ),
      ),
      const SizedBox(height: 28),
      const AppSectionHeader(title: 'Workouts this week'),
      if (weekWorkouts.isEmpty)
        AppCard(
          child: Text(
            'No workouts in the last 7 days. Workouts you record on your '
            'phone or watch show up here.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
        )
      else
        for (final day in weekWorkouts) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 0, 8),
            child: Text(
              _dayHeading(day.date),
              style: AppTextStyles.label.copyWith(
                color: AppColours.textSubtle,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          HealthWorkoutsCard(workouts: day.workouts),
          const SizedBox(height: 12),
        ],
      const SizedBox(height: 8),
      _footnote(
        'Burned counts active calories only, not the energy your body uses '
        'at rest, so it doesn\'t change your daily calorie goal.',
      ),
    ];
  }

  String? _averageSteps(List<ActivityDay> activity) {
    final counts = [
      for (final day in activity)
        if ((day.steps ?? 0) > 0) day.steps!,
    ];
    if (counts.isEmpty) return null;
    final average = counts.reduce((a, b) => a + b) / counts.length;
    return 'Avg ${CalorieBreakdownCard.formatCalories(average)}';
  }

  Widget _footnote(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Text(
      text,
      style: AppTextStyles.bodyMuted.copyWith(
        color: AppColours.textSubtle,
        fontSize: 13,
      ),
    ),
  );
}

String _dayHeading(DateTime day) {
  final today = dateOnly(DateTime.now());
  final gap = today.difference(dateOnly(day)).inDays;
  if (gap == 0) return 'Today';
  if (gap == 1) return 'Yesterday';
  return '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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

/// "1,430 kcal more eaten than burned" and the like.
class _NetLine extends StatelessWidget {
  const _NetLine({required this.eaten, required this.burned});

  final double? eaten;
  final double? burned;

  @override
  Widget build(BuildContext context) {
    final eatenKcal = eaten ?? 0;
    final burnedKcal = burned ?? 0;
    final net = eatenKcal - burnedKcal;
    final text = eatenKcal == 0 && burnedKcal == 0
        ? 'Nothing eaten or burned yet today.'
        : net >= 0
        ? 'Eaten ${CalorieBreakdownCard.formatCalories(net)} kcal more than '
              'burned through activity.'
        : 'Burned ${CalorieBreakdownCard.formatCalories(-net)} kcal more '
              'than eaten.';
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: AppTextStyles.bodyMuted.copyWith(
          color: AppColours.textSubtle,
          fontSize: 13,
        ),
      ),
    );
  }
}

class _ChartPanel extends StatelessWidget {
  const _ChartPanel({
    required this.title,
    required this.child,
    this.legend = const [],
    this.trailing,
  });

  final String title;
  final Widget child;
  final List<Widget> legend;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (trailing != null)
                Text(
                  trailing!,
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          if (legend.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 14, runSpacing: 6, children: legend),
          ],
          const SizedBox(height: 14),
          SizedBox(height: 180, child: child),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.colour, required this.label});

  final Color colour;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTextStyles.label.copyWith(
            color: AppColours.textMuted,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

/// One group of bars per day, one bar per series, with an optional dashed
/// goal line.
class _DayBarChart extends StatelessWidget {
  const _DayBarChart({
    required this.days,
    required this.series,
    required this.unit,
    this.goal,
    this.emptyText = 'Nothing recorded this week yet.',
  });

  final List<DateTime> days;
  final List<(List<double?>, Color, String)> series;
  final String unit;
  final double? goal;

  /// Shown over the grid when every value is zero or missing.
  final String emptyText;

  bool get _isEmpty => series.every(
    (entry) => entry.$1.every((value) => value == null || value <= 0),
  );

  @override
  Widget build(BuildContext context) {
    final chart = _buildChart();
    if (!_isEmpty) return chart;
    return Stack(
      children: [
        chart,
        Positioned.fill(
          left: 40,
          bottom: 24,
          child: Center(
            // A card-coloured pill so the grid lines don't run through it.
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColours.secondary,
                borderRadius: BorderRadius.circular(AppRadii.chip),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  emptyText,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChart() {
    final maxValue = [
      for (final (values, _, _) in series) ...values.whereType<double>(),
      ?goal,
    ].fold<double>(0, math.max);
    final maxY = _niceMax(maxValue);

    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = (constraints.maxWidth - 44) / math.max(days.length, 1);
        final barWidth = (slot * 0.62 / series.length).clamp(4.0, 18.0);
        return BarChart(
          BarChartData(
            maxY: maxY,
            minY: 0,
            alignment: BarChartAlignment.spaceAround,
            // A baseline under the bars anchors the grid.
            borderData: FlBorderData(
              show: true,
              border: const Border(
                bottom: BorderSide(color: AppColours.borderLight),
              ),
            ),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: maxY / 4,
              getDrawingHorizontalLine: (_) => FlLine(
                color: AppColours.dividerLight.withValues(alpha: 0.6),
                strokeWidth: 1,
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 40,
                  interval: maxY / 4,
                  getTitlesWidget: (value, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text(_formatAxis(value), style: _axisStyle),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  getTitlesWidget: (value, meta) {
                    final index = value.round();
                    if (index < 0 || index >= days.length) {
                      return const SizedBox.shrink();
                    }
                    final isToday = index == days.length - 1;
                    return SideTitleWidget(
                      meta: meta,
                      child: Text(
                        isToday
                            ? 'Today'
                            : _weekdays[days[index].weekday - 1].substring(
                                0,
                                1,
                              ),
                        style: _axisStyle.copyWith(
                          color: isToday
                              ? AppColours.textPrimary
                              : AppColours.textSubtle,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            extraLinesData: ExtraLinesData(
              horizontalLines: [
                if (goal != null)
                  HorizontalLine(
                    y: goal!,
                    color: AppColours.onDark.withValues(alpha: 0.6),
                    strokeWidth: 1.2,
                    dashArray: const [6, 4],
                  ),
              ],
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => AppColours.background,
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final (values, colour, label) = series[rodIndex];
                  final value = values[group.x];
                  return BarTooltipItem(
                    rodIndex == 0 ? '${_dayHeading(days[group.x])}\n' : '',
                    AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 12,
                    ),
                    children: [
                      TextSpan(
                        text:
                            '$label ${value == null ? '–' : CalorieBreakdownCard.formatCalories(value)}'
                            '${unit == 'kcal' ? ' kcal' : ''}',
                        style: AppTextStyles.label.copyWith(
                          color: colour,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            barGroups: [
              for (var i = 0; i < days.length; i++)
                BarChartGroupData(
                  x: i,
                  barsSpace: 3,
                  barRods: [
                    for (final (values, colour, _) in series)
                      BarChartRodData(
                        toY: values[i] ?? 0,
                        width: barWidth,
                        color: colour,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(math.min(barWidth / 2, 5)),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          duration: const Duration(milliseconds: 200),
        );
      },
    );
  }
}

final _axisStyle = AppTextStyles.label.copyWith(
  color: AppColours.textSubtle,
  fontWeight: FontWeight.w500,
  fontSize: 11,
);

/// Rounds the top of the axis up to a tidy number.
double _niceMax(double value) {
  if (value <= 0) return 100;
  final magnitude = math
      .pow(10, (math.log(value) / math.ln10).floor())
      .toDouble();
  for (final step in [1, 2, 2.5, 5, 10]) {
    final candidate = step * magnitude;
    if (candidate >= value * 1.05) return candidate;
  }
  return 10 * magnitude;
}

String _formatAxis(double value) {
  if (value >= 1000) {
    final thousands = value / 1000;
    return '${thousands == thousands.roundToDouble() ? thousands.toStringAsFixed(0) : thousands.toStringAsFixed(1)}k';
  }
  return value.round().toString();
}
