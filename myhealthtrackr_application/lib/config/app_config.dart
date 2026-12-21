import 'dart:io';

import 'package:flutter/foundation.dart';

class AppConfig {
  const AppConfig._();

  static const String _productionApiBaseUrl =
      'https://myhealthtrackr-api-266810427216.europe-west2.run.app';
  static const String _localDevelopmentApiBaseUrl = 'http://127.0.0.1:8000';
  static const String _websiteBaseUrl =
      'https://jackdaniels0311.github.io/MyHealthTrackr';

  /// The public privacy policy, also given to App Store Connect.
  static final Uri privacyPolicyUri = Uri.parse(
    '$_websiteBaseUrl/privacy.html',
  );

  /// The public support page, also given to App Store Connect.
  static final Uri supportUri = Uri.parse('$_websiteBaseUrl/support.html');

  static String get apiBaseUrl {
    const override = String.fromEnvironment('API_BASE_URL');
    final baseUrl = override.isNotEmpty
        ? override
        : Platform.isAndroid || Platform.isIOS
        ? _productionApiBaseUrl
        : _localDevelopmentApiBaseUrl;

    return _requireSecureReleaseUrl(_normalizeBaseUrl(baseUrl));
  }

  static Uri authFirebaseUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/auth/firebase');
  static Uri authRefreshUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/auth/refresh');
  static Uri userMeUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/me');
  static Uri userProfileUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/profile');
  static Uri userExportUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/me/export');
  static Uri userAvatarUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/me/avatar');
  static Uri userAppearanceUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/me/appearance');
  static Uri userNutritionTargetsUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/nutrition-targets',
  );
  static Uri foodBarcodeUri(String barcode) =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/foods/barcode/$barcode');
  static Uri userFoodBarcodeUri(String barcode) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/me/foods/barcode/$barcode',
  );
  static Uri userLabelScanUri() =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/me/foods/label-scan');
  static Uri foodSearchUri(String query, {int pageSize = 10}) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/foods/search',
  ).replace(queryParameters: {'q': query, 'page_size': '$pageSize'});
  static Uri restaurantChainUri(String query) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/foods/restaurant-chain',
  ).replace(queryParameters: {'q': query});
  static Uri userFoodSearchUri(
    String query, {
    int pageSize = 10,
    String? mealType,
  }) => Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/me/foods/search')
      .replace(
        queryParameters: {
          'q': query,
          'page_size': '$pageSize',
          if (mealType != null && mealType.trim().isNotEmpty)
            'meal_type': mealType,
        },
      );
  static Uri userGoalsUri(int userId) =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/goals');
  static Uri userGoalUri(int userId, int goalId) =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/goals/$goalId');
  static Uri userFoodLogsUri(int userId, {String? logDay}) =>
      Uri.parse(
        '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/food-logs',
      ).replace(
        queryParameters: logDay == null || logDay.trim().isEmpty
            ? null
            : {'log_day': logDay.trim()},
      );
  static Uri userMealLogsUri(int userId, {int? foodLogId}) =>
      Uri.parse(
        '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/meal-logs',
      ).replace(
        queryParameters: foodLogId == null
            ? null
            : {'food_log_id': '$foodLogId'},
      );
  static Uri userMealItemsUri(int userId, {int? mealLogId}) =>
      Uri.parse(
        '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/meal-items',
      ).replace(
        queryParameters: mealLogId == null
            ? null
            : {'meal_log_id': '$mealLogId'},
      );
  static Uri userMealItemUri(int userId, int mealItemId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/meal-items/$mealItemId',
  );
  static Uri userSavedMealsUri(int userId, {String? mealType}) =>
      Uri.parse(
        '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/saved-meals',
      ).replace(
        queryParameters: mealType == null || mealType.trim().isEmpty
            ? null
            : {'meal_type': mealType.trim()},
      );
  static Uri userSavedMealUri(int userId, int savedMealId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/saved-meals/$savedMealId',
  );
  static Uri userSavedMealLogUri(int userId, int savedMealId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/saved-meals/$savedMealId/log',
  );
  static Uri userRecentFoodLogUri(int userId, int userFoodItemId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/recent-foods/$userFoodItemId/log',
  );
  static Uri userRecentFoodFavouriteUri(
    int userId,
    int userFoodItemId,
  ) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/recent-foods/$userFoodItemId/favourite',
  );
  static Uri userFavouriteFoodsUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/favourite-foods',
  );
  static Uri userDiaryCopyUri(int userId) =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/diary/copy');
  static Uri userQuickAddUri(int userId) =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/quick-add');
  static Uri userMealEstimatesUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/meal-estimates',
  );
  static Uri userMealEstimatesLogUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/meal-estimates/log',
  );
  static Uri userMealPlanGenerateUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/meal-plans/generate',
  );
  static Uri userMealPlanPreferencesUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/meal-plans/preferences',
  );
  static Uri userWeightEntriesUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/weight-entries',
  );
  static Uri userWeightEntryUri(int userId, int weightEntryId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/weight-entries/$weightEntryId',
  );
  static Uri userWaterEntriesUri(int userId) =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/water-entries');
  static Uri userWaterEntryUri(int userId, int waterEntryId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/water-entries/$waterEntryId',
  );
  static Uri userWaterSummaryUri(int userId, {required String logDay}) =>
      Uri.parse(
        '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/water-summary',
      ).replace(queryParameters: {'log_day': logDay});

  static Uri userTrendsUri(
    int userId, {
    required String startDay,
    required String endDay,
  }) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/trends',
  ).replace(queryParameters: {'start_day': startDay, 'end_day': endDay});

  static Uri userStreakUri(
    int userId, {
    required String today,
    required int utcOffsetMinutes,
  }) => Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/streak')
      .replace(
        queryParameters: {
          'today': today,
          'utc_offset_minutes': '$utcOffsetMinutes',
        },
      );

  static Uri userAchievementsUri(
    int userId, {
    required String today,
    required int utcOffsetMinutes,
  }) => Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/achievements')
      .replace(
        queryParameters: {
          'today': today,
          'utc_offset_minutes': '$utcOffsetMinutes',
        },
      );

  static Uri userAchievementsSeenUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/achievements/seen',
  );

  static Uri userFeaturedAchievementsUri(
    int userId, {
    required String today,
    required int utcOffsetMinutes,
  }) =>
      Uri.parse(
        '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/achievements/featured',
      ).replace(
        queryParameters: {
          'today': today,
          'utc_offset_minutes': '$utcOffsetMinutes',
        },
      );

  static Uri userSmartGoalsUri(int userId) =>
      Uri.parse('${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/smart-goals');
  static Uri userSmartGoalsResetUri(int userId) => Uri.parse(
    '${_normalizeBaseUrl(apiBaseUrl)}/users/$userId/smart-goals/reset',
  );

  static String _normalizeBaseUrl(String value) {
    return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  }

  static String _requireSecureReleaseUrl(String value) {
    if (kReleaseMode && Uri.parse(value).scheme != 'https') {
      throw StateError(
        'API_BASE_URL must use HTTPS in release builds to protect auth traffic.',
      );
    }
    return value;
  }
}
