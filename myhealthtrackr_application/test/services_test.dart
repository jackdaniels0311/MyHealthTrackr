import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/goal_service.dart';
import 'package:myhealthtrackr/services/meal_plan_service.dart';
import 'package:myhealthtrackr/services/nutrition_targets_service.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/services/saved_meals_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';

import 'support/fake_api_client.dart';

Map<String, dynamic> targetsJson({
  Object? water = 3300,
  double weight = 80,
  String activity = 'Active',
}) => {
  'nutrition_target_id': 1,
  'user_id': 1,
  'profile_id': 1,
  'goal_id': null,
  'age_years': 31,
  'weight_kg': weight,
  'height_cm': 180,
  'activity_level': activity,
  'activity_multiplier': 1.55,
  'goal_type': 'Maintain Weight',
  'weekly_goal_kg': 0,
  'bmr_kcal': 1775,
  'tdee_kcal': 2751.2,
  'calorie_adjustment_kcal': 0,
  'recommended_calories_kcal': 2751.2,
  'recommended_protein_g': 172,
  'recommended_carbs_g': '309.5',
  'recommended_fat_g': 91.7,
  'recommended_fibre_g': 38.5,
  'recommended_sugar_g_max': 68.8,
  'recommended_water_ml': water,
};

void main() {
  final session = fakeSession();

  group('NutritionTargets', () {
    test('fetches the current user\'s targets', () async {
      final api = FakeApiClient({
        'GET /users/1/nutrition-targets': targetsJson(),
      });
      final targets = await NutritionTargetsService(
        apiClient: api,
      ).fetchNutritionTargets(session: session);
      expect(targets.recommendedCaloriesKcal, 2751.2);
      expect(targets.recommendedCarbsG, 309.5);
      expect(targets.recommendedWaterMl, 3300);
    });

    test('explains when the calorie minimum slows the weekly goal', () {
      final floored = NutritionTargets.fromApi({
        ...targetsJson(),
        'goal_type': 'Lose Weight',
        'weekly_goal_kg': -1.0,
        'calorie_floor_kcal': 1200,
        'expected_weekly_change_kg': -0.68,
        'recommended_calories_kcal': 1200,
      });
      expect(floored.calorieFloorKcal, 1200);
      expect(floored.expectedWeeklyChangeKg, -0.68);
      expect(
        floored.calorieFloorNote,
        'Your goal pace would take you below the 1,200 kcal minimum, so your '
        'target is set to 1,200 kcal. At this target, expect to lose about '
        '0.7 kg a week.',
      );

      final barelyMoving = NutritionTargets.fromApi({
        ...targetsJson(),
        'weekly_goal_kg': -0.5,
        'calorie_floor_kcal': 1200,
        'expected_weekly_change_kg': 0.03,
      });
      expect(barelyMoving.calorieFloorNote, endsWith('stay about the same.'));

      // No note without the minimum, or from an older API without the fields.
      expect(NutritionTargets.fromApi(targetsJson()).calorieFloorNote, isNull);
      expect(
        NutritionTargets.fromApi({
          ...targetsJson(),
          'weekly_goal_kg': -0.5,
          'expected_weekly_change_kg': -0.5,
        }).calorieFloorNote,
        isNull,
      );
    });

    test('water falls back to the same formula as the API', () {
      // weight * 35 ml + activity bonus, to the nearest 50 ml
      expect(
        NutritionTargets.fromApi(targetsJson(water: null)).recommendedWaterMl,
        3300,
      );
      expect(
        NutritionTargets.fromApi(
          targetsJson(water: 0, weight: 61, activity: 'Not Active'),
        ).recommendedWaterMl,
        2150,
      );
      expect(
        NutritionTargets.fromApi(
          targetsJson(water: null, weight: 70, activity: 'Very Active'),
        ).recommendedWaterMl,
        3200,
      );
      expect(
        NutritionTargets.fromApi(
          targetsJson(water: null, weight: 0),
        ).recommendedWaterMl,
        0,
      );
    });

    test('rejects responses without ids', () {
      expect(
        () => NutritionTargets.fromApi({...targetsJson(), 'profile_id': null}),
        throwsA(isA<ApiFailure>()),
      );
    });
  });

  group('Goals', () {
    final goalJson = {
      'goal_id': 4,
      'user_id': 1,
      'goal_type': 'Lose Weight',
      'goal_weight': 72,
      'goal_date': '2027-06-01',
      'goal_start_weight': 80,
      'weekly_goal': -0.5,
      'goal_start_date': '2026-12-01T10:00:00Z',
    };

    test('the latest goal is the current one', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'GET /users/1/goals': [
          {...goalJson, 'goal_id': 3, 'goal_type': 'Gain Weight'},
          goalJson,
        ],
      });
      final goal = await GoalService(
        apiClient: api,
      ).fetchCurrentGoal(session: session);
      expect(goal!.goalId, 4);
      expect(goal.weeklyGoalLabel, 'Lose 0.50 kg / week');
      expect(goal.targetSummary, 'Lose Weight to 72 kg by June 1, 2027');
    });

    test('new goals are created, existing ones updated', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'POST /users/1/goals': goalJson,
        'PUT /users/1/goals/4': goalJson,
      });
      final service = GoalService(apiClient: api);
      final goal = UserGoal(
        goalType: 'Lose Weight',
        goalWeightKg: 72,
        goalDate: DateTime(2027, 6, 1),
        goalStartWeightKg: 80,
        weeklyGoal: -0.5,
      );
      await service.saveGoal(session: session, goal: goal);
      expect(api.requestsTo('POST /users/1/goals').single.body, {
        'goal_type': 'Lose Weight',
        'goal_weight': 72,
        'goal_date': '2027-06-01',
        'goal_start_weight': 80,
        'weekly_goal': -0.5,
      });

      await service.saveGoal(session: session, goal: goal.copyWith(goalId: 4));
      expect(api.requestsTo('PUT /users/1/goals/4'), hasLength(1));
    });

    test('no goals means none set', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'GET /users/1/goals': <Map<String, dynamic>>[],
      });
      expect(
        await GoalService(apiClient: api).fetchCurrentGoal(session: session),
        isNull,
      );
    });

    test('maintain label and incomplete goals', () {
      expect(
        UserGoal.fromApi({...goalJson, 'weekly_goal': 0}).weeklyGoalLabel,
        'Maintain current weight',
      );
      expect(
        () => UserGoal.fromApi({...goalJson, 'goal_date': null}),
        throwsA(isA<ApiFailure>()),
      );
    });
  });

  group('Profile', () {
    test('a missing profile (404) still gives the account details', () async {
      final api = FakeApiClient({
        'GET /users/me': {
          'id': 1,
          'email': 'jane.doe@example.com',
          'is_active': true,
          'name': null,
        },
        'GET /users/profile': const ApiFailure(
          'Profile not found',
          statusCode: 404,
        ),
      });
      final profile = await ProfileService(
        apiClient: api,
      ).fetchProfile(session: session);
      expect(profile.displayName, 'Jane Doe');
      expect(profile.initials, 'JD');
      expect(profile.completionRatio, 0);
      expect(profile.isProfileComplete, isFalse);
    });

    test('other errors are not swallowed', () {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1, 'email': 'a@b.co'},
        'GET /users/profile': const ApiFailure('Server error', statusCode: 500),
      });
      expect(
        ProfileService(apiClient: api).fetchProfile(session: session),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('completion and age', () {
      final today = DateTime.now();
      final profile = UserProfile(
        userId: 1,
        email: 'a@b.co',
        isActive: true,
        fullName: 'Jane Doe',
        dateOfBirth: DateTime(today.year - 30, today.month, today.day),
        gender: 'female',
        heightCm: 165,
        weightKg: 60,
        activityLevel: 'Active',
        dietaryPreferences: 'none',
        allergies: ' ',
      );
      expect(profile.age, 30);
      expect(profile.completionRatio, 7 / 8);
    });

    test('update sends the name and profile separately', () async {
      final api = FakeApiClient({
        'PUT /users/me': {'id': 1, 'email': 'a@b.co', 'name': 'Jane'},
        'PUT /users/profile': {
          'profile_id': 2,
          'weight_kg': 61,
          'date_of_birth': '1995-01-31',
        },
      });
      final updated = await ProfileService(apiClient: api).updateProfile(
        session: session,
        profile: UserProfile(
          userId: 1,
          email: 'a@b.co',
          isActive: true,
          fullName: ' Jane ',
          weightKg: 61,
          dateOfBirth: DateTime(1995, 1, 31),
          gender: '',
        ),
      );
      expect(api.requestsTo('PUT /users/me').single.body, {'name': 'Jane'});
      final profileBody = api.requestsTo('PUT /users/profile').single.body!;
      expect(profileBody['weight_kg'], 61);
      expect(profileBody['date_of_birth'], '1995-01-31');
      expect(profileBody['gender'], isNull);
      expect(updated.profileId, 2);
    });
  });

  group('Weight history', () {
    Map<String, dynamic> entry(int id, double kg, String at) => {
      'weight_entry_id': id,
      'user_id': 1,
      'weight_kg': kg,
      'recorded_at': at,
    };

    test('entries come back oldest first', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'GET /users/1/weight-entries': [
          entry(2, 79, '2026-12-08T08:00:00Z'),
          entry(1, 80, '2026-12-01T08:00:00Z'),
        ],
      });
      final entries = await WeightHistoryService(
        apiClient: api,
      ).fetchWeightEntries(session: session);
      expect(entries.map((e) => e.id), [1, 2]);
    });

    test('logging sends UTC times', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'POST /users/1/weight-entries': entry(3, 78.5, '2026-12-09T08:00:00Z'),
      });
      final recordedAt = DateTime.utc(2026, 12, 9, 8);
      final saved = await WeightHistoryService(apiClient: api).logCurrentWeight(
        session: session,
        weightKg: 78.5,
        recordedAt: recordedAt,
      );
      expect(saved.weightKg, 78.5);
      expect(api.requestsTo('POST /users/1/weight-entries').single.body, {
        'weight_kg': 78.5,
        'recorded_at': '2026-12-09T08:00:00.000Z',
      });
    });

    test('invalid entries are rejected', () {
      expect(
        () => WeightEntryData.fromApi({'weight_entry_id': 1}),
        throwsA(isA<ApiFailure>()),
      );
    });
  });

  group('Saved meals', () {
    final mealJson = {
      'saved_meal_id': 5,
      'user_id': 1,
      'name': 'Usual breakfast',
      'meal_type': 'Breakfast',
      'items': [
        {
          'saved_meal_item_id': 1,
          'meal_name': 'Oats',
          'serving_size': 40,
          'quantity': 2,
          'calories': 300,
          'protein': 10,
        },
        {
          'saved_meal_item_id': 2,
          'meal_name': 'Banana',
          'quantity': 1,
          'calories': 90,
        },
      ],
    };

    test('totals and per-100g maths', () {
      final meal = SavedMealData.fromApi(mealJson);
      expect(meal.totalCalories, 390);
      expect(meal.totalProtein, 10);
      final oats = meal.items.first;
      expect(oats.totalGramsLogged, 80);
      expect(oats.nutrientsPer100g.calories, closeTo(375, 1e-9));
      expect(meal.items.last.nutrientsPer100g.calories, isNull);
    });

    test('items built from a product carry scaled nutrients', () {
      const product = FoodProduct(
        barcode: '1',
        name: 'Oats',
        brand: 'Quaker',
        sourceId: '1',
        source: 'open_food_facts',
        nutrients: FoodProductNutrients(caloriesPer100g: 380),
      );
      final item = SavedMealItemData.fromProduct(
        product: product,
        servingSize: '40g',
        servingQuantity: 1.5,
      );
      expect(item.name, 'Oats (Quaker)');
      expect(item.servingSize, 40);
      expect(item.calories, closeTo(228, 1e-9));
    });

    test('create, log and delete hit the right endpoints', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'POST /users/1/saved-meals': mealJson,
        'POST /users/1/saved-meals/5/log': {
          'food_log_id': 1,
          'meal_log_id': 2,
          'items_created': 2,
        },
        'DELETE /users/1/saved-meals/5': null,
      });
      final service = SavedMealsService(apiClient: api);
      final meal = SavedMealData.fromApi(mealJson);

      await service.createMeal(
        session: session,
        name: ' Usual breakfast ',
        mealType: 'Breakfast',
        items: meal.items,
      );
      final created = api.requestsTo('POST /users/1/saved-meals').single.body!;
      expect(created['name'], 'Usual breakfast');
      expect((created['items'] as List).length, 2);

      await service.logMealToDiary(
        session: session,
        savedMealId: 5,
        mealType: 'Lunch',
        logDate: DateTime(2026, 12, 9, 12),
        items: meal.items,
      );
      expect(
        api
            .requestsTo('POST /users/1/saved-meals/5/log')
            .single
            .body!['meal_type'],
        'Lunch',
      );

      await service.deleteMeal(session: session, savedMealId: 5);
      expect(api.requestsTo('DELETE /users/1/saved-meals/5'), hasLength(1));
    });

    test('invalid saved meals are rejected', () {
      expect(
        () => SavedMealData.fromApi({...mealJson, 'items': null}),
        throwsA(isA<ApiFailure>()),
      );
    });
  });

  group('Meal plans', () {
    final planJson = {
      'generated_at': '2026-12-09T21:00:00Z',
      'goal_type': 'Maintain Weight',
      'dietary_preferences': 'None',
      'allergies': 'peanuts',
      'targets': {
        'calories': 2751.2,
        'protein': 172,
        'carbs': 309.5,
        'fat': 91.7,
      },
      'summary': 'Balanced day.',
      'estimate_notice': 'Estimates only.',
      'meal_groups': [
        {
          'meal_type': 'Lunch',
          'options': [
            {
              'meal_type': 'Lunch',
              'name': 'Chicken rice bowl',
              'calories': 550,
              'protein': 35,
              'carbs': 60,
              'fat': 15,
              'fibre': 8,
              'sugar': 6,
              'ingredients': [
                {'name': 'brown rice', 'quantity': 150, 'unit': 'g'},
              ],
              'match_reason': 'Fits the target.',
            },
          ],
        },
      ],
    };

    test('preferences are cleaned before sending', () {
      const preferences = MealPlanPreferences(
        goalType: ' ',
        allergies: ' peanuts ',
        mealTypes: ['Lunch', ' ', 'Dinner '],
        dietTargets: [''],
      );
      expect(preferences.toApiPayload(), {
        'allergies': 'peanuts',
        'meal_types': ['Lunch', 'Dinner'],
        'diet_targets': <String>[],
      });
    });

    test('generate parses grouped meals', () async {
      final api = FakeApiClient({
        'POST /users/1/meal-plans/generate': planJson,
      });
      final plan = await MealPlanService(
        apiClient: api,
      ).generatePlan(session: session);
      expect(plan.goalType, 'Maintain Weight');
      expect(plan.dietaryPreferences, isNull); // "None" means none
      expect(plan.allergies, 'peanuts');
      expect(plan.targets.calories, 2751.2);
      expect(plan.mealGroups.single.options.single.name, 'Chicken rice bowl');
      expect(
        plan
            .mealGroups
            .single
            .options
            .single
            .ingredients
            .single
            .displayQuantity,
        '150 g',
      );
    });

    test('rate limit errors reach the caller', () {
      final api = FakeApiClient({
        'POST /users/1/meal-plans/generate': const ApiFailure(
          'Too many attempts. Please wait 10 minutes and try again.',
          statusCode: 429,
        ),
      });
      expect(
        MealPlanService(apiClient: api).generatePlan(session: session),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 429),
        ),
      );
    });

    test('saved preferences round trip', () async {
      final api = FakeApiClient({
        'GET /users/1/meal-plans/preferences': {'has_saved_preferences': false},
        'PUT /users/1/meal-plans/preferences': {
          'has_saved_preferences': true,
          'liked_cuisines': ' Thai ',
          'meal_types': ['Lunch', ''],
        },
      });
      final service = MealPlanService(apiClient: api);
      expect(
        (await service.fetchPreferences(session: session)).hasSavedPreferences,
        isFalse,
      );
      final saved = await service.savePreferences(
        session: session,
        preferences: const MealPlanPreferences(likedCuisines: 'Thai'),
      );
      expect(saved.hasSavedPreferences, isTrue);
      expect(saved.likedCuisines, 'Thai');
      expect(saved.mealTypes, ['Lunch']);
    });

    test('a session without a user id is refused', () {
      final api = FakeApiClient();
      expect(
        MealPlanService(apiClient: api).generatePlan(
          session: const AuthSession(
            accessToken: 'not-a-jwt',
            refreshToken: '',
            tokenType: 'bearer',
          ),
        ),
        throwsA(isA<ApiFailure>()),
      );
      expect(api.requests, isEmpty);
    });
  });
}
