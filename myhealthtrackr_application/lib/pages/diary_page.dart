import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/home_widget_sync.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/pages/barcode_scanner_page.dart';
import 'package:myhealthtrackr/pages/edit_meal_item_page.dart';
import 'package:myhealthtrackr/pages/food_search_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/nutrition_targets_service.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/themes/meal_visuals.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';
import 'package:myhealthtrackr/widgets/app_bottom_nav.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/barcode_scanner_symbol_icon.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/widgets/quick_foods_list.dart';
import 'package:myhealthtrackr/widgets/water_tracker_card.dart';

class DiaryPage extends StatefulWidget {
  const DiaryPage({super.key});

  static const routeName = '/diary';

  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends State<DiaryPage>
    with ReloadAfterOfflineSync<DiaryPage> {
  static Color get _mutedText => AppColours.textSubtle;

  final MealLoggingService _mealLoggingService = const MealLoggingService();
  final NutritionTargetsService _nutritionTargetsService =
      const NutritionTargetsService();
  final WaterService _waterService = const WaterService();
  final ScrollController _scrollController = ScrollController();
  final Set<String> _expandedMealGroupIds = <String>{};

  DateTime _selectedDate = DateTime.now();
  DiaryDayData? _dayData;
  WaterDayData? _waterData;
  NutritionTargets? _nutritionTargets;
  bool _hasLoadedDiary = false;
  bool _isLoading = true;
  bool _isCopying = false;
  String? _errorMessage;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasLoadedDiary) return;
    _hasLoadedDiary = true;
    _loadDiary();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColours.background,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _loadDiary,
            color: AppColours.primary,
            backgroundColor: AppColours.secondary,
            child: SingleChildScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTopBar(context),
                  const PendingSyncIndicator(padding: EdgeInsets.only(top: 16)),
                  const SizedBox(height: 18),
                  _buildDateSelector(),
                  const SizedBox(height: 20),
                  if (_isLoading)
                    _buildLoadingState()
                  else if (_errorMessage != null)
                    _buildErrorState()
                  else ...[
                    _buildSummaryCard(),
                    const SizedBox(height: 28),
                    AppSectionHeader(
                      title: 'Meals',
                      action: TextButton.icon(
                        onPressed: _isCopying
                            ? null
                            : () => _copyFromPreviousDay(),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColours.primary,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.content_copy_rounded, size: 16),
                        label: Text(
                          'Copy ${_previousDayLabel()}',
                          style: AppTextStyles.button.copyWith(
                            fontSize: 14,
                            color: AppColours.primary,
                          ),
                        ),
                      ),
                    ),
                    ..._buildMealSections(context),
                  ],
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: const AppBottomNav(current: AppTab.diary),
      ),
    );
  }

  @override
  void onOfflineLogsSynced() => _loadDiary();

  Future<void> _loadDiary() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final snapshot = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) async {
        final diaryFuture = _mealLoggingService.fetchDiaryDay(
          session: session,
          date: _selectedDate,
        );
        final targetsFuture = _fetchNutritionTargetsOrNull(session: session);
        final waterFuture = _waterService.fetchDay(
          session: session,
          date: _selectedDate,
        );

        final diary = await diaryFuture;
        final nutritionTargets = await targetsFuture;
        final water = await waterFuture;

        return _DiarySnapshot(
          diary: diary,
          nutritionTargets: nutritionTargets,
          water: water.withFallbackTarget(nutritionTargets?.recommendedWaterMl),
        );
      });

      if (!mounted) return;
      setState(() {
        _dayData = snapshot.diary;
        _waterData = snapshot.water;
        _nutritionTargets = snapshot.nutritionTargets;
        _isLoading = false;
      });
      HomeWidgetSync.instance.updateCalories(
        date: _selectedDate,
        eatenKcal: snapshot.diary.totalCalories,
        goalKcal: snapshot.nutritionTargets?.recommendedCaloriesKcal,
      );
      HomeWidgetSync.instance.updateWaterDay(snapshot.water);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Unable to load the diary for this date right now. Please try again.';
        _isLoading = false;
      });
    }
  }

  Future<NutritionTargets?> _fetchNutritionTargetsOrNull({
    required AuthSession session,
  }) async {
    try {
      return await _nutritionTargetsService.fetchNutritionTargets(
        session: session,
      );
    } on ApiFailure catch (error) {
      if (error.statusCode == 400 || error.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  Widget _buildTopBar(BuildContext context) {
    final weekStart = _startOfWeek(_selectedDate);
    final weekEnd = DateTime(
      weekStart.year,
      weekStart.month,
      weekStart.day + 6,
    );

    return AppPageHeader(
      subtitle: _formatWeekRangeLabel(weekStart, weekEnd),
      title: 'Diary',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppRoundIconButton(
            icon: AppIcons.chevronLeftRounded,
            tooltip: 'Previous week',
            size: 38,
            onPressed: () => _changeWeekBy(-1),
          ),
          const SizedBox(width: 8),
          AppRoundIconButton(
            icon: AppIcons.chevronRightRounded,
            tooltip: 'Next week',
            size: 38,
            onPressed: () => _changeWeekBy(1),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard() {
    final dayData = _dayData ?? DiaryDayData.empty(_selectedDate);
    final calorieGoal = _nutritionTargets?.recommendedCaloriesKcal;
    final sectionsByMeal = {
      for (final section in dayData.sections) section.mealType: section,
    };
    final mealSegments = MealLoggingService.calorieMealTypes
        .map((mealType) {
          final section =
              sectionsByMeal[mealType] ??
              DiaryMealSection(mealType: mealType, items: const []);
          return CalorieBreakdownSegment(
            label: mealType,
            calories: section.totalCalories,
            colour: MealVisuals.forType(mealType).accent,
          );
        })
        .toList(growable: false);

    return CalorieBreakdownCard(
      title: _buildCalorieBreakdownTitle(),
      caloriesConsumed: dayData.totalCalories,
      calorieGoal: calorieGoal,
      segments: mealSegments,
      stats: const [],
      helperText: _nutritionTargets == null
          ? 'Complete your health profile to get a daily calorie target.'
          : null,
    );
  }

  Widget _buildDateSelector() {
    final weekStart = _startOfWeek(_selectedDate);
    final weekDates = List<DateTime>.generate(
      7,
      (index) =>
          DateTime(weekStart.year, weekStart.month, weekStart.day + index),
      growable: false,
    );

    return Row(
      children: [
        for (final date in weekDates) Expanded(child: _buildWeekDayTile(date)),
      ],
    );
  }

  Widget _buildWeekDayTile(DateTime date) {
    final today = DateTime.now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final isSelected = _isSameCalendarDay(normalizedDate, _selectedDate);
    final isToday = _isSameCalendarDay(normalizedDate, normalizedToday);

    final Color numberColour = isSelected
        ? AppColours.onPrimary
        : isToday
        ? AppColours.primary
        : AppColours.textPrimary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: _fullDateLabel(normalizedDate),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _selectDate(date),
        child: Column(
          children: [
            Text(
              _shortWeekdayLabel(date).substring(0, 1),
              style: AppTextStyles.label.copyWith(
                color: AppColours.textSubtle,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? AppColours.primary : AppColours.transparent,
              ),
              child: Text(
                '${date.day}',
                style: AppTextStyles.body.copyWith(
                  color: numberColour,
                  fontWeight: isSelected || isToday
                      ? FontWeight.w700
                      : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 36),
      alignment: Alignment.center,
      child: CircularProgressIndicator(color: AppColours.primary),
    );
  }

  Widget _buildErrorState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColours.panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Unable to load diary',
            style: AppTextStyles.title.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _errorMessage ?? 'Something went wrong.',
            style: AppTextStyles.bodyMuted.copyWith(color: _mutedText),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _loadDiary,
            style: FilledButton.styleFrom(
              backgroundColor: AppColours.primary,
              foregroundColor: AppColours.onPrimary,
            ),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildMealSections(BuildContext context) {
    final sections =
        _dayData?.sections ?? DiaryDayData.empty(_selectedDate).sections;
    return [
      DecoratedBox(
        decoration: AppCard.decoration,
        child: Column(
          children: [
            for (final (index, section) in sections.indexed) ...[
              if (index > 0) Divider(height: 1, color: AppColours.panelBorder),
              _buildMealCard(context, section),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      WaterTrackerCard(
        data: _waterData ?? WaterDayData.empty(_selectedDate),
        onChanged: (water) {
          setState(() => _waterData = water);
          HomeWidgetSync.instance.updateWaterDay(water);
        },
      ),
    ];
  }

  Widget _buildMealCard(BuildContext context, DiaryMealSection section) {
    final meta = MealVisuals.forType(section.mealType);
    final displayEntries = _buildMealDisplayEntries(section);
    final hasItems = section.items.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconTile(icon: meta.icon, colour: meta.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      section.mealType,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      hasItems ? section.loggedSummary : 'Nothing logged',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: _mutedText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AppRoundIconButton(
                icon: Icons.add_rounded,
                tooltip: 'Add to ${section.mealType}',
                onPressed: () => _showAddOptions(section.mealType),
              ),
            ],
          ),
          if (hasItems) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 50),
              child: Column(
                children: [
                  for (final entry in displayEntries)
                    _buildMealDisplayEntry(entry),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showAddOptions(String mealType) async {
    var quickLogged = 0;
    var quickQueued = false;
    final quickMeals = <String>{};
    final action = await showModalBottomSheet<_AddAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColours.secondary,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final visual = MealVisuals.forType(mealType);
        Widget action(_AddAction value, Widget icon, String label) {
          return Expanded(
            child: _AddActionTile(
              icon: icon,
              label: label,
              onTap: () => Navigator.pop(sheetContext, value),
            ),
          );
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 16, 16),
                    child: Row(
                      children: [
                        AppIconTile(
                          icon: visual.icon,
                          colour: visual.accent,
                          size: 40,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Add to $mealType',
                                style: AppTextStyles.title.copyWith(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                _sheetDateLabel(),
                                style: AppTextStyles.bodyMuted.copyWith(
                                  color: AppColours.textSubtle,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AppRoundIconButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(sheetContext),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        action(
                          _AddAction.search,
                          const Icon(AppIcons.searchRounded, size: 24),
                          'Search',
                        ),
                        const SizedBox(width: 8),
                        action(
                          _AddAction.scan,
                          BarcodeScannerSymbolIcon(
                            size: 24,
                            color: AppColours.primary,
                          ),
                          'Scan',
                        ),
                        const SizedBox(width: 8),
                        action(
                          _AddAction.quickAdd,
                          const Icon(Icons.bolt_rounded, size: 24),
                          'Quick add',
                        ),
                        const SizedBox(width: 8),
                        action(
                          _AddAction.copy,
                          const Icon(Icons.content_copy_rounded, size: 22),
                          'Copy ${_previousDayLabel()}',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  QuickFoodsList(
                    mealType: mealType,
                    logDate: _selectedDate,
                    maxItems: 5,
                    onLogged: (food, outcome, loggedMeal) {
                      quickLogged++;
                      quickMeals.add(loggedMeal);
                      if (outcome == LogOutcome.queued) quickQueued = true;
                    },
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (quickLogged > 0) {
      if (quickQueued) {
        AppSnack.warning(
          context,
          offlineSavedMessage(
            quickLogged == 1 ? 'that food' : '$quickLogged foods',
          ),
          title: 'Saved offline',
        );
      } else {
        AppSnack.success(
          context,
          quickMeals.length > 1
              ? '$quickLogged items added.'
              : quickLogged == 1
              ? '1 item added to ${quickMeals.first}.'
              : '$quickLogged items added to ${quickMeals.first}.',
        );
      }
      await _loadDiary();
    }
    if (!mounted || action == null) return;
    switch (action) {
      case _AddAction.search:
        await _openSearchForMeal(mealType);
      case _AddAction.scan:
        await _openScannerForMeal(mealType);
      case _AddAction.quickAdd:
        await _promptQuickAdd(mealType);
      case _AddAction.copy:
        if (!_isCopying) await _copyFromPreviousDay(mealType: mealType);
    }
  }

  List<_DiaryMealDisplayEntry> _buildMealDisplayEntries(
    DiaryMealSection section,
  ) {
    final entries = <_DiaryMealDisplayEntry>[];
    final groupedItems = <String, List<DiaryMealItem>>{};

    for (final item in section.items) {
      final mealGroupId = item.mealGroupId;
      if (!item.isGroupedSavedMealItem || mealGroupId == null) {
        entries.add(_DiaryMealDisplayEntry.single(item));
        continue;
      }

      final existingGroup = groupedItems[mealGroupId];
      if (existingGroup == null) {
        final items = <DiaryMealItem>[item];
        groupedItems[mealGroupId] = items;
        entries.add(
          _DiaryMealDisplayEntry.group(
            _DiaryMealGroup(
              groupId: mealGroupId,
              groupName: item.mealGroupName!,
              items: items,
            ),
          ),
        );
        continue;
      }

      existingGroup.add(item);
    }

    return entries;
  }

  Widget _buildMealDisplayEntry(_DiaryMealDisplayEntry entry) {
    final item = entry.item;
    if (item != null) {
      return _buildMealItemRow(item);
    }

    final group = entry.group;
    if (group != null) {
      return _buildSavedMealGroupRow(group);
    }

    return const SizedBox.shrink();
  }

  Widget _buildMealItemRow(DiaryMealItem item) {
    final calories = item.calories;
    final caloriesLabel = calories == null
        ? '--'
        : CalorieBreakdownCard.formatCalories(calories);
    final servingSize = item.servingSize;
    final quantity = item.quantity;
    final details = <String>[
      if (quantity != null)
        '${quantity == quantity.roundToDouble() ? quantity.toStringAsFixed(0) : quantity.toStringAsFixed(1)} ×',
      if (servingSize != null && servingSize > 0) '${servingSize}g',
      if (item.isPending) 'Waiting to sync',
    ].join(' ');
    // Show the whole name, with the brand on its own line, instead of
    // cutting "Food (Brand)" off.
    final splitName = FoodProduct.splitLoggedName(item.name);

    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.chip),
      onTap: item.isPending ? null : () => _openEditMealItem(item),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            if (item.isPending) ...[
              Icon(
                Icons.cloud_upload_outlined,
                size: 16,
                color: AppColours.accentHydration,
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    splitName.name,
                    style: AppTextStyles.body.copyWith(fontSize: 15),
                  ),
                  if (splitName.brand != null)
                    Text(
                      splitName.brand!,
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: _mutedText,
                        fontSize: 13,
                      ),
                    ),
                  if (details.isNotEmpty)
                    Text(
                      details,
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: item.isPending
                            ? AppColours.accentHydration
                            : _mutedText,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              caloriesLabel,
              style: AppTextStyles.body.copyWith(
                color: _mutedText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 10),
          ],
        ),
      ),
    );
  }

  Widget _buildSavedMealGroupRow(_DiaryMealGroup group) {
    final isExpanded = _expandedMealGroupIds.contains(group.groupId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(AppRadii.chip),
          onTap: () {
            setState(() {
              if (isExpanded) {
                _expandedMealGroupIds.remove(group.groupId);
              } else {
                _expandedMealGroupIds.add(group.groupId);
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  AppIcons.restaurantMenuRounded,
                  color: _mutedText,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    group.groupName,
                    style: AppTextStyles.body.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  CalorieBreakdownCard.formatCalories(group.totalCalories),
                  style: AppTextStyles.body.copyWith(
                    color: _mutedText,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Icon(
                  isExpanded
                      ? AppIcons.expandLessRounded
                      : AppIcons.expandMoreRounded,
                  color: _mutedText,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        if (isExpanded)
          Padding(
            padding: const EdgeInsets.only(left: 22),
            child: Column(
              children: [
                for (final item in group.items) _buildMealItemRow(item),
              ],
            ),
          ),
      ],
    );
  }

  String _sheetDateLabel() {
    final today = DateTime.now();
    if (_isSameCalendarDay(_selectedDate, today)) return 'Today';
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    if (_isSameCalendarDay(_selectedDate, yesterday)) return 'Yesterday';
    const months = [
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
    return '${_shortWeekdayLabel(_selectedDate)} ${_selectedDate.day} '
        '${months[_selectedDate.month - 1]}';
  }

  DateTime get _previousDay =>
      DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day - 1);

  String _previousDayLabel() {
    final today = DateTime.now();
    if (_isSameCalendarDay(_selectedDate, today)) return 'yesterday';
    return _shortWeekdayLabel(_previousDay);
  }

  Future<void> _copyFromPreviousDay({String? mealType}) async {
    final sourceDay = _previousDay;
    final sourceLabel = _previousDayLabel();

    if (mealType == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColours.secondary,
          title: Text(
            'Copy ${sourceLabel == 'yesterday' ? "yesterday's" : "$sourceLabel's"} meals?',
            style: AppTextStyles.title.copyWith(
              color: AppColours.onDark,
              fontSize: 20,
            ),
          ),
          content: Text(
            'Everything logged for breakfast, lunch, dinner and snacks on '
            '${_fullDateLabel(sourceDay)} will be added to '
            '${_fullDateLabel(_selectedDate)}. Water is not copied.',
            style: AppTextStyles.bodyMuted.copyWith(color: _mutedText),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'Cancel',
                style: AppTextStyles.button.copyWith(
                  color: AppColours.textMuted,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColours.primary,
                foregroundColor: AppColours.onPrimary,
              ),
              child: const Text('Copy'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _isCopying = true);
    try {
      final copied = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _mealLoggingService.copyDiaryEntries(
          session: session,
          sourceDay: sourceDay,
          targetDay: _selectedDate,
          mealType: mealType,
        );
      });
      if (!mounted) return;
      final itemLabel = copied == 1 ? 'item' : 'items';
      AppSnack.success(
        context,
        mealType == null
            ? 'Copied $copied $itemLabel from $sourceLabel.'
            : 'Copied $copied $itemLabel into $mealType.',
      );
      await _loadDiary();
    } on ApiFailure catch (error) {
      if (!mounted) return;
      AppSnack.error(
        context,
        error.statusCode == 404
            ? 'Nothing was logged ${mealType == null ? '' : 'for ${mealType.toLowerCase()} '}${sourceLabel == 'yesterday' ? 'yesterday' : 'on $sourceLabel'}.'
            : error.message,
      );
    } catch (_) {
      if (!mounted) return;
      AppSnack.error(context, 'Unable to copy right now. Please try again.');
    } finally {
      if (mounted) setState(() => _isCopying = false);
    }
  }

  Future<void> _promptQuickAdd(String mealType) async {
    final result = await showDialog<_QuickAddValues>(
      context: context,
      builder: (dialogContext) => _QuickAddDialog(mealType: mealType),
    );
    if (result == null || !mounted) return;

    try {
      final outcome = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _mealLoggingService.quickAddCalories(
          session: session,
          mealType: mealType,
          calories: result.calories,
          protein: result.protein,
          carbs: result.carbs,
          fat: result.fat,
          label: result.label,
          logDate: _selectedDate,
        );
      });
      if (!mounted) return;
      if (outcome == LogOutcome.queued) {
        AppSnack.warning(
          context,
          offlineSavedMessage('${_formatMetric(result.calories)} kcal'),
          title: 'Saved offline',
        );
      } else {
        AppSnack.success(
          context,
          'Added ${_formatMetric(result.calories)} kcal to $mealType.',
        );
      }
      await _loadDiary();
    } on ApiFailure catch (error) {
      if (!mounted) return;
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      AppSnack.error(context, 'Unable to quick add right now.');
    }
  }

  Future<void> _openScannerForMeal(String? mealType) async {
    final selectedMealType = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (context) => BarcodeScannerPage(
          initialMealType: mealType,
          logDate: _selectedDate,
        ),
      ),
    );

    if (!mounted) return;
    if (selectedMealType != null && selectedMealType.trim().isNotEmpty) {
      AppSnack.success(context, 'Item added to $selectedMealType.');
    }
    await _loadDiary();
  }

  Future<void> _openSearchForMeal(String mealType) async {
    final navigator = Navigator.of(context);
    final selection = await navigator.push<FoodSearchSelection>(
      MaterialPageRoute<FoodSearchSelection>(
        builder: (context) => FoodSearchPage(
          initialMealType: mealType,
          showSavedMealsTab: true,
          openProductDetailsOnSelect: true,
          openSavedMealLogOnSelect: true,
          logDate: _selectedDate,
        ),
      ),
    );

    if (!mounted) return;

    if (selection?.openBarcodeScanner == true) {
      await _openScannerForMeal(mealType);
      return;
    }

    final loggedMealType = selection?.loggedMealType;
    if (loggedMealType != null && loggedMealType.trim().isNotEmpty) {
      AppSnack.success(context, 'Item added to $loggedMealType.');
    }
    // Recent foods can be logged straight from the search page, so refresh
    // whenever it closes.
    await _loadDiary();
  }

  Future<void> _openEditMealItem(DiaryMealItem item) async {
    if (item.isPending) {
      AppSnack.show(
        context,
        'This item is waiting to sync. You can edit it once it has synced.',
      );
      return;
    }
    final result = await Navigator.of(context).push<EditMealItemResult>(
      MaterialPageRoute<EditMealItemResult>(
        builder: (context) =>
            EditMealItemPage(item: item, logDate: _selectedDate),
      ),
    );

    if (result == null || !mounted) return;
    await _loadDiary();
    if (!mounted) return;

    switch (result) {
      case EditMealItemResult.updated:
        AppSnack.success(context, 'Item updated.');
      case EditMealItemResult.deleted:
        AppSnack.success(context, 'Item removed from diary.');
    }
  }

  Future<void> _changeWeekBy(int weeks) async {
    setState(() {
      _selectedDate = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day + (weeks * 7),
      );
    });
    await _loadDiary();
  }

  Future<void> _selectDate(DateTime date) async {
    if (_isSameCalendarDay(date, _selectedDate)) return;

    setState(() {
      _selectedDate = DateTime(date.year, date.month, date.day);
    });
    await _loadDiary();
  }

  String _buildCalorieBreakdownTitle() {
    final today = DateTime.now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedSelected = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );

    if (_isSameCalendarDay(normalizedSelected, normalizedToday)) {
      return "Today's calories";
    }

    return "${_weekdayLabel(normalizedSelected)} ${_ordinalDay(normalizedSelected.day)}";
  }

  String _formatWeekRangeLabel(DateTime start, DateTime end) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    if (start.year == end.year && start.month == end.month) {
      return '${start.day}–${end.day} ${months[start.month - 1]}';
    }

    if (start.year == end.year) {
      return '${start.day} ${months[start.month - 1]} – ${end.day} ${months[end.month - 1]}';
    }

    return '${start.day} ${months[start.month - 1]} ${start.year} – ${end.day} ${months[end.month - 1]} ${end.year}';
  }

  String _shortWeekdayLabel(DateTime date) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return weekdays[date.weekday - 1];
  }

  DateTime _startOfWeek(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    return normalized.subtract(Duration(days: normalized.weekday - 1));
  }

  String _fullDateLabel(DateTime date) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    final weekday = weekdays[date.weekday - 1];
    final month = months[date.month - 1];
    return '$weekday, $month ${date.day}';
  }

  String _weekdayLabel(DateTime date) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return weekdays[date.weekday - 1];
  }

  String _ordinalDay(int day) {
    final remainderHundred = day % 100;
    if (remainderHundred >= 11 && remainderHundred <= 13) {
      return '${day}th';
    }

    return switch (day % 10) {
      1 => '${day}st',
      2 => '${day}nd',
      3 => '${day}rd',
      _ => '${day}th',
    };
  }

  bool _isSameCalendarDay(DateTime left, DateTime right) {
    return left.year == right.year &&
        left.month == right.month &&
        left.day == right.day;
  }

  static String _formatMetric(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }

    return value.toStringAsFixed(1);
  }
}

enum _AddAction { search, scan, quickAdd, copy }

/// One of the + sheet's ways to add food, as a square tile.
class _AddActionTile extends StatelessWidget {
  const _AddActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: AppColours.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.inner),
          onTap: onTap,
          child: SizedBox(
            height: 84,
            child: Column(
              // Icons line up across tiles even when a label wraps.
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                IconTheme(
                  data: IconThemeData(color: AppColours.primary),
                  child: icon,
                ),
                const SizedBox(height: 6),
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                        fontSize: 13,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

class _DiarySnapshot {
  const _DiarySnapshot({
    required this.diary,
    required this.nutritionTargets,
    required this.water,
  });

  final DiaryDayData diary;
  final NutritionTargets? nutritionTargets;
  final WaterDayData water;
}

class _DiaryMealDisplayEntry {
  const _DiaryMealDisplayEntry.single(this.item) : group = null;
  const _DiaryMealDisplayEntry.group(this.group) : item = null;

  final DiaryMealItem? item;
  final _DiaryMealGroup? group;
}

class _DiaryMealGroup {
  const _DiaryMealGroup({
    required this.groupId,
    required this.groupName,
    required this.items,
  });

  final String groupId;
  final String groupName;
  final List<DiaryMealItem> items;

  double get totalCalories =>
      items.fold<double>(0, (sum, item) => sum + (item.calories ?? 0));
}

class _QuickAddValues {
  const _QuickAddValues({
    required this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.label,
  });

  final double calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final String? label;
}

class _QuickAddDialog extends StatefulWidget {
  const _QuickAddDialog({required this.mealType});

  final String mealType;

  @override
  State<_QuickAddDialog> createState() => _QuickAddDialogState();
}

class _QuickAddDialogState extends State<_QuickAddDialog> {
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _label = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final controller in [_calories, _protein, _carbs, _fat, _label]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _parse(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.'));

  void _submit() {
    final calories = _parse(_calories);
    if (calories == null || calories <= 0) {
      setState(() => _error = 'Enter the calories to add.');
      return;
    }
    Navigator.of(context).pop(
      _QuickAddValues(
        calories: calories,
        protein: _parse(_protein),
        carbs: _parse(_carbs),
        fat: _parse(_fat),
        label: _label.text,
      ),
    );
  }

  InputDecoration _decoration(String label, {String? suffix, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      labelStyle: AppTextStyles.bodyMuted.copyWith(
        color: AppColours.textSubtle,
        fontSize: 14,
      ),
      hintStyle: AppTextStyles.bodyMuted.copyWith(color: AppColours.textSubtle),
      suffixStyle: AppTextStyles.body.copyWith(
        color: AppColours.textMuted,
        fontWeight: FontWeight.w700,
      ),
      filled: true,
      fillColor: AppColours.background.withValues(alpha: 0.65),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColours.borderLight),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColours.primary),
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    String suffix = 'g',
    bool autofocus = false,
  }) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      style: TextStyle(
        fontFamily: AppTextStyles.fontFamily,
        color: AppColours.onDark,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
      decoration: _decoration(label, suffix: suffix),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColours.secondary,
      title: Text(
        'Quick add to ${widget.mealType}',
        style: AppTextStyles.title.copyWith(
          color: AppColours.onDark,
          fontSize: 22,
        ),
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _numberField(
              _calories,
              'Calories',
              suffix: 'kcal',
              autofocus: true,
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.danger,
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _numberField(_protein, 'Protein')),
                const SizedBox(width: 8),
                Expanded(child: _numberField(_carbs, 'Carbs')),
                const SizedBox(width: 8),
                Expanded(child: _numberField(_fat, 'Fat')),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _label,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: TextStyle(
                fontFamily: AppTextStyles.fontFamily,
                color: AppColours.onDark,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
              decoration: _decoration(
                'Label (optional)',
                hint: 'e.g. Office cake',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Macros are optional. Labelled entries show up in your recent foods.',
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: AppTextStyles.button.copyWith(color: AppColours.textMuted),
          ),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColours.primary,
            foregroundColor: AppColours.onPrimary,
          ),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
