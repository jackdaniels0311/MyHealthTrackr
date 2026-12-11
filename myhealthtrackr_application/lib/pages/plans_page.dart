import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/meal_recommendation_setup_page.dart';
import 'package:myhealthtrackr/pages/saved_meal_detail_page.dart';
import 'package:myhealthtrackr/pages/saved_meal_editor_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/saved_meals_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/meal_visuals.dart';
import 'package:myhealthtrackr/widgets/app_bottom_nav.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/favourite_foods_section.dart';

class PlansPage extends StatefulWidget {
  const PlansPage({super.key});

  static const routeName = '/plans';

  @override
  State<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<PlansPage> {
  static const Color _panelBorder = AppColours.panelBorder;
  static const Color _mutedText = AppColours.textSubtle;

  final SavedMealsService _savedMealsService = const SavedMealsService();
  final GlobalKey<FavouriteFoodsSectionState> _favouritesKey =
      GlobalKey<FavouriteFoodsSectionState>();
  bool _hasLoadedPlans = false;
  bool _isLoading = true;
  String? _errorMessage;
  List<SavedMealData> _meals = const [];
  String _selectedMealType = MealLoggingService.calorieMealTypes.first;
  _PlansTab _selectedPlansTab = _PlansTab.savedMeals;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasLoadedPlans) return;
    _hasLoadedPlans = true;
    _loadPlans();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = 140.0 + MediaQuery.paddingOf(context).bottom;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColours.background,
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: RefreshIndicator(
                color: AppColours.primary,
                onRefresh: () => Future.wait<void>([
                  _loadPlans(),
                  if (_favouritesKey.currentState != null)
                    _favouritesKey.currentState!.reload(),
                ]),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: EdgeInsets.fromLTRB(22, 18, 22, bottomPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildTopBar(),
                      const SizedBox(height: 24),
                      _buildMealPlanSection(),
                      const SizedBox(height: 28),
                      _buildPlansTabBar(),
                      const SizedBox(height: 16),
                      if (_selectedPlansTab == _PlansTab.savedMeals)
                        ..._buildSavedMealsTab()
                      else
                        FavouriteFoodsSection(
                          key: _favouritesKey,
                          showHeader: false,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: const AppBottomNav(current: AppTab.plans),
      ),
    );
  }

  /// Saved meals and Favourite foods share the space below Meal ideas.
  Widget _buildPlansTabBar() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        border: Border.all(color: AppColours.panelBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildPlansTabButton(
              tab: _PlansTab.savedMeals,
              label: 'Saved meals',
              icon: AppIcons.restaurantMenuRounded,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _buildPlansTabButton(
              tab: _PlansTab.favouriteFoods,
              label: 'Favourite foods',
              icon: Icons.star_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlansTabButton({
    required _PlansTab tab,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _selectedPlansTab == tab;
    return Semantics(
      button: true,
      selected: isSelected,
      child: GestureDetector(
        onTap: () => setState(() => _selectedPlansTab = tab),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColours.surfaceRaised
                : AppColours.transparent,
            borderRadius: BorderRadius.circular(AppRadii.chip),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: isSelected ? AppColours.primary : AppColours.textSubtle,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    color: isSelected
                        ? AppColours.onDark
                        : AppColours.textSubtle,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSavedMealsTab() {
    return [
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: _openCreateMeal,
          style: TextButton.styleFrom(
            foregroundColor: AppColours.primary,
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(
            'New meal',
            style: AppTextStyles.button.copyWith(
              fontSize: 14,
              color: AppColours.primary,
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
      if (_isLoading)
        _buildLoadingState()
      else if (_errorMessage != null)
        _buildErrorState()
      else if (_meals.isEmpty)
        _buildEmptyState()
      else ...[
        _buildMealTypeTabs(),
        const SizedBox(height: 16),
        ..._buildMealCards(_filteredMeals),
      ],
    ];
  }

  Widget _buildTopBar() {
    return const AppPageHeader(title: 'Plans');
  }

  Widget _buildMealPlanSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColours.panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppIconTile(
                icon: AppIcons.queryStatsRounded,
                colour: AppColours.primary,
                size: 40,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Meal ideas',
                      style: AppTextStyles.title.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Meals suggested for your goal and the foods you like.',
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: _mutedText,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _openMealRecommendationSetup,
              style: FilledButton.styleFrom(
                backgroundColor: AppColours.primary,
                foregroundColor: AppColours.onDark,
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.inner),
                ),
              ),
              icon: const Icon(AppIcons.restaurantMenuRounded, size: 18),
              label: const Text('Get meal ideas'),
            ),
          ),
        ],
      ),
    );
  }

  List<SavedMealData> get _filteredMeals {
    return _meals
        .where(
          (meal) => meal.mealType == null || meal.mealType == _selectedMealType,
        )
        .toList(growable: false);
  }

  Widget _buildMealTypeTabs() {
    final initialIndex = MealLoggingService.calorieMealTypes.indexOf(
      _selectedMealType,
    );

    return DefaultTabController(
      length: MealLoggingService.calorieMealTypes.length,
      initialIndex: initialIndex < 0 ? 0 : initialIndex,
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.center,
        labelColor: AppColours.onDark,
        unselectedLabelColor: AppColours.textMuted,
        indicatorColor: AppColours.primary,
        indicatorWeight: 3,
        dividerColor: AppColours.dividerLight.withValues(alpha: 0.4),
        labelStyle: AppTextStyles.label.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: AppTextStyles.label.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        onTap: (index) {
          setState(() {
            _selectedMealType = MealLoggingService.calorieMealTypes[index];
          });
        },
        tabs: [
          for (final mealType in MealLoggingService.calorieMealTypes)
            Tab(text: mealType),
        ],
      ),
    );
  }

  List<Widget> _buildMealCards(List<SavedMealData> meals) {
    if (meals.isEmpty) {
      return [_buildEmptyMealTypeState()];
    }

    return [
      for (var index = 0; index < meals.length; index++) ...[
        _buildMealCard(meals[index]),
        if (index != meals.length - 1) const SizedBox(height: 16),
      ],
    ];
  }

  Widget _buildEmptyMealTypeState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'No $_selectedMealType meals yet',
            style: AppTextStyles.title.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Create or save a meal for $_selectedMealType and it will appear here.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textMuted,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMealCard(SavedMealData meal) {
    return Material(
      color: AppColours.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openMealDetails(meal),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          decoration: AppCard.decoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIconTile(
                    icon: meal.mealType == null
                        ? AppIcons.restaurantMenuRounded
                        : MealVisuals.forType(meal.mealType!).icon,
                    colour: meal.mealType == null
                        ? AppColours.primary
                        : MealVisuals.forType(meal.mealType!).accent,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          meal.name,
                          style: AppTextStyles.title.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            FoodService.formatCalories(meal.totalCalories),
                            '${meal.items.length} item${meal.items.length == 1 ? '' : 's'}',
                            'P ${FoodService.formatMetric(meal.totalProtein)}',
                            'C ${FoodService.formatMetric(meal.totalCarbs)}',
                            'F ${FoodService.formatMetric(meal.totalFat)}',
                          ].join('  ·  '),
                          style: AppTextStyles.bodyMuted.copyWith(
                            color: AppColours.textMuted,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    AppIcons.chevronRightRounded,
                    color: AppColours.textSubtle,
                    size: 22,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'No saved meals yet',
            style: AppTextStyles.title.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Save meals you eat often, then log them in one tap. Tap New meal to make one.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textMuted,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 36),
      alignment: Alignment.center,
      child: const CircularProgressIndicator(color: AppColours.primary),
    );
  }

  Widget _buildErrorState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Unable to load plans',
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
            onPressed: _loadPlans,
            style: FilledButton.styleFrom(
              backgroundColor: AppColours.primary,
              foregroundColor: AppColours.onDark,
            ),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Future<void> _loadPlans() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final meals = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _savedMealsService.fetchMeals(session: session);
      });
      if (!mounted) return;
      setState(() {
        _meals = meals;
        _isLoading = false;
      });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      if (error.statusCode == 404) {
        setState(() {
          _meals = const [];
          _errorMessage = null;
          _isLoading = false;
        });
        return;
      }
      setState(() {
        _errorMessage = error.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Unable to load your saved meals right now. Please try again.';
        _isLoading = false;
      });
    }
  }

  Future<void> _openMealRecommendationSetup() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const MealRecommendationSetupPage(),
      ),
    );
    if (!mounted) return;
    await _loadPlans();
  }

  Future<void> _openCreateMeal() async {
    final createdMeal = await Navigator.of(context).push<SavedMealData>(
      MaterialPageRoute<SavedMealData>(
        builder: (_) => const SavedMealEditorPage(),
      ),
    );
    if (!mounted || createdMeal == null) return;
    await _loadPlans();
    if (!mounted) return;
    AppSnack.success(context, '${createdMeal.name} has been saved.');
  }

  Future<void> _openMealDetails(SavedMealData meal) async {
    final action = await Navigator.of(context).push<SavedMealDetailAction>(
      MaterialPageRoute<SavedMealDetailAction>(
        builder: (_) => SavedMealDetailPage(meal: meal),
      ),
    );

    if (!mounted || action == null) return;
    await _loadPlans();
    if (!mounted) return;

    final message = switch (action) {
      SavedMealDetailAction.updated => 'Meal updated.',
      SavedMealDetailAction.deleted => 'Meal deleted.',
      SavedMealDetailAction.logged => 'Meal added to your diary.',
    };
    AppSnack.success(context, message);
  }
}

enum _PlansTab { savedMeals, favouriteFoods }
