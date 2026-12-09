import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';

import 'support/fake_api_client.dart';

const oats = FoodProduct(
  barcode: '1',
  name: 'Oats',
  brand: 'Quaker',
  sourceId: '1',
  source: 'open_food_facts',
  nutrients: FoodProductNutrients(caloriesPer100g: 380, proteinPer100g: 12),
);

Map<String, dynamic> itemJson(
  int id,
  String name, {
  double? calories,
  String? at,
  Object? servingSize,
}) => {
  'meal_item_id': id,
  'meal_log_id': 10,
  'meal_name': name,
  'calories': calories,
  'protein': 5,
  'serving_size': servingSize,
  'quantity': 1,
  'meal_logged_at': at,
};

FakeApiClient diaryApi() => FakeApiClient({
  'GET /users/me': {'id': 1},
  'POST /users/1/food-logs': {'food_log_id': 7},
  'GET /users/1/meal-logs': <Map<String, dynamic>>[],
  'POST /users/1/meal-logs': {'meal_log_id': 10},
  'POST /users/1/meal-items': {'meal_item_id': 99},
});

void main() {
  final session = fakeSession();
  final day = DateTime(2026, 12, 9, 8);

  group('addFoodToMeal', () {
    test('creates the day and meal, then logs scaled nutrients', () async {
      final api = diaryApi();
      await MealLoggingService(apiClient: api).addFoodToMeal(
        session: session,
        product: oats,
        mealType: 'Breakfast',
        servingSize: '40g',
        servingQuantity: 2,
        logDate: day,
      );

      expect(api.requestsTo('POST /users/1/food-logs').single.body, {
        'log_date': day.toIso8601String(),
      });
      expect(
        api.requestsTo('POST /users/1/meal-logs').single.body!['meal_type'],
        'Breakfast',
      );
      final item = api.requestsTo('POST /users/1/meal-items').single.body!;
      expect(item['meal_log_id'], 10);
      expect(item['meal_name'], 'Oats (Quaker)');
      expect(item['serving_size'], 40);
      expect(item['quantity'], 2);
      expect(item['calories'], closeTo(304, 1e-9)); // 80 g of 380 kcal/100 g
      expect(item['protein'], closeTo(9.6, 1e-9));
    });

    test('reuses an existing meal of the same type', () async {
      final api = diaryApi()
        ..on('GET /users/1/meal-logs', [
          {'meal_log_id': 3, 'meal_type': 'breakfast'},
        ]);
      await MealLoggingService(apiClient: api).addFoodToMeal(
        session: session,
        product: oats,
        mealType: 'Breakfast',
        servingSize: '40',
        servingQuantity: 1,
        logDate: day,
      );
      expect(api.requestsTo('POST /users/1/meal-logs'), isEmpty);
      expect(
        api.requestsTo('POST /users/1/meal-items').single.body!['meal_log_id'],
        3,
      );
    });

    test(
      'rejects unknown meals and non-gram servings before calling the API',
      () async {
        final api = diaryApi();
        final service = MealLoggingService(apiClient: api);
        await expectLater(
          service.addFoodToMeal(
            session: session,
            product: oats,
            mealType: 'Brunch',
            servingSize: '40g',
            servingQuantity: 1,
          ),
          throwsA(isA<ApiFailure>()),
        );
        expect(api.requests, isEmpty);

        await expectLater(
          service.addFoodToMeal(
            session: session,
            product: oats,
            mealType: 'Lunch',
            servingSize: '1 cup',
            servingQuantity: 1,
          ),
          throwsA(isA<ApiFailure>()),
        );
        expect(api.requestsTo('POST /users/1/meal-items'), isEmpty);
      },
    );
  });

  group('quick logging', () {
    test('quick add sends only the values given', () async {
      final api = diaryApi()
        ..on('POST /users/1/quick-add', {'meal_item_id': 1});
      await MealLoggingService(apiClient: api).quickAddCalories(
        session: session,
        mealType: 'Snacks',
        calories: 250,
        protein: 10,
        label: '  Office cake ',
        logDate: day,
      );
      expect(api.requestsTo('POST /users/1/quick-add').single.body, {
        'log_date': day.toIso8601String(),
        'meal_type': 'Snacks',
        'calories': 250,
        'protein': 10,
        'name': 'Office cake',
      });
    });

    test('quick add needs positive calories', () {
      expect(
        MealLoggingService(
          apiClient: diaryApi(),
        ).quickAddCalories(session: session, mealType: 'Lunch', calories: 0),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('recent foods are logged by their history id', () async {
      final api = diaryApi()
        ..on('POST /users/1/recent-foods/42/log', {'meal_item_id': 1});
      const recent = FoodProduct(
        barcode: 'x',
        name: 'Toast',
        sourceId: '42',
        source: 'user_history',
      );
      await MealLoggingService(apiClient: api).logRecentFood(
        session: session,
        product: recent,
        mealType: 'Breakfast',
        logDate: day,
      );
      expect(
        api
            .requestsTo('POST /users/1/recent-foods/42/log')
            .single
            .body!['meal_type'],
        'Breakfast',
      );

      expect(
        MealLoggingService(
          apiClient: api,
        ).logRecentFood(session: session, product: oats, mealType: 'Breakfast'),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('copying a day returns the number of items copied', () async {
      final api = diaryApi()
        ..on('POST /users/1/diary/copy', {'items_copied': 4});
      final copied = await MealLoggingService(apiClient: api).copyDiaryEntries(
        session: session,
        sourceDay: DateTime(2026, 12, 8),
        targetDay: DateTime(2026, 12, 9),
        mealType: 'Dinner',
      );
      expect(copied, 4);
      expect(api.requestsTo('POST /users/1/diary/copy').single.body, {
        'source_day': '2026-12-08',
        'target_day': '2026-12-09',
        'meal_type': 'Dinner',
      });
    });
  });

  group('fetchDiaryDay', () {
    test('groups items into the four meals and totals them', () async {
      final api = diaryApi()
        ..on('GET /users/1/food-logs', [
          {'food_log_id': 7, 'log_date': '2026-12-09T08:00:00'},
        ])
        ..on('GET /users/1/meal-logs', [
          {'meal_log_id': 10, 'meal_type': 'breakfast'},
          {'meal_log_id': 11, 'meal_type': 'Dinner'},
          {'meal_log_id': 12, 'meal_type': 'water'}, // legacy rows are ignored
        ])
        ..on('GET /users/1/meal-items', (RecordedRequest request) {
          return switch (request.uri.queryParameters['meal_log_id']) {
            '10' => [
              itemJson(1, 'Toast', calories: 200, at: '2026-12-09T09:00:00'),
              itemJson(2, 'Coffee', calories: 50, at: '2026-12-09T07:00:00'),
            ],
            '11' => [itemJson(3, 'Pasta', calories: 600.5)],
            _ => throw StateError('water meal should not be fetched'),
          };
        });

      final diary = await MealLoggingService(
        apiClient: api,
      ).fetchDiaryDay(session: session, date: DateTime(2026, 12, 9));

      expect(diary.sections.map((s) => s.mealType), [
        'Breakfast',
        'Lunch',
        'Dinner',
        'Snacks',
      ]);
      expect(diary.sections[0].items.map((i) => i.name), [
        'Coffee',
        'Toast',
      ]); // by time
      expect(diary.totalCalories, 850.5);
      expect(diary.totalProtein, 15);
      expect(diary.totalItems, 3);
      expect(diary.mealsLogged, 2);
      expect(diary.sections[0].loggedSummary, '250 kcal across 2 items');
      expect(diary.sections[2].loggedSummary, '600.5 kcal across 1 item');
      expect(diary.sections[1].loggedSummary, 'No items logged');
    });

    test('a day with no food log is empty', () async {
      final api = diaryApi()
        ..on('GET /users/1/food-logs', <Map<String, dynamic>>[]);
      final diary = await MealLoggingService(
        apiClient: api,
      ).fetchDiaryDay(session: session, date: DateTime(2026, 12, 9));
      expect(diary.totalItems, 0);
      expect(diary.sections, hasLength(4));
    });
  });

  group('DiaryMealItem', () {
    test('re-scales a logged item to a new portion', () {
      final item = DiaryMealItem.fromApi(
        {
          ...itemJson(1, 'Rice', calories: 260, servingSize: '200g'),
          'quantity': 1,
          'protein': 5,
        },
        mealLogId: 10,
        mealType: 'Lunch',
      );
      expect(item.servingSize, 200);
      expect(item.defaultServingSize, '200g');
      expect(item.nutrientsPer100g.calories, closeTo(130, 1e-9));
      expect(
        item.resolveNutrientsForServingSize('150g', 2).calories,
        closeTo(390, 1e-9),
      );
      expect(item.resolveNutrientsForServingSize('a bowl', 1).calories, isNull);
    });

    test('items without a weight cannot be re-scaled', () {
      final item = DiaryMealItem.fromApi(
        itemJson(1, 'Quick add', calories: 300),
        mealLogId: 10,
        mealType: 'Lunch',
      );
      expect(item.totalGramsLogged, isNull);
      expect(item.nutrientsPer100g.calories, isNull);
    });

    test('rejects items without an id or name', () {
      expect(
        () => DiaryMealItem.fromApi(
          {'meal_name': 'x'},
          mealLogId: 1,
          mealType: 'Lunch',
        ),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('saved meal grouping needs both id and name', () {
      DiaryMealItem item(String? id, String? name) => DiaryMealItem(
        id: 1,
        mealLogId: 1,
        mealType: 'Lunch',
        name: 'x',
        mealGroupId: id,
        mealGroupName: name,
      );
      expect(item('g', 'Usual').isGroupedSavedMealItem, isTrue);
      expect(item('g', ' ').isGroupedSavedMealItem, isFalse);
      expect(item(null, 'Usual').isGroupedSavedMealItem, isFalse);
    });
  });
}
