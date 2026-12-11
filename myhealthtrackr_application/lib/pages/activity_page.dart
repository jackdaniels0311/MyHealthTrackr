import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/health_sync_page.dart';
import 'package:myhealthtrackr/services/health/activity_goals.dart';
import 'package:myhealthtrackr/services/health/health_store.dart';
import 'package:myhealthtrackr/services/health/health_sync_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/activity_card.dart';
import 'package:myhealthtrackr/widgets/activity_goals_sheet.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/widgets/health_workouts_card.dart';
import 'package:myhealthtrackr/widgets/log_workout_sheet.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';
import 'package:myhealthtrackr/widgets/trend_range_selector.dart';

/// Steps, workouts and calories burned from Apple Health or Health Connect,
/// plus workouts logged by hand: today, then a chosen period from 7 days to
/// a year. With sync off it shows only the logged workouts.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, this.service, this.goals});

  /// Defaults to [HealthSyncService.instance].
  final HealthSyncService? service;

  /// Defaults to [ActivityGoalsService.instance].
  final ActivityGoalsService? goals;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  HealthSyncService get _service =>
      widget.service ?? HealthSyncService.instance;
  ActivityGoalsService get _goals =>
      widget.goals ?? ActivityGoalsService.instance;

  TrendRange _range = TrendRange.week;
  List<ActivityDay>? _activity;
  bool _loading = false;
  bool _started = false;
  int _requestId = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _goals.initialize();
    _load();
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    final range = _range;
    setState(() => _loading = true);
    // At least a week, so Today and this week's workouts are always there.
    final activity = await _service.fetchRecentActivity(
      days: math.max(range.days, TrendRange.week.days),
    );
    if (!mounted || requestId != _requestId) return;
    setState(() {
      _activity = activity;
      _loading = false;
    });
  }

  Future<void> _editGoals() async {
    await _goals.initialize();
    if (!mounted) return;
    final goals = await showActivityGoalsSheet(context, _goals.goals);
    if (goals != null) await _goals.update(goals);
  }

  /// Logs a new workout, or edits [existing], then reloads so Today, the
  /// charts and the list include it.
  Future<void> _logWorkout([HealthWorkout? existing]) async {
    final changed = await showLogWorkoutSheet(
      context,
      existing: existing,
      service: _service.manual,
    );
    if (changed && mounted) await _load();
  }

  void _selectRange(TrendRange range) {
    if (range == _range) return;
    setState(() => _range = range);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([_service, _goals]),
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
                  subtitle: _service.enabled
                      ? 'From ${_service.platform.label}'
                      : 'Workouts you log',
                  onBack: () => Navigator.of(context).pop(),
                  actions: [
                    SubPageIconButton(
                      key: const ValueKey('activity-log-workout'),
                      icon: AppIcons.addRounded,
                      label: 'Log a workout',
                      onPressed: _logWorkout,
                    ),
                    SubPageIconButton(
                      key: const ValueKey('activity-goals-button'),
                      icon: AppIcons.tuneRounded,
                      label: 'Daily goals',
                      onPressed: _editGoals,
                    ),
                  ],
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

    final goals = _goals.goals;
    final today = activity.last;
    final week = activity.sublist(activity.length - TrendRange.week.days);
    final weekWorkouts = [
      for (final day in week.reversed)
        if (day.workouts.isNotEmpty) day,
    ];
    final connect =
        !_service.enabled && _service.platform != HealthPlatform.none;

    return [
      if (connect) ...[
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
        const SizedBox(height: 28),
      ],
      const AppSectionHeader(title: 'Today'),
      AppCard(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: ActivityStatsRow(
          burnedKcal: today.activeKcal,
          steps: today.steps,
          workouts: today.workouts,
          goals: _goals,
        ),
      ),
      if (_service.enabled) ..._buildHistory(activity, goals),
      ..._buildWorkouts(weekWorkouts),
      const SizedBox(height: 8),
      _footnote(
        'Burned counts active calories only, not the energy your body uses '
        'at rest, so it doesn\'t change your daily calorie goal. Only log '
        'workouts your phone or watch missed, so they aren\'t counted twice.',
      ),
    ];
  }

  List<Widget> _buildHistory(List<ActivityDay> activity, ActivityGoals goals) {
    final ranged = activity.length > _range.days
        ? activity.sublist(activity.length - _range.days)
        : activity;
    final buckets = _bucket(ranged, _range.bucketSize);
    final perDay = _range.bucketSize != TrendBucketSize.day;
    final period = _range == TrendRange.week ? 'this week' : 'in this period';
    return [
      const SizedBox(height: 28),
      const AppSectionHeader(title: 'History'),
      TrendRangeSelector(
        keyPrefix: 'activity-range',
        selected: _range,
        onChanged: _selectRange,
      ),
      const SizedBox(height: 14),
      AnimatedOpacity(
        opacity: _loading ? 0.5 : 1,
        duration: const Duration(milliseconds: 150),
        child: Column(
          children: [
            _ChartPanel(
              title: 'Burned',
              subtitle: perDay ? 'Daily average' : null,
              trailing: _average(ranged, (day) => day.activeKcal, ' kcal'),
              child: _BucketBarChart(
                buckets: buckets,
                size: _range.bucketSize,
                values: [
                  for (final bucket in buckets)
                    bucket.average((day) => day.activeKcal),
                ],
                colour: burnedColour,
                unit: 'kcal',
                goal: goals.burnedKcal.toDouble(),
                emptyText: 'No active calories $period yet.',
              ),
            ),
            const SizedBox(height: 12),
            _ChartPanel(
              title: 'Steps',
              subtitle: perDay ? 'Daily average' : null,
              trailing: _average(ranged, (day) => day.steps?.toDouble(), ''),
              child: _BucketBarChart(
                buckets: buckets,
                size: _range.bucketSize,
                values: [
                  for (final bucket in buckets)
                    bucket.average((day) => day.steps?.toDouble()),
                ],
                colour: stepsColour,
                unit: 'steps',
                goal: goals.steps.toDouble(),
                emptyText: 'No steps recorded $period yet.',
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildWorkouts(List<ActivityDay> weekWorkouts) {
    return [
      const SizedBox(height: 28),
      AppSectionHeader(
        title: 'Workouts this week',
        action: TextButton(
          key: const ValueKey('activity-log-workout-inline'),
          onPressed: _logWorkout,
          style: TextButton.styleFrom(
            foregroundColor: AppColours.primary,
            visualDensity: VisualDensity.compact,
          ),
          child: const Text('Log a workout'),
        ),
      ),
      if (weekWorkouts.isEmpty)
        AppCard(
          child: Text(
            _service.enabled
                ? 'No workouts in the last 7 days. Workouts you record on '
                      'your phone or watch show up here, and you can log '
                      'ones they missed.'
                : 'No workouts in the last 7 days. Log a workout to add '
                      'its time and calories to today.',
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
          HealthWorkoutsCard(workouts: day.workouts, onEdit: _logWorkout),
          const SizedBox(height: 12),
        ],
    ];
  }

  /// "Avg 6,480" over the days that have data.
  String? _average(
    List<ActivityDay> days,
    double? Function(ActivityDay day) read,
    String unit,
  ) {
    final values = days
        .map(read)
        .whereType<double>()
        .where((value) => value > 0)
        .toList();
    if (values.isEmpty) return null;
    final average = values.reduce((a, b) => a + b) / values.length;
    return 'Avg ${CalorieBreakdownCard.formatCalories(average)}$unit';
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

class _ChartPanel extends StatelessWidget {
  const _ChartPanel({
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget child;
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.title.copyWith(
                        fontSize: 16,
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
          const SizedBox(height: 14),
          SizedBox(height: 180, child: child),
        ],
      ),
    );
  }
}

/// Days grouped for a chart bar: one day, a week (from Monday) or a month.
class _Bucket {
  _Bucket(this.days);

  final List<ActivityDay> days;

  DateTime get start => days.first.date;
  DateTime get end => days.last.date;

  /// Average over the days that have data, or null when none do.
  double? average(double? Function(ActivityDay day) read) {
    final values = days
        .map(read)
        .whereType<double>()
        .where((value) => value > 0)
        .toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }
}

List<_Bucket> _bucket(List<ActivityDay> days, TrendBucketSize size) {
  DateTime keyFor(DateTime day) => switch (size) {
    TrendBucketSize.day => day,
    TrendBucketSize.week => DateTime(
      day.year,
      day.month,
      day.day - (day.weekday - DateTime.monday),
    ),
    TrendBucketSize.month => DateTime(day.year, day.month),
  };
  final buckets = <_Bucket>[];
  DateTime? key;
  var current = <ActivityDay>[];
  for (final day in days) {
    final dayKey = keyFor(day.date);
    if (key != null && dayKey != key) {
      buckets.add(_Bucket(current));
      current = [];
    }
    key = dayKey;
    current.add(day);
  }
  if (current.isNotEmpty) buckets.add(_Bucket(current));
  return buckets;
}

String _axisLabel(
  _Bucket bucket,
  TrendBucketSize size,
  int count,
) => switch (size) {
  TrendBucketSize.day when count <= 7 =>
    dateOnly(bucket.start) == dateOnly(DateTime.now())
        ? 'Today'
        : _weekdays[bucket.start.weekday - 1].substring(0, 1),
  TrendBucketSize.day || TrendBucketSize.week =>
    '${bucket.start.day} ${_months[bucket.start.month - 1]}',
  TrendBucketSize.month =>
    "${_months[bucket.start.month - 1]} '${(bucket.start.year % 100).toString().padLeft(2, '0')}",
};

String _tooltipLabel(_Bucket bucket, TrendBucketSize size) => switch (size) {
  TrendBucketSize.day => _dayHeading(bucket.start),
  TrendBucketSize.week =>
    bucket.start.month == bucket.end.month
        ? '${bucket.start.day}–${bucket.end.day} ${_months[bucket.end.month - 1]}'
        : '${bucket.start.day} ${_months[bucket.start.month - 1]} – '
              '${bucket.end.day} ${_months[bucket.end.month - 1]}',
  TrendBucketSize.month =>
    '${_months[bucket.start.month - 1]} ${bucket.start.year}',
};

/// One bar per bucket, with an optional dashed goal line and a message
/// over the grid when there's nothing to show.
class _BucketBarChart extends StatelessWidget {
  const _BucketBarChart({
    required this.buckets,
    required this.size,
    required this.values,
    required this.colour,
    required this.unit,
    required this.emptyText,
    this.goal,
  });

  final List<_Bucket> buckets;
  final TrendBucketSize size;
  final List<double?> values;
  final Color colour;
  final String unit;
  final String emptyText;
  final double? goal;

  bool get _isEmpty => values.every((value) => value == null || value <= 0);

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
      ...values.whereType<double>(),
      ?goal,
    ].fold<double>(0, math.max);
    final maxY = _niceMax(maxValue);
    final count = buckets.length;
    // Every bar labelled for a week; otherwise first, middle and last so
    // labels never collide.
    final labelled = count <= 7
        ? {for (var i = 0; i < count; i++) i}
        : {0, (count - 1) ~/ 2, count - 1};

    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = (constraints.maxWidth - 44) / math.max(count, 1);
        final barWidth = (slot * 0.62).clamp(3.0, 22.0);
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
                  interval: 1,
                  getTitlesWidget: (value, meta) {
                    final index = value.round();
                    if (value != index.toDouble() ||
                        index < 0 ||
                        index >= count ||
                        !labelled.contains(index)) {
                      return const SizedBox.shrink();
                    }
                    final label = _axisLabel(buckets[index], size, count);
                    return SideTitleWidget(
                      meta: meta,
                      child: Text(
                        label,
                        style: _axisStyle.copyWith(
                          color: label == 'Today'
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
                  final value = values[group.x];
                  return BarTooltipItem(
                    '${_tooltipLabel(buckets[group.x], size)}\n',
                    AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 12,
                    ),
                    children: [
                      TextSpan(
                        text: value == null
                            ? 'Nothing recorded'
                            : '${CalorieBreakdownCard.formatCalories(value)} $unit',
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
              for (var i = 0; i < count; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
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
