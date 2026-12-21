import 'dart:convert';
import 'dart:typed_data';

import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';

/// One food Gemini found in a meal. The nutrition is for the whole [amount].
class EstimatedMealItem {
  const EstimatedMealItem({
    required this.name,
    required this.amount,
    required this.unit,
    required this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.fibre,
    this.sugar,
  });

  /// The most the server accepts for one item, in g or ml.
  static const int maxAmount = 10000;

  final String name;
  final int amount;
  final FoodUnit unit;
  final double calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fibre;
  final double? sugar;

  /// The same food in a different amount, with its nutrition scaled to match.
  EstimatedMealItem withAmount(int newAmount) {
    final factor = newAmount / amount;
    double? scale(double? value) => value == null ? null : value * factor;
    return EstimatedMealItem(
      name: name,
      amount: newAmount,
      unit: unit,
      calories: calories * factor,
      protein: scale(protein),
      carbs: scale(carbs),
      fat: scale(fat),
      fibre: scale(fibre),
      sugar: scale(sugar),
    );
  }

  static EstimatedMealItem? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    double? number(String key) => (json[key] as num?)?.toDouble();
    final name = json['name']?.toString().trim() ?? '';
    final amount = number('amount')?.round() ?? 0;
    final calories = number('calories');
    if (name.isEmpty || amount < 1 || calories == null) return null;
    return EstimatedMealItem(
      name: name,
      amount: amount,
      unit: json['unit'] == 'ml' ? FoodUnit.millilitres : FoodUnit.grams,
      calories: calories,
      protein: number('protein'),
      carbs: number('carbs'),
      fat: number('fat'),
      fibre: number('fibre'),
      sugar: number('sugar'),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'amount': amount,
    'unit': unit.isLiquid ? 'ml' : 'g',
    'calories': calories,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
    'fibre': fibre,
    'sugar': sugar,
  };
}

/// Estimates the foods in a meal from words or a photo, and logs them once
/// the user has checked them.
class MealEstimateService {
  const MealEstimateService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  /// Longer than the server waits for Gemini, so its own error gets through.
  static const Duration estimateTimeout = Duration(seconds: 60);

  final ApiClient _apiClient;

  Future<List<EstimatedMealItem>> estimate({
    required AuthSession session,
    String? text,
    Uint8List? photo,
  }) async {
    final description = text?.trim() ?? '';
    final response = await _apiClient.postJson(
      AppConfig.userMealEstimatesUri(_userId(session)),
      session: session,
      body: {
        if (description.isNotEmpty) 'text': description,
        if (photo != null) 'image_base64': base64Encode(photo),
      },
      timeout: estimateTimeout,
    );
    final rawItems = response?['items'];
    final items = rawItems is List
        ? rawItems.map(EstimatedMealItem.fromJson).toList()
        : const <EstimatedMealItem?>[];
    if (items.isEmpty || items.contains(null)) {
      throw const ApiFailure("That meal couldn't be estimated. Try again.");
    }
    return items.cast<EstimatedMealItem>();
  }

  Future<void> log({
    required AuthSession session,
    required List<EstimatedMealItem> items,
    required String mealType,
    DateTime? logDate,
  }) async {
    await _apiClient.postJson(
      AppConfig.userMealEstimatesLogUri(_userId(session)),
      session: session,
      body: {
        'log_date': (logDate ?? DateTime.now()).toIso8601String(),
        'meal_type': MealLoggingService.normalizeMealTypeOrThrow(mealType),
        'items': [for (final item in items) item.toJson()],
      },
    );
  }

  int _userId(AuthSession session) {
    final userId = session.userId;
    if (userId == null) {
      throw const ApiFailure('Please sign in again to continue.');
    }
    return userId;
  }
}
