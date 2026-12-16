import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';

class MealLoggingService {
  const MealLoggingService({ApiClient? apiClient, PendingSyncQueue? queue})
    : _apiClient = apiClient ?? const ApiClient(),
      _queueOverride = queue;

  // Water has its own entries now (see WaterService), so every diary meal
  // counts towards calories.
  static const List<String> mealTypes = <String>[
    'Breakfast',
    'Lunch',
    'Dinner',
    'Snacks',
  ];

  static List<String> get calorieMealTypes => mealTypes;

  final ApiClient _apiClient;
  final PendingSyncQueue? _queueOverride;

  PendingSyncQueue? get _queue => _queueOverride ?? PendingSyncQueue.shared;

  static String normalizeMealTypeOrThrow(String mealType) {
    final normalizedMealType = mealType.trim();
    if (!mealTypes.contains(normalizedMealType)) {
      throw const ApiFailure(
        'Please choose a valid meal before saving this item.',
      );
    }
    return normalizedMealType;
  }

  /// Logs [product] into [mealType]. Offline, the log is kept on the phone
  /// and synced later ([LogOutcome.queued]).
  Future<LogOutcome> addFoodToMeal({
    required AuthSession session,
    required FoodProduct product,
    required String mealType,
    required String servingSize,
    required double servingQuantity,
    FoodUnit? servingUnit,
    DateTime? logDate,
  }) async {
    final normalizedMealType = normalizeMealTypeOrThrow(mealType);
    final unitValue = (servingUnit ?? product.unit).apiValue;
    // The selected diary date controls which FoodLog bucket owns the meal.
    // That is what lets the app support logging against previous days.
    final targetDate = logDate ?? DateTime.now();

    final nutrients = product.resolveNutrientsForServingSize(
      servingSize,
      servingQuantity,
    );
    final servingSizeValue = _parseServingSizeToInt(servingSize);
    final itemBody = <String, dynamic>{
      'meal_name': product.brand?.trim().isNotEmpty == true
          ? '${product.name} (${product.brand!.trim()})'
          : product.name,
      'serving_size': servingSizeValue,
      'serving_unit': ?unitValue,
      'quantity': servingQuantity,
      'calories': nutrients.calories,
      'protein': nutrients.protein,
      'carbs': nutrients.carbs,
      'fat': nutrients.fat,
      'fibre': nutrients.fibre,
      'sugar': nutrients.sugar,
      'meal_logged_at': targetDate.toIso8601String(),
    };

    try {
      final userId = await _fetchCurrentUserId(session: session);
      await _postMealItem(
        session: session,
        userId: userId,
        date: targetDate,
        mealType: normalizedMealType,
        itemBody: itemBody,
      );
      return LogOutcome.saved;
    } on ApiFailure catch (error) {
      return _queueOrRethrow(
        error,
        session: session,
        kind: PendingLogKind.mealItem,
        date: targetDate,
        payload: {
          'log_date': targetDate.toIso8601String(),
          'meal_type': normalizedMealType,
          'item': itemBody,
        },
        display: {
          'meal_type': normalizedMealType,
          'name': itemBody['meal_name'],
          'serving_size': servingSizeValue,
          'serving_unit': unitValue,
          'quantity': servingQuantity,
          'calories': nutrients.calories,
          'protein': nutrients.protein,
          'carbs': nutrients.carbs,
          'fat': nutrients.fat,
          'fibre': nutrients.fibre,
          'sugar': nutrients.sugar,
          'logged_at': targetDate.toIso8601String(),
        },
      );
    }
  }

  Future<void> _postMealItem({
    required AuthSession session,
    required int userId,
    required DateTime date,
    required String mealType,
    required Map<String, dynamic> itemBody,
  }) async {
    final foodLogId = await _ensureFoodLogForDate(
      session: session,
      userId: userId,
      date: date,
    );
    final mealLogId = await _ensureMealLog(
      session: session,
      userId: userId,
      foodLogId: foodLogId,
      mealType: mealType,
      mealLoggedAt: date,
    );

    final response = await _apiClient.postJson(
      AppConfig.userMealItemsUri(userId),
      session: session,
      body: {'meal_log_id': mealLogId, ...itemBody},
    );

    if (response == null) {
      throw const ApiFailure(
        'The server returned an empty meal item response.',
      );
    }
  }

  /// Saves a new portion, unit or meal for [item]. A null [servingSize] keeps an
  /// item that was logged without one (a quick-add of calories) unsized, and
  /// scales its totals by the change in [servingQuantity].
  Future<void> updateMealItem({
    required AuthSession session,
    required DiaryMealItem item,
    required String mealType,
    required String? servingSize,
    required double servingQuantity,
    FoodUnit? servingUnit,
    DateTime? logDate,
  }) async {
    final normalizedMealType = normalizeMealTypeOrThrow(mealType);
    final userId = await _fetchCurrentUserId(session: session);
    final targetDate = logDate ?? item.loggedAt ?? DateTime.now();
    final foodLogId = await _ensureFoodLogForDate(
      session: session,
      userId: userId,
      date: targetDate,
    );
    final mealLogId = await _ensureMealLog(
      session: session,
      userId: userId,
      foodLogId: foodLogId,
      mealType: normalizedMealType,
      mealLoggedAt: targetDate,
    );

    final nutrients = servingSize == null
        ? item.scaledTo(servingQuantity)
        : item.resolveNutrientsForServingSize(servingSize, servingQuantity);
    final servingSizeValue = servingSize == null
        ? item.servingSize
        : _parseServingSizeToInt(servingSize);

    final response = await _apiClient.putJson(
      AppConfig.userMealItemUri(userId, item.id),
      session: session,
      body: {
        'meal_log_id': mealLogId,
        'meal_name': item.name,
        'serving_size': servingSizeValue,
        'serving_unit': (servingUnit ?? item.unit).apiValue,
        'quantity': servingQuantity,
        'calories': nutrients.calories,
        'protein': nutrients.protein,
        'carbs': nutrients.carbs,
        'fat': nutrients.fat,
        'fibre': nutrients.fibre,
        'sugar': nutrients.sugar,
        'meal_logged_at': targetDate.toIso8601String(),
      },
    );

    if (response == null) {
      throw const ApiFailure(
        'The server returned an empty meal item response.',
      );
    }
  }

  /// Logs a food from the recent foods list again, with its last portion.
  Future<LogOutcome> logRecentFood({
    required AuthSession session,
    required FoodProduct product,
    required String mealType,
    DateTime? logDate,
  }) async {
    final historyItemId = int.tryParse(product.sourceId);
    if (!product.isQuickAdd || historyItemId == null) {
      throw const ApiFailure('Only recent foods can be logged in one tap.');
    }
    final normalizedMealType = normalizeMealTypeOrThrow(mealType);
    final targetDate = logDate ?? DateTime.now();
    final body = <String, dynamic>{
      'log_date': targetDate.toIso8601String(),
      'meal_type': normalizedMealType,
    };

    try {
      final userId = await _fetchCurrentUserId(session: session);
      await _postRecentFood(
        session: session,
        userId: userId,
        historyItemId: historyItemId,
        body: body,
      );
      return LogOutcome.saved;
    } on ApiFailure catch (error) {
      final nutrients = product.nutrients;
      final servingSize = product.servingSize;
      return _queueOrRethrow(
        error,
        session: session,
        kind: PendingLogKind.recentFood,
        date: targetDate,
        payload: {'history_item_id': historyItemId, 'body': body},
        display: {
          'meal_type': normalizedMealType,
          'name': product.displayName,
          'serving_size': servingSize == null
              ? null
              : DiaryMealItem.parseServingSizeGrams(servingSize)?.round(),
          'serving_unit': product.unit.apiValue,
          'quantity': product.servingQuantity,
          'calories': nutrients.caloriesPerServing,
          'protein': nutrients.proteinPerServing,
          'carbs': nutrients.carbsPerServing,
          'fat': nutrients.fatPerServing,
          'fibre': nutrients.fibrePerServing,
          'sugar': nutrients.sugarPerServing,
          'logged_at': targetDate.toIso8601String(),
        },
      );
    }
  }

  Future<void> _postRecentFood({
    required AuthSession session,
    required int userId,
    required int historyItemId,
    required Map<String, dynamic> body,
  }) async {
    final response = await _apiClient.postJson(
      AppConfig.userRecentFoodLogUri(userId, historyItemId),
      session: session,
      body: body,
    );
    if (response == null) {
      throw const ApiFailure(
        'The server returned an empty meal item response.',
      );
    }
  }

  /// Copies one meal ([mealType]) or every meal of [sourceDay] into
  /// [targetDay]. Returns the number of items copied.
  Future<int> copyDiaryEntries({
    required AuthSession session,
    required DateTime sourceDay,
    required DateTime targetDay,
    String? mealType,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    final response = await _apiClient.postJson(
      AppConfig.userDiaryCopyUri(userId),
      session: session,
      body: {
        'source_day': _formatLogDay(sourceDay),
        'target_day': _formatLogDay(targetDay),
        if (mealType != null) 'meal_type': normalizeMealTypeOrThrow(mealType),
      },
    );
    return _readNullableInt(response?['items_copied']) ?? 0;
  }

  /// Logs calories (and optional macros) without choosing a food.
  Future<LogOutcome> quickAddCalories({
    required AuthSession session,
    required String mealType,
    required double calories,
    double? protein,
    double? carbs,
    double? fat,
    String? label,
    DateTime? logDate,
  }) async {
    if (calories <= 0) {
      throw const ApiFailure('Please enter calories greater than zero.');
    }
    final normalizedMealType = normalizeMealTypeOrThrow(mealType);
    final targetDate = logDate ?? DateTime.now();
    final trimmedLabel = label?.trim();
    final hasLabel = trimmedLabel != null && trimmedLabel.isNotEmpty;
    final body = <String, dynamic>{
      'log_date': targetDate.toIso8601String(),
      'meal_type': normalizedMealType,
      'calories': calories,
      'protein': ?protein,
      'carbs': ?carbs,
      'fat': ?fat,
      if (hasLabel) 'name': trimmedLabel,
    };

    try {
      final userId = await _fetchCurrentUserId(session: session);
      await _postQuickAdd(session: session, userId: userId, body: body);
      return LogOutcome.saved;
    } on ApiFailure catch (error) {
      return _queueOrRethrow(
        error,
        session: session,
        kind: PendingLogKind.quickAdd,
        date: targetDate,
        payload: {'body': body},
        display: {
          'meal_type': normalizedMealType,
          'name': hasLabel ? trimmedLabel : 'Quick add',
          'calories': calories,
          'protein': protein,
          'carbs': carbs,
          'fat': fat,
          'logged_at': targetDate.toIso8601String(),
        },
      );
    }
  }

  Future<void> _postQuickAdd({
    required AuthSession session,
    required int userId,
    required Map<String, dynamic> body,
  }) async {
    final response = await _apiClient.postJson(
      AppConfig.userQuickAddUri(userId),
      session: session,
      body: body,
    );
    if (response == null) {
      throw const ApiFailure(
        'The server returned an empty meal item response.',
      );
    }
  }

  /// Sends a diary log that was made offline. Throws [ApiFailure] if the
  /// server can't be reached or rejects it.
  Future<void> sendPendingLog({
    required AuthSession session,
    required PendingLog log,
  }) async {
    final payload = log.payload;
    switch (log.kind) {
      case PendingLogKind.mealItem:
        final item = payload['item'];
        final date = MealLoggingService._parseDateTime(payload['log_date']);
        final mealType = _normalizeMealType(payload['meal_type']?.toString());
        if (item is! Map<String, dynamic> || date == null || mealType == null) {
          throw const ApiFailure('This offline log is incomplete.');
        }
        await _postMealItem(
          session: session,
          userId: log.userId,
          date: date,
          mealType: mealType,
          itemBody: item,
        );
      case PendingLogKind.quickAdd:
        final body = payload['body'];
        if (body is! Map<String, dynamic>) {
          throw const ApiFailure('This offline log is incomplete.');
        }
        await _postQuickAdd(session: session, userId: log.userId, body: body);
      case PendingLogKind.recentFood:
        final body = payload['body'];
        final historyItemId = _readNullableInt(payload['history_item_id']);
        if (body is! Map<String, dynamic> || historyItemId == null) {
          throw const ApiFailure('This offline log is incomplete.');
        }
        await _postRecentFood(
          session: session,
          userId: log.userId,
          historyItemId: historyItemId,
          body: body,
        );
      case PendingLogKind.water:
      case PendingLogKind.weight:
        throw ArgumentError('Not a diary log: ${log.kind}');
    }
  }

  /// Keeps the log on the phone when the failure was the phone being
  /// offline. Any other failure is passed on as before.
  Future<LogOutcome> _queueOrRethrow(
    ApiFailure error, {
    required AuthSession session,
    required PendingLogKind kind,
    required DateTime date,
    required Map<String, dynamic> payload,
    required Map<String, dynamic> display,
  }) async {
    final queue = _queue;
    final userId = session.userId;
    if (!error.isNetworkError || queue == null || userId == null) {
      throw error;
    }
    await queue.add(
      userId: userId,
      kind: kind,
      logDay: pendingLogDay(date),
      payload: payload,
      display: display,
    );
    return LogOutcome.queued;
  }

  Future<void> deleteMealItem({
    required AuthSession session,
    required int mealItemId,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    await _apiClient.delete(
      AppConfig.userMealItemUri(userId, mealItemId),
      session: session,
    );
  }

  /// The day's diary from the server (or its saved copy when offline),
  /// plus any logs for that day still waiting to sync.
  Future<DiaryDayData> fetchDiaryDay({
    required AuthSession session,
    required DateTime date,
  }) async {
    DiaryDayData day;
    try {
      day = await _fetchDiaryDayFromServer(session: session, date: date);
    } on ApiFailure catch (error) {
      // Offline on a new day before the app saved a copy of it: it can only
      // hold what was logged on this phone, so start from an empty day.
      if (!error.isNetworkError || _queue == null || !isToday(date)) rethrow;
      day = DiaryDayData.empty(date);
    }
    return withPendingLogs(day, userId: session.userId);
  }

  static bool isToday(DateTime date) =>
      _isSameCalendarDay(date.toLocal(), DateTime.now());

  /// Adds the logs for [day] that are waiting to sync, marked as pending.
  DiaryDayData withPendingLogs(DiaryDayData day, {required int? userId}) {
    final queue = _queue;
    if (queue == null) return day;
    final pending = queue.forDay(
      userId,
      pendingLogDay(day.date),
      PendingLogKind.diaryKinds,
    );
    if (pending.isEmpty) return day;

    final itemsByMeal = <String, List<DiaryMealItem>>{
      for (final section in day.sections) section.mealType: [...section.items],
    };
    for (final log in pending) {
      final item = DiaryMealItem.fromPendingLog(log);
      if (item == null) continue;
      itemsByMeal.putIfAbsent(item.mealType, () => []).add(item);
    }
    return DiaryDayData(
      date: day.date,
      sections: mealTypes
          .map(
            (mealType) => DiaryMealSection(
              mealType: mealType,
              items: itemsByMeal[mealType] ?? const [],
            ),
          )
          .toList(growable: false),
    );
  }

  Future<DiaryDayData> _fetchDiaryDayFromServer({
    required AuthSession session,
    required DateTime date,
  }) async {
    final userId = await _fetchCurrentUserId(session: session);
    final logs = await _apiClient.getJsonList(
      AppConfig.userFoodLogsUri(userId, logDay: _formatLogDay(date)),
      session: session,
    );

    int? foodLogId;
    for (final log in logs) {
      final parsed = _parseDateTime(log['log_date']);
      final id = _readNullableInt(log['food_log_id']);
      if (parsed == null || id == null) continue;

      if (_isSameCalendarDay(parsed.toLocal(), date)) {
        foodLogId = id;
        break;
      }
    }

    if (foodLogId == null) {
      return DiaryDayData.empty(date);
    }

    final mealLogs = await _apiClient.getJsonList(
      AppConfig.userMealLogsUri(userId, foodLogId: foodLogId),
      session: session,
    );

    final sections = <String, DiaryMealSection>{
      for (final mealType in mealTypes)
        mealType: DiaryMealSection(mealType: mealType, items: const []),
    };

    for (final mealLog in mealLogs) {
      final mealLogId = _readNullableInt(mealLog['meal_log_id']);
      final mealType = _normalizeMealType(mealLog['meal_type']?.toString());
      if (mealLogId == null || mealType == null) continue;

      final itemsJson = await _apiClient.getJsonList(
        AppConfig.userMealItemsUri(userId, mealLogId: mealLogId),
        session: session,
      );

      final items =
          itemsJson
              .map(
                (itemJson) => DiaryMealItem.fromApi(
                  itemJson,
                  mealLogId: mealLogId,
                  mealType: mealType,
                ),
              )
              .toList()
            ..sort((left, right) => _compareMealItems(left, right));

      sections[mealType] = DiaryMealSection(mealType: mealType, items: items);
    }

    return DiaryDayData(
      date: date,
      sections: mealTypes
          .map((mealType) => sections[mealType]!)
          .toList(growable: false),
    );
  }

  Future<int> _ensureFoodLogForDate({
    required AuthSession session,
    required int userId,
    required DateTime date,
  }) async {
    final createdLog = await _apiClient.postJson(
      AppConfig.userFoodLogsUri(userId),
      session: session,
      body: {'log_date': date.toIso8601String()},
    );

    final createdId = _readNullableInt(createdLog?['food_log_id']);
    if (createdId == null) {
      throw const ApiFailure(
        'Unable to create a food log for the selected date.',
      );
    }

    return createdId;
  }

  Future<int> _ensureMealLog({
    required AuthSession session,
    required int userId,
    required int foodLogId,
    required String mealType,
    required DateTime mealLoggedAt,
  }) async {
    // Meal logs live under a FoodLog, so the FoodLog date is the canonical
    // diary day. meal_logged_at is currently stored as the selected diary date
    // as well, but it is not what the diary uses for day grouping.
    final logs = await _apiClient.getJsonList(
      AppConfig.userMealLogsUri(userId, foodLogId: foodLogId),
      session: session,
    );

    for (final log in logs) {
      final existingType = log['meal_type']?.toString().trim().toLowerCase();
      final mealLogId = _readNullableInt(log['meal_log_id']);
      if (mealLogId == null) continue;

      if (existingType == mealType.toLowerCase()) {
        return mealLogId;
      }
    }

    final createdMealLog = await _apiClient.postJson(
      AppConfig.userMealLogsUri(userId),
      session: session,
      body: {
        'food_log_id': foodLogId,
        'meal_type': mealType,
        'meal_logged_at': mealLoggedAt.toIso8601String(),
      },
    );

    final createdId = _readNullableInt(createdMealLog?['meal_log_id']);
    if (createdId == null) {
      throw const ApiFailure('Unable to create the selected meal log.');
    }

    return createdId;
  }

  Future<int> _fetchCurrentUserId({required AuthSession session}) async {
    final userJson = await _apiClient.getJson(
      AppConfig.userMeUri(),
      session: session,
    );

    final userId = _readNullableInt(userJson?['id']);
    if (userId == null || userId <= 0) {
      throw const ApiFailure('The server returned an invalid user id.');
    }

    return userId;
  }

  static DateTime? _parseDateTime(Object? value) {
    final text = value?.toString().trim();
    if (text == null || text.isEmpty) return null;
    return DateTime.tryParse(text);
  }

  static int? _readNullableInt(Object? value) {
    return switch (value) {
      int number => number,
      String number => int.tryParse(number),
      _ => null,
    };
  }

  static bool _isSameCalendarDay(DateTime left, DateTime right) {
    return left.year == right.year &&
        left.month == right.month &&
        left.day == right.day;
  }

  static String _formatLogDay(DateTime value) {
    final local = value.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static String? _normalizeMealType(String? rawValue) {
    if (rawValue == null) return null;
    final normalized = rawValue.trim().toLowerCase();
    for (final mealType in mealTypes) {
      if (mealType.toLowerCase() == normalized) {
        return mealType;
      }
    }
    return null;
  }

  static int _compareMealItems(DiaryMealItem left, DiaryMealItem right) {
    final leftTimestamp = left.loggedAt;
    final rightTimestamp = right.loggedAt;

    if (leftTimestamp == null && rightTimestamp == null) {
      return left.name.compareTo(right.name);
    }
    if (leftTimestamp == null) return 1;
    if (rightTimestamp == null) return -1;
    return leftTimestamp.compareTo(rightTimestamp);
  }
}

class DiaryDayData {
  const DiaryDayData({required this.date, required this.sections});

  final DateTime date;
  final List<DiaryMealSection> sections;

  factory DiaryDayData.empty(DateTime date) {
    return DiaryDayData(
      date: date,
      sections: MealLoggingService.mealTypes
          .map(
            (mealType) => DiaryMealSection(mealType: mealType, items: const []),
          )
          .toList(growable: false),
    );
  }

  double get totalCalories =>
      sections.fold(0, (sum, section) => sum + section.totalCalories);

  double get totalProtein =>
      sections.fold(0, (sum, section) => sum + section.totalProtein);

  double get totalCarbs =>
      sections.fold(0, (sum, section) => sum + section.totalCarbs);

  double get totalFat =>
      sections.fold(0, (sum, section) => sum + section.totalFat);

  double get totalFibre =>
      sections.fold(0, (sum, section) => sum + section.totalFibre);

  double get totalSugar =>
      sections.fold(0, (sum, section) => sum + section.totalSugar);

  int get totalItems =>
      sections.fold(0, (sum, section) => sum + section.items.length);

  int get mealsLogged =>
      sections.where((section) => section.items.isNotEmpty).length;
}

class DiaryMealSection {
  const DiaryMealSection({required this.mealType, required this.items});

  final String mealType;
  final List<DiaryMealItem> items;

  double get totalCalories =>
      items.fold(0, (sum, item) => sum + (item.calories ?? 0));

  double get totalProtein =>
      items.fold(0, (sum, item) => sum + (item.protein ?? 0));

  double get totalCarbs =>
      items.fold(0, (sum, item) => sum + (item.carbs ?? 0));

  double get totalFat => items.fold(0, (sum, item) => sum + (item.fat ?? 0));

  double get totalFibre =>
      items.fold(0, (sum, item) => sum + (item.fibre ?? 0));

  double get totalSugar =>
      items.fold(0, (sum, item) => sum + (item.sugar ?? 0));

  String get loggedSummary {
    final caloriesLabel = totalCalories == totalCalories.roundToDouble()
        ? totalCalories.toStringAsFixed(0)
        : totalCalories.toStringAsFixed(1);

    if (items.isEmpty) {
      return 'No items logged';
    }

    final itemLabel = items.length == 1 ? 'item' : 'items';
    return '$caloriesLabel kcal across ${items.length} $itemLabel';
  }
}

class DiaryMealItem {
  const DiaryMealItem({
    required this.id,
    required this.mealLogId,
    required this.mealType,
    required this.name,
    this.mealGroupId,
    this.mealGroupName,
    Object? servingSize,
    this.unit = FoodUnit.grams,
    this.quantity,
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.fibre,
    this.sugar,
    this.loggedAt,
    this.isPending = false,
  }) : _servingSize = servingSize;

  /// What [servingSize] is measured in: ml for a drink.
  final FoodUnit unit;

  /// An item logged offline that has not reached the server yet. It has no
  /// server id (its [id] is negative), so it can't be edited until it syncs.
  final bool isPending;

  static DiaryMealItem? fromPendingLog(PendingLog log) {
    final display = log.display;
    final mealType = MealLoggingService._normalizeMealType(
      display['meal_type']?.toString(),
    );
    final name = display['name']?.toString().trim() ?? '';
    if (mealType == null || name.isEmpty) return null;
    return DiaryMealItem(
      id: log.localId,
      mealLogId: -1,
      mealType: mealType,
      name: name,
      servingSize: display['serving_size'],
      unit: FoodUnit.fromApi(display['serving_unit']),
      quantity: _parseNullableDouble(display['quantity']),
      calories: _parseNullableDouble(display['calories']),
      protein: _parseNullableDouble(display['protein']),
      carbs: _parseNullableDouble(display['carbs']),
      fat: _parseNullableDouble(display['fat']),
      fibre: _parseNullableDouble(display['fibre']),
      sugar: _parseNullableDouble(display['sugar']),
      loggedAt: MealLoggingService._parseDateTime(display['logged_at']),
      isPending: true,
    );
  }

  final int id;
  final int mealLogId;
  final String mealType;
  final String name;
  final String? mealGroupId;
  final String? mealGroupName;
  final Object? _servingSize;
  final double? quantity;
  final double? calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fibre;
  final double? sugar;
  final DateTime? loggedAt;

  int? get servingSize => _readServingSizeValue(_servingSize);

  bool get isGroupedSavedMealItem =>
      mealGroupId != null &&
      mealGroupId!.trim().isNotEmpty &&
      mealGroupName != null &&
      mealGroupName!.trim().isNotEmpty;

  factory DiaryMealItem.fromApi(
    Map<String, dynamic> json, {
    required int mealLogId,
    required String mealType,
  }) {
    final id = MealLoggingService._readNullableInt(json['meal_item_id']);
    final name = json['meal_name']?.toString().trim() ?? '';
    if (id == null || name.isEmpty) {
      throw const ApiFailure('The server returned an invalid meal item.');
    }

    return DiaryMealItem(
      id: id,
      mealLogId:
          MealLoggingService._readNullableInt(json['meal_log_id']) ?? mealLogId,
      mealType:
          MealLoggingService._normalizeMealType(
            json['meal_type']?.toString(),
          ) ??
          mealType,
      name: name,
      mealGroupId: _parseNullableString(json['meal_group_id']),
      mealGroupName: _parseNullableString(json['meal_group_name']),
      servingSize: json['serving_size'],
      unit: FoodUnit.fromApi(json['serving_unit']),
      quantity: _parseNullableDouble(json['quantity']),
      calories: _parseNullableDouble(json['calories']),
      protein: _parseNullableDouble(json['protein']),
      carbs: _parseNullableDouble(json['carbs']),
      fat: _parseNullableDouble(json['fat']),
      fibre: _parseNullableDouble(json['fibre']),
      sugar: _parseNullableDouble(json['sugar']),
      loggedAt: MealLoggingService._parseDateTime(json['meal_logged_at']),
    );
  }

  /// The amount in [servingSize], in g or ml (1 ml counts as 1 g).
  static double? parseServingSizeGrams(String servingSize) =>
      parseFoodAmount(servingSize)?.amount;

  String get defaultServingSize {
    final value = servingSize;
    if (value == null || value <= 0) {
      return '';
    }
    return '$value${unit.suffix}';
  }

  /// The logged totals for [servingQuantity] servings instead of [quantity].
  ResolvedFoodNutrients scaledTo(double servingQuantity) {
    final logged = quantity == null || quantity! <= 0 ? 1.0 : quantity!;
    final factor = servingQuantity / logged;
    return ResolvedFoodNutrients(
      calories: _scaleNullable(calories, factor),
      protein: _scaleNullable(protein, factor),
      carbs: _scaleNullable(carbs, factor),
      fat: _scaleNullable(fat, factor),
      fibre: _scaleNullable(fibre, factor),
      sugar: _scaleNullable(sugar, factor),
    );
  }

  ResolvedFoodNutrients get nutrientsPer100g {
    final totalGrams = totalGramsLogged;
    return ResolvedFoodNutrients(
      calories: _derivePer100g(calories, totalGrams),
      protein: _derivePer100g(protein, totalGrams),
      carbs: _derivePer100g(carbs, totalGrams),
      fat: _derivePer100g(fat, totalGrams),
      fibre: _derivePer100g(fibre, totalGrams),
      sugar: _derivePer100g(sugar, totalGrams),
    );
  }

  double? get totalGramsLogged {
    final gramsPerServing = servingSize;
    final servingQuantity = quantity;
    if (gramsPerServing == null || gramsPerServing <= 0) {
      return null;
    }
    if (servingQuantity == null || servingQuantity <= 0) {
      return null;
    }

    return gramsPerServing * servingQuantity;
  }

  ResolvedFoodNutrients resolveNutrientsForServingSize(
    String servingSize,
    double servingQuantity,
  ) {
    final grams = parseServingSizeGrams(servingSize);
    if (grams == null || grams <= 0 || servingQuantity <= 0) {
      return const ResolvedFoodNutrients();
    }

    final factor = (grams * servingQuantity) / 100;
    final per100g = nutrientsPer100g;
    return ResolvedFoodNutrients(
      calories: _scaleNullable(per100g.calories, factor),
      protein: _scaleNullable(per100g.protein, factor),
      carbs: _scaleNullable(per100g.carbs, factor),
      fat: _scaleNullable(per100g.fat, factor),
      fibre: _scaleNullable(per100g.fibre, factor),
      sugar: _scaleNullable(per100g.sugar, factor),
    );
  }
}

String? _parseNullableString(Object? value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty) {
    return null;
  }
  return text;
}

double? _parseNullableDouble(Object? value) {
  return switch (value) {
    int number => number.toDouble(),
    double number => number,
    String number => double.tryParse(number),
    _ => null,
  };
}

double? _scaleNullable(double? value, double factor) {
  if (value == null) return null;
  return value * factor;
}

double? _derivePer100g(double? total, double? grams) {
  if (total == null || grams == null || grams <= 0) {
    return null;
  }

  return (total / grams) * 100;
}

int _parseServingSizeToInt(String servingSize) {
  final grams = DiaryMealItem.parseServingSizeGrams(servingSize);
  if (grams == null || grams <= 0) {
    throw const ApiFailure(
      'Please enter the serving size as a number, for example 30.',
    );
  }

  return grams.round();
}

int? _readServingSizeValue(Object? value) {
  return switch (value) {
    int number => number,
    double number => number.round(),
    String text => () {
      final trimmed = text.trim();
      if (trimmed.isEmpty) return null;
      final direct = int.tryParse(trimmed);
      if (direct != null) return direct;
      final grams = DiaryMealItem.parseServingSizeGrams(trimmed);
      return grams?.round();
    }(),
    _ => null,
  };
}
