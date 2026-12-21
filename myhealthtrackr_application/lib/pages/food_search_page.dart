import 'package:flutter/material.dart';
import 'package:myhealthtrackr/widgets/add_food_sheet.dart';
import 'package:myhealthtrackr/pages/describe_meal_page.dart';
import 'package:myhealthtrackr/widgets/allergy_notice.dart';
import 'package:myhealthtrackr/pages/log_saved_meal_page.dart';
import 'package:myhealthtrackr/services/saved_meals_service.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/external_links.dart';
import 'package:myhealthtrackr/widgets/quick_add_dialog.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/themes/meal_visuals.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';
import 'package:myhealthtrackr/widgets/barcode_scanner_symbol_icon.dart';

class FoodSearchPage extends StatefulWidget {
  const FoodSearchPage({
    super.key,
    this.initialMealType,
    this.showSavedMealsTab = false,
    this.openProductDetailsOnSelect = false,
    this.openSavedMealLogOnSelect = false,
    this.logDate,
  });

  final String? initialMealType;
  final bool showSavedMealsTab;
  final bool openProductDetailsOnSelect;
  final bool openSavedMealLogOnSelect;
  final DateTime? logDate;

  @override
  State<FoodSearchPage> createState() => _FoodSearchPageState();
}

class FoodSearchSelection {
  const FoodSearchSelection.product(this.product)
    : savedMeal = null,
      loggedMealType = null,
      openBarcodeScanner = false;

  const FoodSearchSelection.savedMeal(this.savedMeal)
    : product = null,
      loggedMealType = null,
      openBarcodeScanner = false;

  const FoodSearchSelection.loggedMealType(this.loggedMealType)
    : product = null,
      savedMeal = null,
      openBarcodeScanner = false;

  const FoodSearchSelection.openScanner()
    : product = null,
      savedMeal = null,
      loggedMealType = null,
      openBarcodeScanner = true;

  final FoodProduct? product;
  final SavedMealData? savedMeal;
  final String? loggedMealType;
  final bool openBarcodeScanner;
}

class _FoodSearchPageState extends State<FoodSearchPage> {
  final FoodService _foodService = const FoodService();
  final MealLoggingService _mealLoggingService = const MealLoggingService();
  final SavedMealsService _savedMealsService = const SavedMealsService();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  List<FoodProduct> _results = const <FoodProduct>[];
  List<SavedMealData> _savedMeals = const <SavedMealData>[];
  int _selectedTabIndex = 0;
  late String _selectedSavedMealType;
  bool _hasSearched = false;
  bool _isLoadingQuickAdd = false;
  bool _isLoadingSavedMeals = false;
  bool _isSearching = false;
  String? _errorMessage;
  String? _savedMealsErrorMessage;

  /// The restaurant chain the last search named, such as KFC.
  RestaurantChain? _chain;
  final Set<String> _relogInProgress = <String>{};
  final Map<String, int> _relogCounts = <String, int>{};
  final Set<String> _favouriteInProgress = <String>{};

  bool get _canOneTapLog {
    final mealType = widget.initialMealType?.trim();
    return mealType != null &&
        MealLoggingService.calorieMealTypes.contains(mealType);
  }

  MealVisual get _mealVisual {
    final mealType = widget.initialMealType?.trim();
    if (mealType == null || mealType.isEmpty) {
      return MealVisual(
        icon: AppIcons.searchRounded,
        accent: AppColours.primary,
      );
    }
    return MealVisuals.forType(mealType);
  }

  @override
  void initState() {
    super.initState();
    _selectedSavedMealType = _initialSavedMealType();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadQuickAddItems();
      if (widget.showSavedMealsTab) {
        _loadSavedMeals();
      }
    });
  }

  String _initialSavedMealType() {
    final initialMealType = widget.initialMealType?.trim();
    if (initialMealType != null &&
        MealLoggingService.calorieMealTypes.contains(initialMealType)) {
      return initialMealType;
    }
    return MealLoggingService.calorieMealTypes.first;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: Stack(
        children: [
          SafeArea(bottom: false, child: _buildScrollableContent(context)),
        ],
      ),
    );
  }

  Widget _buildScrollableContent(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return ListView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + bottomInset),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const BouncingScrollPhysics(),
      children: [
        _buildTopBar(context),
        const SizedBox(height: 20),
        _buildSearchCard(),
        const SizedBox(height: 20),
        if (widget.showSavedMealsTab) ...[
          _buildTabBar(),
          const SizedBox(height: 18),
        ],
        ..._buildActiveSection(),
      ],
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final mealType = widget.initialMealType?.trim();
    final hasMeal = mealType != null && mealType.isNotEmpty;

    return Row(
      children: [
        AppRoundIconButton(
          icon: AppIcons.arrowBackRounded,
          tooltip: 'Back',
          size: 40,
          onPressed: _closePage,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasMeal)
                Text(
                  mealType,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              Text(
                'Add food',
                style: AppTextStyles.title.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSearchCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _performSearch(),
          style: TextStyle(
            fontFamily: AppTextStyles.fontFamily,
            color: AppColours.onDark,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            hintText: 'Search foods or brands',
            hintStyle: TextStyle(
              fontFamily: AppTextStyles.fontFamily,
              color: AppColours.textSubtle,
              fontSize: 16,
            ),
            filled: true,
            fillColor: AppColours.inputFill,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            prefixIcon: Icon(AppIcons.searchRounded, color: AppColours.primary),
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchController,
              builder: (context, value, child) {
                if (value.text.isEmpty) return const SizedBox.shrink();
                return IconButton(
                  onPressed: _clearSearch,
                  icon: const Icon(AppIcons.closeRounded),
                  color: AppColours.textSubtle,
                );
              },
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.inner),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.inner),
              borderSide: BorderSide(color: AppColours.primary),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _isSearching ? null : _openScanner,
            icon: BarcodeScannerSymbolIcon(size: 18, color: AppColours.primary),
            label: const Text('Scan a barcode instead'),
          ),
        ),
        // Only where the search logs to the diary, not when it is picking a
        // food for a saved meal.
        if (widget.openProductDetailsOnSelect) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isSearching ? null : _describeMeal,
              icon: Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppColours.primary,
              ),
              label: const Text('Describe or photograph a meal'),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildResultsSection() {
    if (_isSearching || (_isLoadingQuickAdd && _results.isEmpty)) {
      return <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(
            child: CircularProgressIndicator(color: AppColours.primary),
          ),
        ),
      ];
    }

    final chain = _hasSearched ? _chain : null;
    final chainCard = <Widget>[
      if (chain != null) ...[
        _buildRestaurantChainCard(chain),
        const SizedBox(height: 12),
      ],
    ];

    if (_errorMessage != null) {
      return <Widget>[
        ...chainCard,
        _buildInfoCard(
          title: 'Unable to search right now',
          message: _errorMessage!,
        ),
      ];
    }

    if (!_hasSearched) {
      if (_results.isNotEmpty) {
        return _buildQuickFoodsSections();
      }
      return <Widget>[
        _buildInfoCard(
          title: 'Start searching',
          message:
              'Type a food or brand above. Foods you log will show here, and you can star your favourites to keep them at the top.',
        ),
      ];
    }

    if (_results.isEmpty) {
      // The chain card already says what to do.
      if (chain != null) return chainCard;
      return <Widget>[
        _buildInfoCard(
          title: 'No results found...',
          message:
              'We could not find any matches for that search right now. Try a more specific search, such as a product name or brand, or scan the barcode instead.',
        ),
      ];
    }

    return <Widget>[...chainCard, ..._buildResultCards()];
  }

  /// Chains' menus aren't in the food database (their terms don't allow
  /// copying them), so point to the chain's own figures and make it quick to
  /// save an item once. Saved items show in recent foods after that.
  Widget _buildRestaurantChainCard(RestaurantChain chain) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: AppCard.decoration,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Eating at ${chain.name}?',
            style: AppTextStyles.title.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            "${chain.name}'s menu isn't in the food database. Check the item on their nutrition page, then add it once. It'll be in your recent foods next time.",
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _openChainNutrition(chain),
                icon: const Icon(AppIcons.openInNewRounded, size: 18),
                label: Text('${chain.name} nutrition'),
              ),
              ElevatedButton.icon(
                onPressed: () => _addRestaurantItem(chain),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColours.primary,
                  foregroundColor: AppColours.onPrimary,
                ),
                icon: const Icon(AppIcons.addRounded, size: 18),
                label: Text('Add a ${chain.name} item'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openChainNutrition(RestaurantChain chain) async {
    final opened = await ExternalLinks.open(chain.nutritionUrl);
    if (!opened && mounted) {
      AppSnack.error(context, "Couldn't open ${chain.name}'s website.");
    }
  }

  String get _mealTypeForNewItem {
    final mealType = widget.initialMealType?.trim();
    if (mealType != null &&
        MealLoggingService.calorieMealTypes.contains(mealType)) {
      return mealType;
    }
    final hour = DateTime.now().hour;
    if (hour < 11) return 'Breakfast';
    if (hour < 15) return 'Lunch';
    if (hour < 22) return 'Dinner';
    return 'Snacks';
  }

  Future<void> _addRestaurantItem(RestaurantChain chain) async {
    final mealType = _mealTypeForNewItem;
    final values = await showDialog<QuickAddValues>(
      context: context,
      builder: (dialogContext) => QuickAddDialog(
        mealType: mealType,
        title: 'Add a ${chain.name} item to $mealType',
        labelText: 'Item',
        labelHint: 'e.g. Zinger Burger',
        labelRequired: true,
        footnote:
            "Copy the figures from ${chain.name}'s nutrition page. Macros are optional.",
      ),
    );
    if (values == null || !mounted) return;

    // Saved as "Zinger Burger (KFC)", which the history shows as the item
    // with the chain underneath.
    final item = values.label?.trim() ?? '';
    final label = item.toLowerCase().contains(chain.name.toLowerCase())
        ? item
        : '$item (${chain.name})';

    try {
      final outcome = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _mealLoggingService.quickAddCalories(
          session: session,
          mealType: mealType,
          calories: values.calories,
          protein: values.protein,
          carbs: values.carbs,
          fat: values.fat,
          label: label,
          logDate: widget.logDate,
        );
      });
      if (!mounted) return;
      if (outcome == LogOutcome.queued) {
        AppSnack.warning(
          context,
          offlineSavedMessage(label),
          title: 'Saved offline',
        );
      } else {
        AppSnack.success(context, '$label added to $mealType.');
      }
      Navigator.of(context).pop(FoodSearchSelection.loggedMealType(mealType));
    } on ApiFailure catch (error) {
      if (!mounted) return;
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      AppSnack.error(context, 'Unable to add that item right now.');
    }
  }

  /// Favourites first, then recent foods, each with a one-tap log button.
  List<Widget> _buildQuickFoodsSections() {
    final favourites = _results.where((p) => p.isFavourite).toList();
    final recents = _results.where((p) => !p.isFavourite).toList();
    final hasHistory = _results.any((p) => p.isQuickAdd);

    Widget header(String title, IconData icon, Color colour) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: colour),
            const SizedBox(width: 8),
            Text(
              title,
              style: AppTextStyles.title.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    return [
      if (hasHistory) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            _canOneTapLog
                ? 'Tap + to log with the same portion as last time. Star the foods you have most to keep them at the top.'
                : 'Star the foods you have most to keep them at the top.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textMuted,
              fontSize: 14,
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
      if (favourites.isNotEmpty) ...[
        header('Favourites', Icons.star_rounded, AppColours.warning),
        for (var index = 0; index < favourites.length; index++) ...[
          if (index > 0) const SizedBox(height: 14),
          _buildResultCard(favourites[index]),
        ],
        if (recents.isNotEmpty) const SizedBox(height: 24),
      ],
      if (recents.isNotEmpty) ...[
        if (hasHistory)
          header('Recent', Icons.history_rounded, AppColours.textSubtle),
        for (var index = 0; index < recents.length; index++) ...[
          if (index > 0) const SizedBox(height: 14),
          _buildResultCard(recents[index]),
        ],
      ],
    ];
  }

  List<Widget> _buildSavedMealsSection() {
    final mealTypeTabs = <Widget>[
      _buildSavedMealTypeTabs(),
      const SizedBox(height: 16),
    ];

    if (_isLoadingSavedMeals) {
      return <Widget>[
        ...mealTypeTabs,
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(
            child: CircularProgressIndicator(color: AppColours.primary),
          ),
        ),
      ];
    }

    if (_savedMealsErrorMessage != null) {
      return <Widget>[
        ...mealTypeTabs,
        _buildInfoCard(
          title: 'Unable to load saved meals',
          message: _savedMealsErrorMessage!,
        ),
      ];
    }

    if (_savedMeals.isEmpty) {
      return <Widget>[
        ...mealTypeTabs,
        _buildInfoCard(
          title: 'No $_selectedSavedMealType meals yet',
          message:
              'Create or save a meal for $_selectedSavedMealType and it will appear here for quick diary logging.',
        ),
      ];
    }

    return [
      ...mealTypeTabs,
      for (var index = 0; index < _savedMeals.length; index++) ...[
        if (index > 0) const SizedBox(height: 14),
        _buildSavedMealCard(_savedMeals[index]),
      ],
    ];
  }

  Widget _buildSavedMealTypeTabs() {
    final initialIndex = MealLoggingService.calorieMealTypes.indexOf(
      _selectedSavedMealType,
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
          final mealType = MealLoggingService.calorieMealTypes[index];
          if (mealType == _selectedSavedMealType) return;
          setState(() => _selectedSavedMealType = mealType);
          _loadSavedMeals();
        },
        tabs: [
          for (final mealType in MealLoggingService.calorieMealTypes)
            Tab(text: mealType),
        ],
      ),
    );
  }

  List<Widget> _buildActiveSection() {
    if (!widget.showSavedMealsTab || _selectedTabIndex == 0) {
      return _buildResultsSection();
    }
    return _buildSavedMealsSection();
  }

  List<Widget> _buildResultCards() {
    return [
      for (var index = 0; index < _results.length; index++) ...[
        if (index > 0) const SizedBox(height: 14),
        _buildResultCard(_results[index]),
      ],
    ];
  }

  Widget _buildInfoCard({required String title, required String message}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: AppCard.decoration,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.title.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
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
            child: _buildTabButton(
              label: 'Recent items',
              index: 0,
              icon: AppIcons.menuBookRounded,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _buildTabButton(
              label: 'Saved meals',
              index: 1,
              icon: AppIcons.restaurantMenuRounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabButton({
    required String label,
    required int index,
    required IconData icon,
  }) {
    final isSelected = _selectedTabIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _selectedTabIndex = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppColours.surfaceRaised : AppColours.transparent,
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
                  color: isSelected ? AppColours.onDark : AppColours.textSubtle,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(FoodProduct product) {
    final mealVisual = _mealVisual;

    return Material(
      color: AppColours.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _handleProductSelection(product),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          decoration: AppCard.decoration,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconTile(icon: mealVisual.icon, colour: mealVisual.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.displayName,
                      style: AppTextStyles.title.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (product.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        product.subtitle,
                        style: AppTextStyles.bodyMuted.copyWith(
                          color: AppColours.textSubtle,
                          fontSize: 14,
                        ),
                      ),
                    ],
                    AllergyBadge(check: product.allergyCheck),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _ResultPill(
                          icon: AppIcons.localFireDepartmentRounded,
                          label:
                              product.isQuickAdd &&
                                  product.nutrients.caloriesPerServing != null
                              ? product.lastPortionLabel
                              : _caloriesLabel(product),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _buildFavouriteButton(product),
              if (_canOneTapLog && product.isQuickAdd)
                _buildRelogButton(product)
              else
                Icon(
                  AppIcons.chevronRightRounded,
                  color: AppColours.textSubtle,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSavedMealCard(SavedMealData meal) {
    return Material(
      color: AppColours.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _handleSavedMealSelection(meal),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          decoration: AppCard.decoration,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconTile(
                icon: AppIcons.restaurantMenuRounded,
                colour: AppColours.primary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meal.name,
                      style: AppTextStyles.title.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        '${meal.items.length} item${meal.items.length == 1 ? '' : 's'}',
                        if (meal.mealType != null) meal.mealType!,
                      ].join(' • '),
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: AppColours.textMuted,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ResultPill(
                      icon: AppIcons.localFireDepartmentRounded,
                      label: FoodService.formatCalories(meal.totalCalories),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                AppIcons.chevronRightRounded,
                color: AppColours.textSubtle,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFavouriteButton(FoodProduct product) {
    final isSaving = _favouriteInProgress.contains(product.sourceId);
    return SizedBox(
      width: 40,
      height: 48,
      child: IconButton(
        tooltip: product.isFavourite
            ? 'Remove from favourites'
            : 'Add to favourites',
        padding: EdgeInsets.zero,
        onPressed: isSaving ? null : () => _toggleFavourite(product),
        icon: Icon(
          product.isFavourite ? Icons.star_rounded : Icons.star_border_rounded,
          size: 26,
          color: product.isFavourite
              ? AppColours.warning
              : AppColours.textSubtle,
        ),
      ),
    );
  }

  Future<void> _toggleFavourite(FoodProduct product) async {
    final key = product.sourceId;
    final makeFavourite = !product.isFavourite;
    // Foods already in the history show the new star straight away and put
    // it back if the server says no. A food from search waits for the
    // server, which turns it into a history food that can be logged in one tap.
    setState(() {
      _favouriteInProgress.add(key);
      if (product.isQuickAdd) {
        _replaceResult(product, product.withFavourite(makeFavourite));
      }
    });

    try {
      final updated = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _foodService.setFavourite(
          session: session,
          product: product,
          isFavourite: makeFavourite,
          mealType: widget.initialMealType,
        );
      });
      if (!mounted) return;
      setState(() {
        _favouriteInProgress.remove(key);
        _replaceResult(
          product.isQuickAdd ? product.withFavourite(makeFavourite) : product,
          updated,
        );
      });
      AppSnack.success(
        context,
        makeFavourite
            ? '${product.displayName} added to favourites.'
            : '${product.displayName} removed from favourites.',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _favouriteInProgress.remove(key);
        if (product.isQuickAdd) {
          _replaceResult(product.withFavourite(makeFavourite), product);
        }
      });
      AppSnack.error(
        context,
        error is ApiFailure && !error.isNetworkError
            ? error.message
            : "Couldn't update favourites. Check your connection and try again.",
      );
    }
  }

  void _replaceResult(FoodProduct current, FoodProduct updated) {
    _results = [
      for (final product in _results)
        if (product.source == current.source &&
            product.sourceId == current.sourceId)
          updated
        else
          product,
    ];
  }

  Widget _buildRelogButton(FoodProduct product) {
    final key = product.sourceId;
    final isLogging = _relogInProgress.contains(key);
    final timesAdded = _relogCounts[key] ?? 0;
    final accent = _mealVisual.accent;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton.filled(
            tooltip: 'Log again',
            onPressed: isLogging ? null : () => _relogRecentFood(product),
            style: IconButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: AppColours.onPrimary,
              disabledBackgroundColor: accent.withValues(alpha: 0.45),
            ),
            icon: isLogging
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: AppColours.onDark,
                    ),
                  )
                : Icon(
                    timesAdded > 0 ? Icons.check_rounded : Icons.add_rounded,
                    size: 26,
                  ),
          ),
        ),
        if (timesAdded > 0) ...[
          const SizedBox(height: 4),
          Text(
            timesAdded == 1 ? 'Added' : 'Added ×$timesAdded',
            style: AppTextStyles.label.copyWith(
              color: accent,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _relogRecentFood(FoodProduct product) async {
    final mealType = widget.initialMealType!.trim();
    final key = product.sourceId;
    setState(() => _relogInProgress.add(key));

    try {
      final outcome = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _mealLoggingService.logRecentFood(
          session: session,
          product: product,
          mealType: mealType,
          logDate: widget.logDate,
        );
      });
      if (!mounted) return;
      setState(() {
        _relogInProgress.remove(key);
        _relogCounts[key] = (_relogCounts[key] ?? 0) + 1;
      });
      if (outcome == LogOutcome.queued) {
        AppSnack.warning(
          context,
          offlineSavedMessage(product.displayName),
          title: 'Saved offline',
        );
      } else {
        AppSnack.success(context, '${product.displayName} added to $mealType.');
      }
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() => _relogInProgress.remove(key));
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _relogInProgress.remove(key));
      AppSnack.error(context, 'Unable to log that food right now.');
    }
  }

  void _closePage() {
    final mealType = widget.initialMealType?.trim();
    if (_relogCounts.isNotEmpty && mealType != null && mealType.isNotEmpty) {
      Navigator.of(context).pop(FoodSearchSelection.loggedMealType(mealType));
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _performSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      await _loadQuickAddItems();
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isSearching = true;
      _hasSearched = true;
      _errorMessage = null;
      _chain = null;
    });
    final chainFuture = _foodService.restaurantChainFor(query);

    try {
      final results = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _foodService.searchFoods(
          query,
          session: session,
          mealType: widget.initialMealType,
        );
      });
      final chain = await chainFuture;
      if (!mounted) return;
      setState(() {
        _results = results;
        _chain = chain;
        _isSearching = false;
      });
    } on ApiFailure catch (error) {
      final chain = await chainFuture;
      if (!mounted) return;
      setState(() {
        _results = const <FoodProduct>[];
        _chain = chain;
        _errorMessage = error.isNetworkError
            ? "You're offline. Food search needs a connection. Clear the search to log one of your recent foods instead."
            : error.message;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _results = const <FoodProduct>[];
        _errorMessage = 'Something went wrong while searching for food items.';
        _isSearching = false;
      });
    }
  }

  void _clearSearch() {
    _searchController.clear();
    _searchFocusNode.requestFocus();
    _loadQuickAddItems();
  }

  void _openScanner() {
    Navigator.of(context).pop(const FoodSearchSelection.openScanner());
  }

  Future<void> _describeMeal() async {
    FocusScope.of(context).unfocus();
    final mealType = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (context) => DescribeMealPage(
          initialMealType: _mealTypeForNewItem,
          logDate: widget.logDate,
        ),
      ),
    );
    if (!mounted || mealType == null) return;
    Navigator.of(context).pop(FoodSearchSelection.loggedMealType(mealType));
  }

  /// "139 kcal per 330ml" for a food with a serving size, else per 100 g
  /// or 100 ml.
  String _caloriesLabel(FoodProduct product) {
    final suffix = product.unit.suffix;
    final serving = product.servingAmount;
    if (serving != null) {
      final amount = serving == serving.roundToDouble()
          ? serving.toStringAsFixed(0)
          : serving.toStringAsFixed(1);
      final calories = product
          .resolveNutrientsForServingSize(amount, 1)
          .calories;
      if (calories != null) {
        return '${FoodService.formatCalories(calories.roundToDouble())} per $amount$suffix';
      }
    }
    final calories = FoodService.formatCalories(
      product.nutrients.caloriesPer100g,
    );
    return '$calories per 100$suffix';
  }

  Future<void> _loadQuickAddItems() async {
    setState(() {
      _hasSearched = false;
      _isLoadingQuickAdd = true;
      _isSearching = false;
      _errorMessage = null;
    });

    try {
      final results = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _foodService.searchFoods(
          '',
          session: session,
          mealType: widget.initialMealType,
        );
      });
      if (!mounted) return;
      setState(() {
        _results = results;
        _isLoadingQuickAdd = false;
      });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _results = const <FoodProduct>[];
        _errorMessage = error.isNetworkError
            ? "You're offline and your recent foods for this meal aren't saved on this phone yet. Use Quick add in the diary instead."
            : error.message;
        _isLoadingQuickAdd = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _results = const <FoodProduct>[];
        _errorMessage = 'Unable to load your quick add items right now.';
        _isLoadingQuickAdd = false;
      });
    }
  }

  Future<void> _loadSavedMeals() async {
    setState(() {
      _isLoadingSavedMeals = true;
      _savedMealsErrorMessage = null;
    });

    try {
      final meals = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _savedMealsService.fetchMeals(
          session: session,
          mealType: _selectedSavedMealType,
        );
      });
      if (!mounted) return;
      setState(() {
        _savedMeals = meals;
        _isLoadingSavedMeals = false;
      });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      if (error.statusCode == 404) {
        setState(() {
          _savedMeals = const <SavedMealData>[];
          _savedMealsErrorMessage = null;
          _isLoadingSavedMeals = false;
        });
        return;
      }
      setState(() {
        _savedMeals = const <SavedMealData>[];
        _savedMealsErrorMessage = error.message;
        _isLoadingSavedMeals = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savedMeals = const <SavedMealData>[];
        _savedMealsErrorMessage =
            'Something went wrong while loading your saved meals.';
        _isLoadingSavedMeals = false;
      });
    }
  }

  Future<void> _handleProductSelection(FoodProduct product) async {
    if (!widget.openProductDetailsOnSelect) {
      Navigator.of(context).pop(FoodSearchSelection.product(product));
      return;
    }

    final selectedMealType = await showAddFoodSheet(
      context,
      product: product,
      initialMealType: widget.initialMealType,
      logDate: widget.logDate,
    );

    if (!mounted) return;
    if (selectedMealType == null || selectedMealType.trim().isEmpty) {
      return;
    }

    Navigator.of(
      context,
    ).pop(FoodSearchSelection.loggedMealType(selectedMealType));
  }

  Future<void> _handleSavedMealSelection(SavedMealData meal) async {
    if (!widget.openSavedMealLogOnSelect) {
      Navigator.of(context).pop(FoodSearchSelection.savedMeal(meal));
      return;
    }

    final logged = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => LogSavedMealPage(
          meal: meal,
          initialMealType: widget.initialMealType,
          initialLogDate: widget.logDate,
        ),
      ),
    );

    if (!mounted || logged != true) {
      return;
    }

    final selectedMealType = widget.initialMealType?.trim();
    if (selectedMealType == null || selectedMealType.isEmpty) {
      return;
    }

    Navigator.of(
      context,
    ).pop(FoodSearchSelection.loggedMealType(selectedMealType));
  }
}

class _ResultPill extends StatelessWidget {
  const _ResultPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColours.background.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColours.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTextStyles.label.copyWith(
              color: AppColours.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
