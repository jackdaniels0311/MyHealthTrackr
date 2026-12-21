import 'dart:convert';
import 'dart:typed_data';

import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_service.dart';

/// A food as its nutrition label describes it: read from a photo, typed in,
/// or both. Values are per 100 g or 100 ml.
class LabelFood {
  const LabelFood({
    this.name,
    this.brand,
    this.unit = FoodUnit.grams,
    this.servingSize,
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.fibre,
    this.sugar,
    this.needsChecking = false,
  });

  final String? name;
  final String? brand;
  final FoodUnit unit;

  /// One serving, in [unit].
  final double? servingSize;
  final double? calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fibre;
  final double? sugar;

  /// The numbers read from the photo don't add up, or some are missing.
  final bool needsChecking;

  factory LabelFood.fromApi(Map<String, dynamic> json) {
    double? number(String key) => (json[key] as num?)?.toDouble();
    return LabelFood(
      name: json['name'] as String?,
      brand: json['brand'] as String?,
      unit: FoodUnit.fromApi(json['unit'] as String?),
      servingSize: number('serving_size'),
      calories: number('calories_per_100g'),
      protein: number('protein_per_100g'),
      carbs: number('carbs_per_100g'),
      fat: number('fat_per_100g'),
      fibre: number('fibre_per_100g'),
      sugar: number('sugar_per_100g'),
      needsChecking: json['needs_checking'] == true,
    );
  }

  /// A food saved earlier, to correct it.
  factory LabelFood.fromProduct(FoodProduct product) => LabelFood(
    name: product.name,
    brand: product.brand,
    unit: product.unit,
    servingSize: product.servingQuantity,
    calories: product.nutrients.caloriesPer100g,
    protein: product.nutrients.proteinPer100g,
    carbs: product.nutrients.carbsPer100g,
    fat: product.nutrients.fatPer100g,
    fibre: product.nutrients.fibrePer100g,
    sugar: product.nutrients.sugarPer100g,
  );

  Map<String, dynamic> toApi() => {
    'name': name,
    'brand': brand,
    'unit': unit.suffix,
    'serving_size': servingSize,
    'calories_per_100g': calories,
    'protein_per_100g': protein,
    'carbs_per_100g': carbs,
    'fat_per_100g': fat,
    'fibre_per_100g': fibre,
    'sugar_per_100g': sugar,
  };
}

class LabelFoodService {
  const LabelFoodService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  final ApiClient _apiClient;

  /// Reads the nutrition table in [photo]. Nothing is saved.
  Future<LabelFood> readLabel({
    required AuthSession session,
    required Uint8List photo,
  }) async {
    final response = await _apiClient.postJson(
      AppConfig.userLabelScanUri(),
      session: session,
      body: {'image_base64': base64Encode(photo)},
      timeout: const Duration(seconds: 60),
    );
    if (response == null) {
      throw const ApiFailure('The server returned an empty label response.');
    }
    return LabelFood.fromApi(response);
  }

  /// Saves [food], so scanning [barcode] finds it from now on.
  Future<FoodProduct> save({
    required AuthSession session,
    required String barcode,
    required LabelFood food,
  }) async {
    final response = await _apiClient.putJson(
      AppConfig.userFoodBarcodeUri(barcode),
      session: session,
      body: food.toApi(),
    );
    if (response == null) {
      throw const ApiFailure('The server returned an empty food response.');
    }
    return FoodProduct.fromApi(response);
  }
}
