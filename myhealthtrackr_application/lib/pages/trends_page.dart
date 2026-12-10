import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/trends_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

const _caloriesColour = AppColours.accentMeal;
const _proteinColour = AppColours.accentProtein;
const _carbsColour = AppColours.accentSleep;
const _fatColour = AppColours.accentFat;
const _waterColour = AppColours.accentHydration;

/// Calories, macros and water over a chosen period, against the user's
/// targets.
class TrendsPage extends StatefulWidget {
  const TrendsPage({super.key, this.trendsService = const TrendsService()});

  final TrendsService trendsService;

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

class _TrendsPageState extends State<TrendsPage> {
  TrendRange _range = TrendRange.week;
  TrendsData? _data;
  bool _isLoading = true;
  String? _errorMessage;
  bool _hasLoaded = false;
  int _requestId = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasLoaded) return;
    _hasLoaded = true;
    _load();
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    final range = _range;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final data = await AuthScope.of(context).withAuthenticatedSession(
        (session) =>
            widget.trendsService.fetchTrends(session: session, range: range),
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _data = data;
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
        _errorMessage = 'Unable to load trends: $error';
      });
    }
  }

  void _selectRange(TrendRange range) {
    if (range == _range) return;
    setState(() {
      _range = range;
      _data = null;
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
          child: TrendsView(
            range: _range,
            data: _data,
            isLoading: _isLoading,
            errorMessage: _errorMessage,
            onRangeChanged: _selectRange,
            onRetry: _load,
            onBack: () => Navigator.of(context).pop(),
          ),
        ),
      ),
    );
  }
}

/// The Trends screen's content, separate from loading so it can be tested.
class TrendsView extends StatelessWidget {
  const TrendsView({
    super.key,
    required this.range,
    required this.data,
    required this.onRangeChanged,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
    this.onBack,
  });

  final TrendRange range;
  final TrendsData? data;
  final bool isLoading;
  final String? errorMessage;
  final ValueChanged<TrendRange> onRangeChanged;
  final VoidCallback? onRetry;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final data = this.data;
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
        _Header(onBack: onBack),
        const SizedBox(height: 18),
        _RangeSelector(selected: range, onChanged: onRangeChanged),
        const SizedBox(height: 18),
        if (errorMessage != null)
          _MessageCard(
            icon: AppIcons.cloudOffRounded,
            message: errorMessage!,
            actionLabel: 'Try again',
            onAction: onRetry,
          )
        else if (data == null || isLoading && data.days.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          ..._buildContent(data),
      ],
    );
  }

  List<Widget> _buildContent(TrendsData data) {
    final buckets = bucketTrendDays(data.days, range.bucketSize);
    final summary = data.summary;
    final targets = data.targets;
    final per = switch (range.bucketSize) {
      TrendBucketSize.day => 'Daily totals',
      TrendBucketSize.week => 'Weekly averages per logged day',
      TrendBucketSize.month => 'Monthly averages per logged day',
    };

    if (summary.daysFoodLogged == 0 && summary.daysWaterLogged == 0) {
      return [
        _MessageCard(
          icon: AppIcons.queryStatsRounded,
          message:
              'Nothing logged in the last ${range.label.toLowerCase()} yet. '
              'Log meals and water and your trends will show up here.',
        ),
      ];
    }

    return [
      _GoalDaysCard(summary: summary, targets: targets),
      const SizedBox(height: 16),
      _AveragesCard(summary: summary, targets: targets),
      const SizedBox(height: 16),
      _ChartCard(
        title: 'Calories',
        subtitle: per,
        icon: AppIcons.localFireDepartmentRounded,
        colour: _caloriesColour,
        legend: targets.caloriesKcal == null
            ? null
            : [
                _LegendItem(
                  colour: AppColours.onDark,
                  label: 'Target ${_formatWhole(targets.caloriesKcal!)} kcal',
                  dashed: true,
                ),
              ],
        child: _BarTrendChart(
          buckets: buckets,
          bucketSize: range.bucketSize,
          values: [for (final b in buckets) b.averageCaloriesKcal],
          target: targets.caloriesKcal,
          colour: _caloriesColour,
          unit: 'kcal',
        ),
      ),
      const SizedBox(height: 16),
      _ChartCard(
        title: 'Macros',
        subtitle: '$per, dashed lines are targets',
        icon: AppIcons.restaurantMenuRounded,
        colour: _proteinColour,
        legend: const [
          _LegendItem(colour: _proteinColour, label: 'Protein'),
          _LegendItem(colour: _carbsColour, label: 'Carbs'),
          _LegendItem(colour: _fatColour, label: 'Fat'),
        ],
        child: _MacroTrendChart(
          buckets: buckets,
          bucketSize: range.bucketSize,
          targets: targets,
        ),
      ),
      const SizedBox(height: 16),
      _ChartCard(
        title: 'Water',
        subtitle: per,
        icon: AppIcons.waterDropRounded,
        colour: _waterColour,
        legend: targets.waterMl == null
            ? null
            : [
                _LegendItem(
                  colour: AppColours.onDark,
                  label: 'Target ${_formatWater(targets.waterMl!.toDouble())}',
                  dashed: true,
                ),
              ],
        child: _BarTrendChart(
          buckets: buckets,
          bucketSize: range.bucketSize,
          values: [for (final b in buckets) b.averageWaterMl],
          target: targets.waterMl?.toDouble(),
          colour: _waterColour,
          unit: 'ml',
        ),
      ),
      const SizedBox(height: 16),
      _WeeklyAveragesCard(
        weeks: bucketTrendDays(data.days, TrendBucketSize.week),
      ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (onBack != null) ...[
          Semantics(
            button: true,
            label: 'Back',
            child: GestureDetector(
              onTap: onBack,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColours.secondary.withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColours.borderLight),
                ),
                child: const Icon(
                  AppIcons.arrowBackRounded,
                  color: AppColours.onDark,
                  size: 26,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Trends',
                style: AppTextStyles.title.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Calories, macros and water against your targets.',
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RangeSelector extends StatelessWidget {
  const _RangeSelector({required this.selected, required this.onChanged});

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
              key: ValueKey('trend-range-${range.name}'),
              label: Text(range.label),
              selected: range == selected,
              onSelected: (_) => onChanged(range),
              showCheckmark: false,
              backgroundColor: AppColours.secondary,
              selectedColor: AppColours.primary,
              side: BorderSide(
                color: range == selected
                    ? AppColours.primary
                    : AppColours.borderLight,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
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

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColours.secondary.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColours.panelBorder),
        boxShadow: const [
          BoxShadow(
            color: AppColours.shadowSoft,
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _PanelTitle extends StatelessWidget {
  const _PanelTitle({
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
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: colour.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: colour, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.title.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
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

class _GoalDaysCard extends StatelessWidget {
  const _GoalDaysCard({required this.summary, required this.targets});

  final TrendSummary summary;
  final TrendTargets targets;

  @override
  Widget build(BuildContext context) {
    final total = summary.totalDays;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PanelTitle(
            title: 'Days on target',
            subtitle: 'Food logged on ${summary.daysFoodLogged} of $total days',
            icon: AppIcons.flagRounded,
            colour: AppColours.accentLime,
          ),
          const SizedBox(height: 16),
          _GoalRow(
            label: 'Calories',
            detail: 'within 10% of target',
            hit: summary.daysCalorieGoalHit,
            total: total,
            colour: _caloriesColour,
            hasTarget: targets.caloriesKcal != null,
          ),
          const SizedBox(height: 12),
          _GoalRow(
            label: 'Protein',
            detail: 'target reached',
            hit: summary.daysProteinGoalHit,
            total: total,
            colour: _proteinColour,
            hasTarget: targets.proteinG != null,
          ),
          const SizedBox(height: 12),
          _GoalRow(
            label: 'Water',
            detail: 'target reached',
            hit: summary.daysWaterGoalHit,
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
    required this.detail,
    required this.hit,
    required this.total,
    required this.colour,
    required this.hasTarget,
  });

  final String label;
  final String detail;
  final int hit;
  final int total;
  final Color colour;
  final bool hasTarget;

  @override
  Widget build(BuildContext context) {
    final progress = total == 0 ? 0.0 : hit / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              label,
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                hasTarget ? detail : 'no target set',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontWeight: FontWeight.w500,
                  fontSize: 12,
                ),
              ),
            ),
            Text(
              hasTarget ? '$hit / $total days' : '–',
              style: AppTextStyles.label.copyWith(fontSize: 14),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: hasTarget ? progress : 0,
            minHeight: 8,
            color: colour,
            backgroundColor: AppColours.surfaceTrack,
          ),
        ),
      ],
    );
  }
}

class _AveragesCard extends StatelessWidget {
  const _AveragesCard({required this.summary, required this.targets});

  final TrendSummary summary;
  final TrendTargets targets;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _AverageTile(
        label: 'Calories',
        value: _formatOptional(summary.averageCaloriesKcal, 'kcal'),
        target: _formatOptional(targets.caloriesKcal, 'kcal'),
        colour: _caloriesColour,
      ),
      _AverageTile(
        label: 'Water',
        value: summary.averageWaterMl == null
            ? '–'
            : _formatWater(summary.averageWaterMl!),
        target: targets.waterMl == null
            ? null
            : _formatWater(targets.waterMl!.toDouble()),
        colour: _waterColour,
      ),
      _AverageTile(
        label: 'Protein',
        value: _formatOptional(summary.averageProteinG, 'g'),
        target: _formatOptional(targets.proteinG, 'g'),
        colour: _proteinColour,
      ),
      _AverageTile(
        label: 'Carbs',
        value: _formatOptional(summary.averageCarbsG, 'g'),
        target: _formatOptional(targets.carbsG, 'g'),
        colour: _carbsColour,
      ),
      _AverageTile(
        label: 'Fat',
        value: _formatOptional(summary.averageFatG, 'g'),
        target: _formatOptional(targets.fatG, 'g'),
        colour: _fatColour,
      ),
    ];

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PanelTitle(
            title: 'Daily averages',
            subtitle: 'Per logged day',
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
  });

  final String label;
  final String value;
  final String? target;
  final Color colour;

  @override
  Widget build(BuildContext context) {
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
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Text(
            target == null || target == '–' ? 'No target' : 'Target $target',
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

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colour,
    required this.child,
    this.legend,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color colour;
  final Widget child;
  final List<_LegendItem>? legend;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PanelTitle(
            title: title,
            subtitle: subtitle,
            icon: icon,
            colour: colour,
          ),
          if (legend != null) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 14, runSpacing: 6, children: legend!),
          ],
          const SizedBox(height: 14),
          SizedBox(height: 200, child: child),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.colour,
    required this.label,
    this.dashed = false,
  });

  final Color colour;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dashed)
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: 4,
                  height: 2,
                  margin: const EdgeInsets.only(right: 2),
                  color: colour.withValues(alpha: 0.7),
                ),
            ],
          )
        else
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

class _BarTrendChart extends StatelessWidget {
  const _BarTrendChart({
    required this.buckets,
    required this.bucketSize,
    required this.values,
    required this.target,
    required this.colour,
    required this.unit,
  });

  final List<TrendBucket> buckets;
  final TrendBucketSize bucketSize;
  final List<double?> values;
  final double? target;
  final Color colour;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final maxValue = [
      ...values.whereType<double>(),
      ?target,
    ].fold<double>(0, math.max);
    final maxY = _niceMax(maxValue);

    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = (constraints.maxWidth - 44) / math.max(buckets.length, 1);
        final barWidth = (slot * 0.62).clamp(3.0, 22.0);
        return BarChart(
          BarChartData(
            maxY: maxY,
            minY: 0,
            alignment: BarChartAlignment.spaceAround,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: maxY / 4,
              getDrawingHorizontalLine: (_) => FlLine(
                color: AppColours.dividerLight.withValues(alpha: 0.6),
                strokeWidth: 1,
              ),
            ),
            titlesData: _titles(buckets, bucketSize, maxY),
            extraLinesData: ExtraLinesData(
              horizontalLines: [
                if (target != null)
                  HorizontalLine(
                    y: target!,
                    color: AppColours.onDark.withValues(alpha: 0.7),
                    strokeWidth: 1.4,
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
                    '${_tooltipLabel(buckets[group.x], bucketSize)}\n',
                    AppTextStyles.label.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 12,
                    ),
                    children: [
                      TextSpan(
                        text: value == null
                            ? 'Nothing logged'
                            : '${_formatWhole(value)} $unit',
                        style: AppTextStyles.label.copyWith(
                          color: colour,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            barGroups: [
              for (var i = 0; i < buckets.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: values[i] ?? 0,
                      width: barWidth,
                      color: colour,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(math.min(barWidth / 2, 6)),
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

class _MacroTrendChart extends StatelessWidget {
  const _MacroTrendChart({
    required this.buckets,
    required this.bucketSize,
    required this.targets,
  });

  final List<TrendBucket> buckets;
  final TrendBucketSize bucketSize;
  final TrendTargets targets;

  @override
  Widget build(BuildContext context) {
    final series = <(String, Color, List<double?>, double?)>[
      (
        'Protein',
        _proteinColour,
        [for (final b in buckets) b.averageProteinG],
        targets.proteinG,
      ),
      (
        'Carbs',
        _carbsColour,
        [for (final b in buckets) b.averageCarbsG],
        targets.carbsG,
      ),
      (
        'Fat',
        _fatColour,
        [for (final b in buckets) b.averageFatG],
        targets.fatG,
      ),
    ];
    final maxValue = [
      for (final s in series) ...[...s.$3.whereType<double>(), ?s.$4],
    ].fold<double>(0, math.max);
    final maxY = _niceMax(maxValue);
    final showDots = buckets.length <= 31;

    return LineChart(
      LineChartData(
        minX: buckets.length == 1 ? -1 : 0,
        maxX: buckets.length == 1 ? 1 : (buckets.length - 1).toDouble(),
        minY: 0,
        maxY: maxY,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: maxY / 4,
          getDrawingHorizontalLine: (_) => FlLine(
            color: AppColours.dividerLight.withValues(alpha: 0.6),
            strokeWidth: 1,
          ),
        ),
        titlesData: _titles(buckets, bucketSize, maxY),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            for (final s in series)
              if (s.$4 != null)
                HorizontalLine(
                  y: s.$4!,
                  color: s.$2.withValues(alpha: 0.55),
                  strokeWidth: 1.2,
                  dashArray: const [6, 4],
                ),
          ],
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppColours.background,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (spots) => [
              for (var i = 0; i < spots.length; i++)
                LineTooltipItem(
                  i == 0
                      ? '${_tooltipLabel(buckets[spots[i].x.round()], bucketSize)}\n'
                      : '',
                  AppTextStyles.label.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 12,
                  ),
                  children: [
                    TextSpan(
                      text:
                          '${series[spots[i].barIndex].$1} ${_formatWhole(spots[i].y)} g',
                      style: AppTextStyles.label.copyWith(
                        color: series[spots[i].barIndex].$2,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        lineBarsData: [
          for (final s in series)
            LineChartBarData(
              spots: [
                for (var i = 0; i < buckets.length; i++)
                  s.$3[i] == null
                      ? FlSpot.nullSpot
                      : FlSpot(i.toDouble(), s.$3[i]!),
              ],
              color: s.$2,
              barWidth: 2.5,
              isCurved: false,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: showDots,
                getDotPainter: (spot, percent, bar, index) =>
                    FlDotCirclePainter(
                      radius: 2.5,
                      color: s.$2,
                      strokeWidth: 0,
                    ),
              ),
            ),
        ],
      ),
      duration: const Duration(milliseconds: 200),
    );
  }
}

class _WeeklyAveragesCard extends StatefulWidget {
  const _WeeklyAveragesCard({required this.weeks});

  final List<TrendBucket> weeks;

  @override
  State<_WeeklyAveragesCard> createState() => _WeeklyAveragesCardState();
}

class _WeeklyAveragesCardState extends State<_WeeklyAveragesCard> {
  static const _collapsedCount = 6;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final newestFirst = widget.weeks.reversed.toList(growable: false);
    final visible = _showAll
        ? newestFirst
        : newestFirst.take(_collapsedCount).toList(growable: false);

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PanelTitle(
            title: 'Weekly averages',
            subtitle: 'Per logged day, newest first',
            icon: AppIcons.calendarMonthRounded,
            colour: AppColours.accentPink,
          ),
          const SizedBox(height: 10),
          for (final week in visible) _WeekRow(week: week),
          if (newestFirst.length > _collapsedCount)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(
                  _showAll
                      ? 'Show fewer'
                      : 'Show all ${newestFirst.length} weeks',
                  style: AppTextStyles.label.copyWith(
                    color: AppColours.primary,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.week});

  final TrendBucket week;

  @override
  Widget build(BuildContext context) {
    final muted = AppTextStyles.label.copyWith(
      color: AppColours.textSubtle,
      fontWeight: FontWeight.w500,
      fontSize: 12,
    );
    final calories = week.averageCaloriesKcal;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColours.dividerLight)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatRange(week.start, week.end),
                  style: AppTextStyles.label.copyWith(fontSize: 14),
                ),
                const SizedBox(height: 2),
                Text(
                  week.hasFood
                      ? 'P ${_formatWhole(week.averageProteinG!)}g · '
                            'C ${_formatWhole(week.averageCarbsG!)}g · '
                            'F ${_formatWhole(week.averageFatG!)}g'
                      : 'No food logged',
                  style: muted,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                calories == null ? '–' : '${_formatWhole(calories)} kcal',
                style: AppTextStyles.label.copyWith(
                  color: _caloriesColour,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                week.hasWater
                    ? '${_formatWater(week.averageWaterMl!)} water'
                    : 'No water logged',
                style: muted,
              ),
            ],
          ),
        ],
      ),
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
    return _Panel(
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
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: AppColours.primary,
              ),
              child: Text(actionLabel!, style: AppTextStyles.button),
            ),
          ],
        ],
      ),
    );
  }
}

FlTitlesData _titles(
  List<TrendBucket> buckets,
  TrendBucketSize bucketSize,
  double maxY,
) {
  // Label the first, middle and last points so labels never collide.
  final labelled = <int>{
    0,
    if (buckets.length > 2) (buckets.length - 1) ~/ 2,
    buckets.length - 1,
  };
  return FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 40,
        interval: maxY / 4,
        getTitlesWidget: (value, meta) {
          if (value == meta.max && value != maxY) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(
              _formatAxis(value),
              style: AppTextStyles.label.copyWith(
                color: AppColours.textSubtle,
                fontWeight: FontWeight.w500,
                fontSize: 11,
              ),
            ),
          );
        },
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
              index >= buckets.length ||
              !labelled.contains(index)) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(
              _axisLabel(buckets[index], bucketSize),
              style: AppTextStyles.label.copyWith(
                color: AppColours.textSubtle,
                fontWeight: FontWeight.w500,
                fontSize: 11,
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// An axis maximum a little above [value] that splits into four round
/// steps, so every grid line has a tidy label.
double _niceMax(double value) {
  if (value <= 0) return 100;
  final rawStep = value * 1.1 / 4;
  final magnitude = math
      .pow(10, (math.log(rawStep) / math.ln10).floor())
      .toDouble();
  for (final step in const [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0]) {
    if (step * magnitude >= rawStep) return 4 * step * magnitude;
  }
  return 40 * magnitude;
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

String _formatDay(DateTime value) => '${value.day} ${_months[value.month - 1]}';

String _formatRange(DateTime start, DateTime end) {
  if (start == end) return _formatDay(start);
  if (start.month == end.month) {
    return '${start.day}–${end.day} ${_months[end.month - 1]}';
  }
  return '${_formatDay(start)} – ${_formatDay(end)}';
}

String _axisLabel(TrendBucket bucket, TrendBucketSize size) => switch (size) {
  TrendBucketSize.day || TrendBucketSize.week => _formatDay(bucket.start),
  TrendBucketSize.month =>
    "${_months[bucket.start.month - 1]} '${(bucket.start.year % 100).toString().padLeft(2, '0')}",
};

String _tooltipLabel(TrendBucket bucket, TrendBucketSize size) =>
    switch (size) {
      TrendBucketSize.day => _formatDay(bucket.start),
      TrendBucketSize.week => _formatRange(bucket.start, bucket.end),
      TrendBucketSize.month =>
        '${_months[bucket.start.month - 1]} ${bucket.start.year}',
    };

String _formatAxis(double value) {
  if (value >= 1000) {
    final thousands = value / 1000;
    return thousands == thousands.roundToDouble()
        ? '${thousands.toStringAsFixed(0)}k'
        : '${thousands.toStringAsFixed(1)}k';
  }
  return value.round().toString();
}

String _formatWhole(double value) {
  final digits = value.round().abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String _formatOptional(double? value, String unit) =>
    value == null ? '–' : '${_formatWhole(value)} $unit';

String _formatWater(double ml) {
  if (ml >= 1000) {
    return '${(ml / 1000).toStringAsFixed(1)} L';
  }
  return '${ml.round()} ml';
}
