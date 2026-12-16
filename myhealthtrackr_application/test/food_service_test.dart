import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/food_service.dart';

import 'support/fake_api_client.dart';

Map<String, dynamic> productJson({
  Map<String, dynamic> nutrients = const {},
  Object? servingQuantity,
  String source = 'open_food_facts',
  String name = 'Granola',
  String? brand = 'Brand',
}) => {
  'source': source,
  'source_id': '42',
  'barcode': '5000000000001',
  'name': name,
  'brand': brand,
  'quantity': '500 g',
  'serving_quantity': servingQuantity,
  'nutrients': nutrients,
};

void main() {
  group('FoodProduct.fromApi', () {
    test('parses numbers sent as ints, doubles or strings', () {
      final product = FoodProduct.fromApi(
        productJson(
          servingQuantity: '45',
          nutrients: {'calories_per_100g': 400, 'protein_per_100g': '9.5'},
        ),
      );
      expect(product.servingQuantity, 45);
      expect(product.nutrients.caloriesPer100g, 400);
      expect(product.nutrients.proteinPer100g, 9.5);
      expect(product.nutrients.fatPer100g, isNull);
      expect(product.subtitle, 'Brand • 500 g');
    });

    test('rejects products missing required fields', () {
      expect(
        () => FoodProduct.fromApi({...productJson(), 'name': '  '}),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('recent foods split the brand out of the logged name', () {
      final product = FoodProduct.fromApi(
        productJson(
          source: 'user_history',
          name: 'Granola (Tesco)',
          brand: null,
        ),
      );
      expect(product.isQuickAdd, isTrue);
      expect(product.displayName, 'Granola');
      expect(product.subtitle, 'Tesco');
    });
  });

  group('nutrient maths', () {
    const per100g = FoodProductNutrients(
      caloriesPer100g: 400,
      proteinPer100g: 10,
      carbsPer100g: 60,
      fatPer100g: 12,
    );

    test('scales per-100g values by grams eaten', () {
      const product = FoodProduct(
        barcode: '1',
        name: 'Granola',
        sourceId: '1',
        source: 'open_food_facts',
        nutrients: per100g,
      );
      final resolved = product.resolveNutrientsForQuantity(45);
      expect(resolved.calories, closeTo(180, 1e-9));
      expect(resolved.protein, closeTo(4.5, 1e-9));
      expect(resolved.fibre, isNull);
    });

    test('prefers per-serving values when the serving size is known', () {
      const product = FoodProduct(
        barcode: '1',
        name: 'Bar',
        sourceId: '1',
        source: 'open_food_facts',
        servingQuantity: 30,
        nutrients: FoodProductNutrients(
          caloriesPer100g: 500,
          caloriesPerServing: 140,
        ),
      );
      expect(
        product.resolveNutrientsForQuantity(60).calories,
        closeTo(280, 1e-9),
      );
    });

    test('serving size text in grams times number of servings', () {
      const product = FoodProduct(
        barcode: '1',
        name: 'Oats',
        sourceId: '1',
        source: 'open_food_facts',
        nutrients: per100g,
      );
      expect(
        product.resolveNutrientsForServingSize('40g', 1.5).calories,
        closeTo(240, 1e-9),
      );
      expect(
        product.resolveNutrientsForServingSize('1 cup', 0).calories,
        isNull,
      );
    });

    test('parses grams from serving size text', () {
      const product = FoodProduct(
        barcode: '1',
        name: 'x',
        sourceId: '1',
        source: 's',
      );
      expect(product.parseServingSizeGrams('30g'), 30);
      expect(product.parseServingSizeGrams('1 bar (42.5 g)'), 42.5);
      expect(product.parseServingSizeGrams('75'), 75);
      expect(product.parseServingSizeGrams('1 cup'), isNull);
      expect(product.parseServingSizeGrams(''), isNull);
    });

    test('scale multiplies every value', () {
      final doubled = per100g.scale(2);
      expect(doubled.caloriesPer100g, 800);
      expect(doubled.fatPer100g, 24);
      expect(doubled.sugarPer100g, isNull);
    });

    test('formatting', () {
      expect(FoodService.formatCalories(180), '180 kcal');
      expect(FoodService.formatCalories(180.25), '180.3 kcal');
      expect(FoodService.formatCalories(null), '--');
      expect(FoodService.formatMetric(4.5), '4.5g');
      expect(FoodService.formatMetric(4, suffix: ' ml'), '4 ml');
    });
  });

  group('FoodService', () {
    test('signed-out search uses the public endpoint', () async {
      final api = FakeApiClient({
        'GET /foods/search': [productJson()],
      });
      final results = await FoodService(
        apiClient: api,
      ).searchFoods(' granola ');
      expect(results.single.name, 'Granola');
      expect(api.requests.single.uri.queryParameters['q'], 'granola');
    });

    test(
      'signed-in search uses the personal endpoint with meal type',
      () async {
        final api = FakeApiClient({
          'GET /users/me/foods/search': <Map<String, dynamic>>[],
        });
        await FoodService(
          apiClient: api,
        ).searchFoods('', session: fakeSession(), mealType: 'Lunch');
        expect(api.requests.single.uri.queryParameters['meal_type'], 'Lunch');
        expect(api.requests.single.session, isNotNull);
      },
    );

    test('signed-out search needs two characters', () {
      final api = FakeApiClient();
      expect(
        FoodService(apiClient: api).searchFoods('a'),
        throwsA(isA<ApiFailure>()),
      );
      expect(api.requests, isEmpty);
    });

    test('barcode lookup', () async {
      final api = FakeApiClient({
        'GET /foods/barcode/5000000000001': productJson(),
      });
      final product = await FoodService(
        apiClient: api,
      ).lookupFoodByBarcode('5000000000001');
      expect(product.barcode, '5000000000001');
    });
  });

  group('restaurant chains and generic foods', () {
    test('reads the chain a search names', () {
      final chain = RestaurantChain.fromApi({
        'chain': {'name': 'KFC', 'nutrition_url': 'https://www.kfc.co.uk/'},
      });
      expect(chain?.name, 'KFC');
      expect(chain?.nutritionUrl.host, 'www.kfc.co.uk');
    });

    test('no chain, or an unsafe link, means no chain', () {
      expect(RestaurantChain.fromApi({'chain': null}), isNull);
      expect(RestaurantChain.fromApi(null), isNull);
      expect(
        RestaurantChain.fromApi({
          'chain': {'name': 'KFC', 'nutrition_url': 'http://www.kfc.co.uk/'},
        }),
        isNull,
      );
    });

    test('generic UK foods are labelled as such', () {
      final product = FoodProduct.fromApi(
        productJson(
          source: 'uk_generic',
          name: 'Bananas, flesh only',
          brand: null,
        ),
      );
      expect(product.isGenericFood, isTrue);
      expect(product.subtitle, 'Generic food (UK)');
    });
  });

  group('units and default servings', () {
    FoodProduct food({
      String? servingSize,
      double? servingQuantity,
      String? servingUnit,
      String? quantity,
      String? unit,
      double? packSize,
      String source = 'open_food_facts',
    }) => FoodProduct(
      barcode: '1',
      name: 'x',
      sourceId: '1',
      source: source,
      servingSize: servingSize,
      servingQuantity: servingQuantity,
      servingUnit: servingUnit,
      quantity: quantity,
      apiUnit: unit,
      packSize: packSize,
    );

    test('parses g, ml, cl and litres from label text', () {
      expect(parseFoodAmount('1 can (330 ml)'), (
        amount: 330.0,
        unit: FoodUnit.millilitres,
      ));
      expect(parseFoodAmount('6 x 33cl')?.amount, 330);
      expect(parseFoodAmount('1,5 L')?.amount, 1500);
      expect(parseFoodAmount('1 bar (42.5 g)')?.unit, FoodUnit.grams);
      expect(parseFoodAmount('75'), (amount: 75.0, unit: null));
      expect(parseFoodAmount('1 portion'), isNull);
    });

    test('drinks are measured in ml', () {
      expect(food(unit: 'ml').unit, FoodUnit.millilitres);
      expect(food(servingUnit: 'ml').unit, FoodUnit.millilitres);
      expect(food(servingSize: '250 ml').unit, FoodUnit.millilitres);
      expect(food(quantity: '2 l').unit, FoodUnit.millilitres);
      expect(food(quantity: '500 g').unit, FoodUnit.grams);
      expect(food().unit, FoodUnit.grams);
    });

    test('the serving comes from the label, else a single drink', () {
      expect(food(servingSize: '1 bar (45 g)').servingAmount, 45);
      expect(food(servingSize: '1 bar (45 g)').servingLabel, '1 bar (45 g)');
      expect(food(servingSize: '30g').servingLabel, isNull);
      expect(
        food(servingSize: '1 portion', servingQuantity: 30).servingAmount,
        30,
      );
      // Open Food Facts uses 0 for a serving it couldn't measure.
      expect(
        food(servingSize: '1 portion', servingQuantity: 0).servingAmount,
        isNull,
      );
      final can = food(quantity: '330 ml');
      expect(can.servingAmount, 330);
      expect(can.servingLabel, 'The whole bottle or can');
      expect(food(quantity: '6 x 330ml').servingAmount, 330);
      expect(food(quantity: '2 l').servingAmount, isNull);
      // A small food pack could as well be a jar of spice.
      expect(food(quantity: '45 g').servingAmount, isNull);
    });

    test("the API's serving wins over the label's per 100 ml", () {
      final asahi = food(
        unit: 'ml',
        servingSize: '100 ml',
        servingQuantity: 330,
        quantity: '330 ml',
      );
      expect(asahi.servingAmount, 330);
      expect(asahi.servingLabel, isNull);
    });

    test('foods without a serving start at a glass or 100 g', () {
      expect(food(unit: 'ml').fallbackAmount, 250);
      expect(food().fallbackAmount, 100);
    });

    test('history foods keep the unit they were logged in', () {
      final cola = FoodProduct.fromApi({
        ...productJson(source: 'user_history', name: 'Cola'),
        'serving_size': '330ml',
        'serving_quantity': 2,
        'serving_unit': 'ml',
        'unit': 'ml',
      });
      expect(cola.unit, FoodUnit.millilitres);
      expect(cola.servingAmount, 330);
    });
  });
}
