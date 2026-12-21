import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_allergy_check.dart';

/// What a food is measured in. Drinks are labelled per 100 ml and logged in
/// ml; everything else in grams. 1 ml counts as 1 g in the maths, as it does
/// on Open Food Facts, so only the label changes.
enum FoodUnit {
  grams('g', 'Grams'),
  millilitres('ml', 'Millilitres');

  const FoodUnit(this.suffix, this.label);

  /// "g" or "ml", as shown after an amount.
  final String suffix;
  final String label;

  bool get isLiquid => this == FoodUnit.millilitres;

  /// The unit the API names, such as "ml". Anything else is grams.
  static FoodUnit fromApi(Object? value) {
    final text = value?.toString().trim().toLowerCase();
    return text == 'ml' || text == 'cl' || text == 'l'
        ? FoodUnit.millilitres
        : FoodUnit.grams;
  }

  /// The value the API stores: "ml" for drinks, null for grams.
  String? get apiValue => isLiquid ? 'ml' : null;
}

/// An amount read from label text such as "1 can (330 ml)", "6 x 33cl",
/// "45g" or a bare "75", in g or ml. A bare number has no unit of its own.
({double amount, FoodUnit? unit})? parseFoodAmount(String? text) {
  final normalized = text?.trim().toLowerCase().replaceAll(',', '.');
  if (normalized == null || normalized.isEmpty) return null;
  final match = RegExp(
    r'(\d+(?:\.\d+)?)\s*(ml|cl|dl|l|litres?|liters?|kg|mg|g)\b',
  ).firstMatch(normalized);
  if (match != null) {
    final value = double.tryParse(match.group(1)!);
    if (value == null) return null;
    return switch (match.group(2)!) {
      'ml' => (amount: value, unit: FoodUnit.millilitres),
      'cl' => (amount: value * 10, unit: FoodUnit.millilitres),
      'dl' => (amount: value * 100, unit: FoodUnit.millilitres),
      'kg' => (amount: value * 1000, unit: FoodUnit.grams),
      'mg' => (amount: value / 1000, unit: FoodUnit.grams),
      'g' => (amount: value, unit: FoodUnit.grams),
      _ => (amount: value * 1000, unit: FoodUnit.millilitres),
    };
  }
  if (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(normalized)) {
    final value = double.tryParse(normalized);
    return value == null ? null : (amount: value, unit: null);
  }
  return null;
}

class FoodProductNutrients {
  const FoodProductNutrients({
    this.caloriesPer100g,
    this.proteinPer100g,
    this.carbsPer100g,
    this.fatPer100g,
    this.fibrePer100g,
    this.sugarPer100g,
    this.caloriesPerServing,
    this.proteinPerServing,
    this.carbsPerServing,
    this.fatPerServing,
    this.fibrePerServing,
    this.sugarPerServing,
  });

  final double? caloriesPer100g;
  final double? proteinPer100g;
  final double? carbsPer100g;
  final double? fatPer100g;
  final double? fibrePer100g;
  final double? sugarPer100g;
  final double? caloriesPerServing;
  final double? proteinPerServing;
  final double? carbsPerServing;
  final double? fatPerServing;
  final double? fibrePerServing;
  final double? sugarPerServing;

  factory FoodProductNutrients.fromApi(Map<String, dynamic> json) {
    return FoodProductNutrients(
      caloriesPer100g: _readNullableDouble(json['calories_per_100g']),
      proteinPer100g: _readNullableDouble(json['protein_per_100g']),
      carbsPer100g: _readNullableDouble(json['carbs_per_100g']),
      fatPer100g: _readNullableDouble(json['fat_per_100g']),
      fibrePer100g: _readNullableDouble(json['fibre_per_100g']),
      sugarPer100g: _readNullableDouble(json['sugar_per_100g']),
      caloriesPerServing: _readNullableDouble(json['calories_per_serving']),
      proteinPerServing: _readNullableDouble(json['protein_per_serving']),
      carbsPerServing: _readNullableDouble(json['carbs_per_serving']),
      fatPerServing: _readNullableDouble(json['fat_per_serving']),
      fibrePerServing: _readNullableDouble(json['fibre_per_serving']),
      sugarPerServing: _readNullableDouble(json['sugar_per_serving']),
    );
  }

  FoodProductNutrients scale(double factor) {
    return FoodProductNutrients(
      caloriesPer100g: _scaleNullable(caloriesPer100g, factor),
      proteinPer100g: _scaleNullable(proteinPer100g, factor),
      carbsPer100g: _scaleNullable(carbsPer100g, factor),
      fatPer100g: _scaleNullable(fatPer100g, factor),
      fibrePer100g: _scaleNullable(fibrePer100g, factor),
      sugarPer100g: _scaleNullable(sugarPer100g, factor),
      caloriesPerServing: _scaleNullable(caloriesPerServing, factor),
      proteinPerServing: _scaleNullable(proteinPerServing, factor),
      carbsPerServing: _scaleNullable(carbsPerServing, factor),
      fatPerServing: _scaleNullable(fatPerServing, factor),
      fibrePerServing: _scaleNullable(fibrePerServing, factor),
      sugarPerServing: _scaleNullable(sugarPerServing, factor),
    );
  }
}

class ResolvedFoodNutrients {
  const ResolvedFoodNutrients({
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.fibre,
    this.sugar,
  });

  final double? calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fibre;
  final double? sugar;
}

class FoodProduct {
  const FoodProduct({
    required this.barcode,
    required this.name,
    required this.sourceId,
    required this.source,
    this.brand,
    this.quantity,
    this.servingSize,
    this.servingQuantity,
    this.servingUnit,
    this.apiUnit,
    this.packSize,
    this.imageUrl,
    this.timesLogged,
    this.lastLoggedAt,
    this.isFavourite = false,
    this.historyMealType,
    this.nutrients = const FoodProductNutrients(),
    this.allergyCheck,
  });

  final String barcode;
  final String name;
  final String sourceId;
  final String source;
  final String? brand;
  final String? quantity;
  final String? servingSize;
  final double? servingQuantity;
  final String? servingUnit;

  /// "ml" or "g" as the API worked it out, or null from an older API.
  final String? apiUnit;

  /// One item of the pack in [unit], such as 330 for a can.
  final double? packSize;
  final String? imageUrl;
  final int? timesLogged;
  final DateTime? lastLoggedAt;

  /// Starred by the user. Only foods from their history can be starred.
  final bool isFavourite;

  /// The meal a history food was last logged in.
  final String? historyMealType;
  final FoodProductNutrients nutrients;

  /// Null when the user has no allergies in their profile.
  final FoodAllergyCheck? allergyCheck;

  factory FoodProduct.fromApi(Map<String, dynamic> json) {
    final barcode = json['barcode']?.toString().trim() ?? '';
    final name = json['name']?.toString().trim() ?? '';
    final sourceId = json['source_id']?.toString().trim() ?? '';
    final source = json['source']?.toString().trim() ?? '';

    if (barcode.isEmpty || name.isEmpty || sourceId.isEmpty || source.isEmpty) {
      throw const ApiFailure('The server returned an invalid food product.');
    }

    final nutrientsJson = json['nutrients'];
    return FoodProduct(
      barcode: barcode,
      name: name,
      sourceId: sourceId,
      source: source,
      brand: _readNullableString(json['brand']),
      quantity: _readNullableString(json['quantity']),
      servingSize: _readNullableString(json['serving_size']),
      servingQuantity: _readNullableDouble(json['serving_quantity']),
      servingUnit: _readNullableString(json['serving_unit']),
      apiUnit: _readNullableString(json['unit']),
      packSize: _readNullableDouble(json['pack_size']),
      imageUrl: _readNullableString(json['image_url']),
      timesLogged: _readNullableInt(json['times_logged']),
      lastLoggedAt: _readNullableDateTime(json['last_logged_at']),
      isFavourite: json['is_favourite'] == true,
      historyMealType: _readNullableString(json['meal_type']),
      nutrients: nutrientsJson is Map<String, dynamic>
          ? FoodProductNutrients.fromApi(nutrientsJson)
          : const FoodProductNutrients(),
      allergyCheck: FoodAllergyCheck.fromApi(json['allergy_check']),
    );
  }

  bool get isQuickAdd => source == 'user_history';

  /// A single drink rarely comes bigger than this; a bigger bottle holds
  /// several glasses. Food packs aren't used as a portion, since a small
  /// pack can as well be a jar of spice as a bag of crisps.
  static const double maxSingleDrinkMl = 750;

  /// What this food is measured in: ml for drinks, g for everything else.
  /// Taken from the API when it says, else from the serving and pack text.
  FoodUnit get unit {
    if (apiUnit != null) return FoodUnit.fromApi(apiUnit);
    final ownUnit = servingUnit?.trim().toLowerCase();
    if (ownUnit == 'ml' || ownUnit == 'cl' || ownUnit == 'l') {
      return FoodUnit.millilitres;
    }
    if (ownUnit == 'g') return FoodUnit.grams;
    return parseFoodAmount(servingSize)?.unit ??
        parseFoodAmount(quantity)?.unit ??
        FoodUnit.grams;
  }

  /// One serving in [unit], or null when the food has none. Comes from the
  /// label's serving size, else for a drink a single can or bottle (330 ml
  /// from "6 x 330ml"). A food from the history uses the portion
  /// it was logged with.
  double? get servingAmount => _serving()?.amount;

  /// What one serving is on the label, such as "1 can (330 ml)", or "The
  /// whole bottle or can" for a drink with no serving size. Null when the label just gives
  /// an amount, such as "30g", or for a food from the history.
  String? get servingLabel => _serving()?.label;

  ({double amount, String? label})? _serving() {
    final measure = unit;
    bool plausible(double? value) =>
        value != null && value >= 1 && value <= 2000;

    if (isQuickAdd) {
      final logged = parseFoodAmount(servingSize)?.amount;
      return logged != null && logged > 0
          ? (amount: logged, label: null)
          : null;
    }

    final text = servingSize?.trim();
    // "1 can (330 ml)" says more than "330 ml" does.
    final descriptive =
        text != null &&
        RegExp(r'[a-z]{2,}', caseSensitive: false).hasMatch(
          text.replaceAll(
            RegExp(
              r'\b(ml|cl|dl|g|kg|litres?|liters?)\b',
              caseSensitive: false,
            ),
            '',
          ),
        );
    final label = descriptive ? text : null;
    // The API has already worked the serving out in [unit] (a drink's
    // "per 100 ml" serving becomes its can, say), so its number wins.
    if (apiUnit != null && plausible(servingQuantity)) {
      final fromLabel = parseFoodAmount(text)?.amount;
      return (
        amount: servingQuantity!,
        label: fromLabel == null || fromLabel == servingQuantity ? label : null,
      );
    }
    final fromText = parseFoodAmount(text);
    if (fromText != null &&
        (fromText.unit == null || fromText.unit == measure) &&
        plausible(fromText.amount)) {
      return (amount: fromText.amount, label: label);
    }
    if (plausible(servingQuantity)) {
      return (amount: servingQuantity!, label: label);
    }

    if (!measure.isLiquid) return null;
    final pack = packSize ?? _packSizeFromQuantity(measure);
    if (pack != null && pack >= 1 && pack <= maxSingleDrinkMl) {
      return (amount: pack, label: 'The whole bottle or can');
    }
    return null;
  }

  /// Logged without a serving size, this much is a sensible start: a glass
  /// for a drink, 100 g for anything else.
  double get fallbackAmount => unit.isLiquid ? 250 : 100;

  double? _packSizeFromQuantity(FoodUnit measure) {
    final parsed = parseFoodAmount(quantity);
    if (parsed == null || parsed.unit != measure) return null;
    return parsed.amount;
  }

  /// A plain food from the UK's CoFID list, such as "Bananas, flesh only".
  bool get isGenericFood => source == 'uk_generic';

  /// Added by the user from its nutrition label.
  bool get isFromMyLabel => source == 'my_label';

  /// Splits a logged name such as "Yoghurt (Brand)" into the food's name
  /// and its brand, if it has one.
  static ({String name, String? brand}) splitLoggedName(String value) =>
      _splitNameAndBrandFromLoggedName(value);

  FoodProduct withFavourite(bool value) {
    return FoodProduct(
      barcode: barcode,
      name: name,
      sourceId: sourceId,
      source: source,
      brand: brand,
      quantity: quantity,
      servingSize: servingSize,
      servingQuantity: servingQuantity,
      servingUnit: servingUnit,
      apiUnit: apiUnit,
      packSize: packSize,
      imageUrl: imageUrl,
      timesLogged: timesLogged,
      lastLoggedAt: lastLoggedAt,
      isFavourite: value,
      historyMealType: historyMealType,
      nutrients: nutrients,
      allergyCheck: allergyCheck,
    );
  }

  /// "105 kcal", with the remembered portion in front when there is one,
  /// such as "120g • 105 kcal" or "2 × 40g • 300 kcal".
  String get lastPortionLabel {
    final calories = FoodService.formatCalories(nutrients.caloriesPerServing);
    final size = servingSize;
    if (size == null) return calories;
    final count = servingQuantity;
    final portion = count == null || count == 1
        ? size
        : '${count == count.roundToDouble() ? count.toStringAsFixed(0) : count.toStringAsFixed(1)} × $size';
    return '$portion • $calories';
  }

  String get displayName {
    if (!isQuickAdd) return name;
    final splitName = _splitNameAndBrandFromLoggedName(name);
    return splitName.name;
  }

  String get subtitle {
    if (isQuickAdd) {
      final splitName = _splitNameAndBrandFromLoggedName(name);
      return splitName.brand ?? '';
    }
    if (isGenericFood) {
      return unit.isLiquid ? 'Generic drink (UK)' : 'Generic food (UK)';
    }
    if (isFromMyLabel) return brand ?? 'Added from its label';
    if (brand != null && quantity != null) {
      return '$brand • $quantity';
    }
    return brand ?? quantity ?? 'Scanned from Open Food Facts';
  }

  ResolvedFoodNutrients resolveNutrientsForQuantity(double quantity) {
    final baseServingQuantity = servingQuantity;
    final hasServingNutrition =
        nutrients.caloriesPerServing != null ||
        nutrients.proteinPerServing != null ||
        nutrients.carbsPerServing != null ||
        nutrients.fatPerServing != null ||
        nutrients.fibrePerServing != null ||
        nutrients.sugarPerServing != null;

    if (hasServingNutrition &&
        baseServingQuantity != null &&
        baseServingQuantity > 0) {
      final factor = quantity / baseServingQuantity;
      return ResolvedFoodNutrients(
        calories: _scaleNullable(nutrients.caloriesPerServing, factor),
        protein: _scaleNullable(nutrients.proteinPerServing, factor),
        carbs: _scaleNullable(nutrients.carbsPerServing, factor),
        fat: _scaleNullable(nutrients.fatPerServing, factor),
        fibre: _scaleNullable(nutrients.fibrePerServing, factor),
        sugar: _scaleNullable(nutrients.sugarPerServing, factor),
      );
    }

    final factor = quantity / 100;
    return ResolvedFoodNutrients(
      calories: _scaleNullable(nutrients.caloriesPer100g, factor),
      protein: _scaleNullable(nutrients.proteinPer100g, factor),
      carbs: _scaleNullable(nutrients.carbsPer100g, factor),
      fat: _scaleNullable(nutrients.fatPer100g, factor),
      fibre: _scaleNullable(nutrients.fibrePer100g, factor),
      sugar: _scaleNullable(nutrients.sugarPer100g, factor),
    );
  }

  ResolvedFoodNutrients resolveNutrientsForServingSize(
    String servingSize,
    double servingQuantity,
  ) {
    final grams = parseServingSizeGrams(servingSize);
    if (grams != null && grams > 0) {
      final totalGrams = grams * servingQuantity;
      final factor = totalGrams / 100;
      return ResolvedFoodNutrients(
        calories: _scaleNullable(nutrients.caloriesPer100g, factor),
        protein: _scaleNullable(nutrients.proteinPer100g, factor),
        carbs: _scaleNullable(nutrients.carbsPer100g, factor),
        fat: _scaleNullable(nutrients.fatPer100g, factor),
        fibre: _scaleNullable(nutrients.fibrePer100g, factor),
        sugar: _scaleNullable(nutrients.sugarPer100g, factor),
      );
    }

    if (servingQuantity <= 0) {
      return const ResolvedFoodNutrients();
    }

    return resolveNutrientsForQuantity(servingQuantity);
  }

  /// The amount in [servingSize], in g or ml (1 ml counts as 1 g).
  double? parseServingSizeGrams(String servingSize) =>
      parseFoodAmount(servingSize)?.amount;
}

/// A UK restaurant chain named in a search, such as KFC for "kfc zinger".
/// Chains' menus aren't in the food database, so the app links to the
/// chain's own nutrition information instead.
class RestaurantChain {
  const RestaurantChain({required this.name, required this.nutritionUrl});

  final String name;
  final Uri nutritionUrl;

  static RestaurantChain? fromApi(Map<String, dynamic>? json) {
    final chain = json?['chain'];
    if (chain is! Map<String, dynamic>) return null;
    final name = chain['name']?.toString().trim() ?? '';
    final url = Uri.tryParse(chain['nutrition_url']?.toString() ?? '');
    if (name.isEmpty || url == null || url.scheme != 'https') return null;
    return RestaurantChain(name: name, nutritionUrl: url);
  }
}

class FoodService {
  const FoodService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  final ApiClient _apiClient;

  /// How many favourites and recent foods the empty search asks for.
  static const int quickFoodsPageSize = 20;

  Future<List<FoodProduct>> searchFoods(
    String query, {
    int? pageSize,
    AuthSession? session,
    String? mealType,
  }) async {
    final normalizedQuery = query.trim();
    final size =
        pageSize ?? (normalizedQuery.isEmpty ? quickFoodsPageSize : 10);
    if (session == null && normalizedQuery.length < 2) {
      throw const ApiFailure(
        'Search terms must be at least 2 characters long.',
      );
    }

    final responseJson = await _apiClient.getJsonList(
      session == null
          ? AppConfig.foodSearchUri(normalizedQuery, pageSize: size)
          : AppConfig.userFoodSearchUri(
              normalizedQuery,
              pageSize: size,
              mealType: mealType,
            ),
      session: session,
    );

    return responseJson.map(FoodProduct.fromApi).toList(growable: false);
  }

  /// The restaurant chain [query] names, or null. Never throws: the search
  /// works the same without it.
  Future<RestaurantChain?> restaurantChainFor(String query) async {
    final normalizedQuery = query.trim();
    if (normalizedQuery.length < 2) return null;
    try {
      final json = await _apiClient.getJson(
        AppConfig.restaurantChainUri(normalizedQuery),
      );
      return RestaurantChain.fromApi(json);
    } catch (_) {
      return null;
    }
  }

  /// Stars or unstars [product]. A food from the user's history is starred
  /// in every meal. A food from search that hasn't been logged yet is saved
  /// with its default portion (one serving, else 100 g or a 250 ml glass), so it can be logged in
  /// one tap from then on; [mealType] is the meal it was starred from.
  /// Returns the food as the user's history now has it.
  Future<FoodProduct> setFavourite({
    required AuthSession session,
    required FoodProduct product,
    required bool isFavourite,
    String? mealType,
  }) async {
    final userId = await _currentUserId(session);
    final historyItemId = int.tryParse(product.sourceId);

    if (!product.isQuickAdd || historyItemId == null) {
      if (!isFavourite) return product;
      final response = await _apiClient.postJson(
        AppConfig.userFavouriteFoodsUri(userId),
        session: session,
        body: _favouriteBodyFor(product, mealType),
      );
      if (response == null) {
        throw const ApiFailure('The server returned an empty food response.');
      }
      return FoodProduct.fromApi(response);
    }

    final response = await _apiClient.putJson(
      AppConfig.userRecentFoodFavouriteUri(userId, historyItemId),
      session: session,
      body: {'is_favourite': isFavourite},
    );
    if (response == null) return product.withFavourite(isFavourite);
    return FoodProduct.fromApi(response);
  }

  /// Every food the user has starred, by name.
  Future<List<FoodProduct>> fetchFavourites({
    required AuthSession session,
  }) async {
    final userId = await _currentUserId(session);
    final responseJson = await _apiClient.getJsonList(
      AppConfig.userFavouriteFoodsUri(userId),
      session: session,
    );
    return responseJson.map(FoodProduct.fromApi).toList(growable: false);
  }

  Map<String, dynamic> _favouriteBodyFor(
    FoodProduct product,
    String? mealType,
  ) {
    final grams = product.servingAmount ?? product.fallbackAmount;
    final nutrients = product.resolveNutrientsForServingSize(
      _trimNumber(grams),
      1,
    );
    final brand = product.brand?.trim();
    final type = mealType?.trim();
    return {
      // Named the same way as when the food is logged, so logging it later
      // updates this favourite instead of adding a second entry.
      'meal_name': brand != null && brand.isNotEmpty
          ? '${product.name} ($brand)'
          : product.name,
      'meal_type': type != null && type.isNotEmpty ? type : 'Snacks',
      'serving_size': grams.round(),
      'serving_unit': ?product.unit.apiValue,
      'quantity': 1,
      'calories': nutrients.calories,
      'protein': nutrients.protein,
      'carbs': nutrients.carbs,
      'fat': nutrients.fat,
      'fibre': nutrients.fibre,
      'sugar': nutrients.sugar,
    };
  }

  Future<int> _currentUserId(AuthSession session) async {
    final known = session.userId;
    if (known != null) return known;
    final me = await _apiClient.getJson(
      AppConfig.userMeUri(),
      session: session,
    );
    final userId = _readNullableInt(me?['id']);
    if (userId == null || userId <= 0) {
      throw const ApiFailure('The server returned an invalid user id.');
    }
    return userId;
  }

  static String _trimNumber(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);

  /// The product with [barcode]. With a [session], a food the user added
  /// from its label comes first, and the food is checked against the
  /// allergies in their profile.
  Future<FoodProduct> lookupFoodByBarcode(
    String barcode, {
    AuthSession? session,
  }) async {
    final responseJson = await _apiClient.getJson(
      AppConfig.foodBarcodeUri(barcode),
      session: session,
    );

    if (responseJson == null) {
      throw const ApiFailure('The server returned an empty food response.');
    }

    return FoodProduct.fromApi(responseJson);
  }

  static String formatMetric(double? value, {String suffix = 'g'}) {
    if (value == null) return '--';
    final rounded = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '$rounded$suffix';
  }

  static String formatCalories(double? value) {
    if (value == null) return '--';
    final rounded = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '$rounded kcal';
  }
}

String? _readNullableString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

double? _readNullableDouble(Object? value) {
  return switch (value) {
    int number => number.toDouble(),
    double number => number,
    String number => double.tryParse(number),
    _ => null,
  };
}

int? _readNullableInt(Object? value) {
  return switch (value) {
    int number => number,
    double number => number.toInt(),
    String number => int.tryParse(number),
    _ => null,
  };
}

DateTime? _readNullableDateTime(Object? value) {
  final text = _readNullableString(value);
  if (text == null) return null;
  return DateTime.tryParse(text);
}

({String name, String? brand}) _splitNameAndBrandFromLoggedName(String value) {
  final trimmed = value.trim();
  final match = RegExp(r'^(.*?)\s+\(([^()]+)\)$').firstMatch(trimmed);
  if (match == null) {
    return (name: trimmed, brand: null);
  }

  final parsedName = match.group(1)?.trim() ?? trimmed;
  final parsedBrand = match.group(2)?.trim();
  return (
    name: parsedName.isEmpty ? trimmed : parsedName,
    brand: parsedBrand == null || parsedBrand.isEmpty ? null : parsedBrand,
  );
}

double? _scaleNullable(double? value, double factor) {
  if (value == null) return null;
  return value * factor;
}
