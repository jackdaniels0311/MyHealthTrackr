import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/auth_token_store.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/offline/connectivity_status.dart';
import 'package:myhealthtrackr/services/offline/offline_cache.dart';
import 'package:myhealthtrackr/services/offline/offline_sync.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_client.dart';

const oats = FoodProduct(
  barcode: '1',
  name: 'Oats',
  brand: 'Quaker',
  sourceId: '1',
  source: 'open_food_facts',
  nutrients: FoodProductNutrients(caloriesPer100g: 380, proteinPer100g: 12),
);

const recentToast = FoodProduct(
  barcode: '',
  name: 'Toast (Hovis)',
  sourceId: '55',
  source: 'user_history',
  servingSize: '40g',
  servingQuantity: 2,
  nutrients: FoodProductNutrients(caloriesPerServing: 200),
);

/// An API whose every request fails as if the phone were offline.
FakeApiClient offlineApi() {
  const offline = ApiFailure.offline();
  return FakeApiClient({
    'GET /users/me': offline,
    'GET /users/1/food-logs': offline,
    'POST /users/1/food-logs': offline,
    'POST /users/1/quick-add': offline,
    'POST /users/1/recent-foods/55/log': offline,
    'POST /users/1/water-entries': offline,
    'POST /users/1/weight-entries': offline,
  });
}

void main() {
  final session = fakeSession();
  final day = DateTime(2026, 12, 9, 8);
  late PendingSyncQueue queue;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ConnectivityStatus.instance.reset();
    queue = PendingSyncQueue();
  });

  group('OfflineCache', () {
    test('only caches the user\'s own data and the recent foods list', () {
      bool cacheable(String path) =>
          OfflineCache.isCacheable(Uri.parse('http://api$path'));
      expect(cacheable('/users/1/food-logs?log_day=2026-12-09'), isTrue);
      expect(cacheable('/users/me'), isTrue);
      expect(cacheable('/users/me/foods/search?q=&meal_type=Lunch'), isTrue);
      expect(cacheable('/users/me/foods/search?q=oats'), isFalse);
      expect(cacheable('/foods/barcode/123'), isFalse);
      expect(cacheable('/foods/search?q=oats'), isFalse);
    });

    test('survives an app restart and drops the oldest past the cap', () async {
      final cache = OfflineCache(maxEntries: 2);
      Uri uri(String path) => Uri.parse('http://api$path');
      await cache.write(uri('/users/1/a'), session, {'n': 1});
      await cache.write(uri('/users/1/b'), session, {'n': 2});
      await cache.write(uri('/users/1/c'), session, {'n': 3});
      await cache.flush();

      final reopened = OfflineCache();
      expect(await reopened.read(uri('/users/1/a'), session), isNull);
      expect((await reopened.read(uri('/users/1/c'), session))?.json, {'n': 3});

      await reopened.clear();
      expect(await OfflineCache().read(uri('/users/1/c'), session), isNull);
    });
  });

  group('PendingSyncQueue', () {
    test('keeps logs on the phone across restarts', () async {
      await queue.add(
        userId: 1,
        kind: PendingLogKind.water,
        logDay: '2026-12-09',
        payload: {
          'body': {'amount_ml': 250},
        },
      );
      await queue.add(
        userId: 2,
        kind: PendingLogKind.weight,
        payload: {'body': <String, Object>{}},
      );

      final reopened = PendingSyncQueue();
      await reopened.load();
      expect(reopened.all, hasLength(2));
      expect(reopened.countFor(1), 1);
      expect(reopened.forDay(1, '2026-12-09', {PendingLogKind.water}), [
        isA<PendingLog>().having((log) => log.payload, 'payload', {
          'body': {'amount_ml': 250},
        }),
      ]);
      expect(reopened.forDay(1, '2026-12-10', {PendingLogKind.water}), isEmpty);

      await reopened.remove(reopened.forUser(1).single.id);
      final again = PendingSyncQueue();
      await again.load();
      expect(again.countFor(1), 0);
      expect(again.countFor(2), 1);
    });
  });

  group('logging offline', () {
    test('a food is queued and shown in the diary as pending', () async {
      final api = offlineApi();
      final service = MealLoggingService(apiClient: api, queue: queue);

      final outcome = await service.addFoodToMeal(
        session: session,
        product: oats,
        mealType: 'Breakfast',
        servingSize: '40g',
        servingQuantity: 2,
        logDate: day,
      );

      expect(outcome, LogOutcome.queued);
      final log = queue.all.single;
      expect(log.kind, PendingLogKind.mealItem);
      expect(log.userId, 1);
      expect(log.logDay, '2026-12-09');
      expect(log.payload['meal_type'], 'Breakfast');
      expect(log.payload['item'], containsPair('meal_name', 'Oats (Quaker)'));
      expect(log.payload['item'], containsPair('calories', 304.0));

      final diary = service.withPendingLogs(DiaryDayData.empty(day), userId: 1);
      final item = diary.sections.first.items.single;
      expect(item.isPending, isTrue);
      expect(item.id, isNegative);
      expect(item.name, 'Oats (Quaker)');
      expect(item.calories, 304);
      expect(item.servingSize, 40);
      expect(diary.totalCalories, 304);

      // Not shown on other days or for other users.
      expect(
        service
            .withPendingLogs(
              DiaryDayData.empty(DateTime(2026, 12, 10)),
              userId: 1,
            )
            .totalItems,
        0,
      );
      expect(
        service.withPendingLogs(DiaryDayData.empty(day), userId: 2).totalItems,
        0,
      );
    });

    test('today starts empty offline when no copy was saved yet', () async {
      final service = MealLoggingService(apiClient: offlineApi(), queue: queue);
      final today = DateTime.now();
      await service.quickAddCalories(
        session: session,
        mealType: 'Dinner',
        calories: 600,
      );

      final diary = await service.fetchDiaryDay(session: session, date: today);
      expect(diary.totalItems, 1);
      expect(diary.totalCalories, 600);

      // Other days aren't guessed at.
      await expectLater(
        service.fetchDiaryDay(session: session, date: day),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('quick add and recent foods are queued', () async {
      final service = MealLoggingService(apiClient: offlineApi(), queue: queue);

      expect(
        await service.quickAddCalories(
          session: session,
          mealType: 'Lunch',
          calories: 450,
          protein: 20,
          label: ' Sandwich ',
          logDate: day,
        ),
        LogOutcome.queued,
      );
      expect(
        await service.logRecentFood(
          session: session,
          product: recentToast,
          mealType: 'Snacks',
          logDate: day,
        ),
        LogOutcome.queued,
      );

      expect(queue.all.map((log) => log.kind), [
        PendingLogKind.quickAdd,
        PendingLogKind.recentFood,
      ]);
      expect(queue.all.first.payload['body'], {
        'log_date': day.toIso8601String(),
        'meal_type': 'Lunch',
        'calories': 450.0,
        'protein': 20.0,
        'name': 'Sandwich',
      });

      final diary = service.withPendingLogs(DiaryDayData.empty(day), userId: 1);
      final lunch = diary.sections.firstWhere((s) => s.mealType == 'Lunch');
      final snacks = diary.sections.firstWhere((s) => s.mealType == 'Snacks');
      expect(lunch.items.single.name, 'Sandwich');
      expect(snacks.items.single.name, 'Toast');
      expect(snacks.items.single.calories, 200);
    });

    test('a server rejection is not queued', () async {
      final api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'POST /users/1/quick-add': const ApiFailure('Bad day', statusCode: 422),
      });
      final service = MealLoggingService(apiClient: api, queue: queue);
      await expectLater(
        service.quickAddCalories(
          session: session,
          mealType: 'Lunch',
          calories: 100,
        ),
        throwsA(isA<ApiFailure>().having((e) => e.statusCode, 'status', 422)),
      );
      expect(queue.all, isEmpty);
    });

    test('without a queue, offline failures are passed on as before', () async {
      final service = MealLoggingService(apiClient: offlineApi());
      await expectLater(
        service.quickAddCalories(
          session: session,
          mealType: 'Lunch',
          calories: 100,
        ),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('water is queued and added to the day as pending', () async {
      final api = offlineApi()
        ..on('GET /users/me', {'id': 1})
        ..on('GET /users/1/water-summary', {
          'target_ml': 2000,
          'entries': [
            {
              'water_entry_id': 3,
              'amount_ml': 500,
              'log_day': '2026-12-09',
              'logged_at': '2026-12-09T07:00:00Z',
            },
          ],
        });
      // The summary comes from the saved copy; the post can't get through.
      final service = WaterService(apiClient: api, queue: queue);

      final entry = await service.addEntry(
        session: session,
        amountMl: 250,
        date: day,
      );
      expect(entry.isPending, isTrue);
      expect(entry.amountMl, 250);

      final water = await service.fetchDay(session: session, date: day);
      expect(water.totalMl, 750);
      expect(water.entries.last.isPending, isTrue);
      expect(water.entries.first.isPending, isFalse);
    });

    test(
      'a weight is queued with its time pinned and merged in order',
      () async {
        final api = offlineApi()
          ..on('GET /users/me', {'id': 1})
          ..on('GET /users/1/weight-entries', [
            {
              'weight_entry_id': 1,
              'user_id': 1,
              'weight_kg': 80,
              'recorded_at': '2026-12-01T08:00:00Z',
            },
            {
              'weight_entry_id': 2,
              'user_id': 1,
              'weight_kg': 79,
              'recorded_at': '2026-12-20T08:00:00Z',
            },
          ]);
        final service = WeightHistoryService(apiClient: api, queue: queue);

        final entry = await service.logCurrentWeight(
          session: session,
          weightKg: 79.5,
          recordedAt: DateTime.utc(2026, 12, 9, 7),
        );
        expect(entry.isPending, isTrue);
        expect(queue.all.single.payload['body'], {
          'weight_kg': 79.5,
          'recorded_at': '2026-12-09T07:00:00.000Z',
        });

        final entries = await service.fetchWeightEntries(session: session);
        expect(entries.map((e) => e.weightKg), [80, 79.5, 79]);
        expect(entries[1].isPending, isTrue);
      },
    );
  });

  group('AuthController offline', () {
    test('stays signed in when the refresh cannot reach the server', () async {
      final expired = fakeJwt(userId: 4, validFor: const Duration(hours: -1));
      final store = _MemoryTokenStore()
        ..values['auth.access_token'] = expired
        ..values['auth.refresh_token'] = fakeJwt(
          userId: 4,
          validFor: const Duration(days: 7),
        )
        ..values['auth.token_type'] = 'bearer';
      final auth = AuthController(
        authService: _OfflineAuthService(),
        tokenStore: store,
      );

      await auth.restoreSession();

      expect(auth.status, AuthStatus.authenticated);
      expect(auth.session?.userId, 4);
      expect(store.values['auth.access_token'], expired);
      expect((await auth.ensureValidSession())?.accessToken, expired);
    });

    test('still signs out when the server refuses the refresh', () async {
      final store = _MemoryTokenStore()
        ..values['auth.access_token'] = fakeJwt(
          userId: 4,
          validFor: const Duration(hours: -1),
        )
        ..values['auth.refresh_token'] = 'refresh'
        ..values['auth.token_type'] = 'bearer';
      final auth = AuthController(
        authService: _RefusingAuthService(),
        tokenStore: store,
      );

      await auth.restoreSession();

      expect(auth.status, AuthStatus.unauthenticated);
      expect(store.values, isEmpty);
    });
  });

  group('OfflineSync', () {
    late FakeApiClient api;
    late AuthController auth;
    late OfflineSync sync;

    Future<void> queueLogs() async {
      final offline = offlineApi();
      await MealLoggingService(
        apiClient: offline,
        queue: queue,
      ).quickAddCalories(
        session: session,
        mealType: 'Lunch',
        calories: 300,
        logDate: day,
      );
      await WaterService(
        apiClient: offline,
        queue: queue,
      ).addEntry(session: session, amountMl: 330, date: day);
      await WeightHistoryService(
        apiClient: offline,
        queue: queue,
      ).logCurrentWeight(session: session, weightKg: 80);
      await MealLoggingService(apiClient: offline, queue: queue).addFoodToMeal(
        session: session,
        product: oats,
        mealType: 'Dinner',
        servingSize: '100g',
        servingQuantity: 1,
        logDate: day,
      );
    }

    setUp(() async {
      api = FakeApiClient({
        'GET /users/me': {'id': 1},
        'GET /users/me/foods/search': <Map<String, dynamic>>[],
        'POST /users/1/quick-add': {'meal_item_id': 1},
        'POST /users/1/water-entries': {
          'water_entry_id': 2,
          'amount_ml': 330,
          'log_day': '2026-12-09',
          'logged_at': '2026-12-09T08:00:00Z',
        },
        'POST /users/1/weight-entries': {
          'weight_entry_id': 3,
          'user_id': 1,
          'weight_kg': 80,
          'recorded_at': '2026-12-09T08:00:00Z',
        },
        'POST /users/1/food-logs': {'food_log_id': 7},
        'GET /users/1/meal-logs': <Map<String, dynamic>>[],
        'POST /users/1/meal-logs': {'meal_log_id': 10},
        'POST /users/1/meal-items': {'meal_item_id': 99},
      });
      final store = _MemoryTokenStore()
        ..values['auth.access_token'] = session.accessToken
        ..values['auth.refresh_token'] = session.refreshToken
        ..values['auth.token_type'] = 'bearer';
      auth = AuthController(
        authService: _OfflineAuthService(),
        tokenStore: store,
      );
      await auth.restoreSession();
      sync = OfflineSync(
        queue: queue,
        auth: auth,
        mealLoggingService: MealLoggingService(apiClient: api, queue: queue),
        waterService: WaterService(apiClient: api, queue: queue),
        weightHistoryService: WeightHistoryService(
          apiClient: api,
          queue: queue,
        ),
        foodService: FoodService(apiClient: api),
      );
    });

    test('sends every log in order and empties the queue', () async {
      await queueLogs();
      expect(sync.pendingCount, 4);

      expect(await sync.syncNow(), 4);

      expect(queue.all, isEmpty);
      expect(sync.syncedRevision, 1);
      final posts = api.requests
          .where((r) => r.method == 'POST')
          .map((r) => r.uri.path)
          .toList();
      expect(posts, [
        '/users/1/quick-add',
        '/users/1/water-entries',
        '/users/1/weight-entries',
        '/users/1/food-logs',
        '/users/1/meal-logs',
        '/users/1/meal-items',
      ]);
      expect(api.requestsTo('POST /users/1/meal-items').single.body, {
        'meal_log_id': 10,
        'meal_name': 'Oats (Quaker)',
        'serving_size': 100,
        'quantity': 1.0,
        'calories': 380.0,
        'protein': 12.0,
        'carbs': null,
        'fat': null,
        'fibre': null,
        'sugar': null,
        'meal_logged_at': day.toIso8601String(),
      });
    });

    test('stops at the first log that is still offline', () async {
      await queueLogs();
      api.on('POST /users/1/water-entries', const ApiFailure.offline());

      expect(await sync.syncNow(), 1);

      expect(queue.all.map((log) => log.kind), [
        PendingLogKind.water,
        PendingLogKind.weight,
        PendingLogKind.mealItem,
      ]);
      expect(sync.lastError, isNull);
    });

    test('drops a log the server rejects and says so', () async {
      await queueLogs();
      api.on(
        'POST /users/1/quick-add',
        const ApiFailure('Invalid day', statusCode: 422),
      );

      expect(await sync.syncNow(), 3);

      expect(queue.all, isEmpty);
      expect(sync.lastError, contains('Invalid day'));
    });

    test('only sends the signed-in user\'s logs', () async {
      await queue.add(
        userId: 2,
        kind: PendingLogKind.quickAdd,
        payload: {'body': <String, Object>{}},
      );
      expect(sync.pendingCount, 0);
      expect(await sync.syncNow(), 0);
      expect(queue.all, hasLength(1));
    });
  });

  group('PendingSyncIndicator', () {
    Future<OfflineSync> buildSync() async {
      final store = _MemoryTokenStore()
        ..values['auth.access_token'] = session.accessToken
        ..values['auth.refresh_token'] = session.refreshToken
        ..values['auth.token_type'] = 'bearer';
      final auth = AuthController(
        authService: _OfflineAuthService(),
        tokenStore: store,
      );
      await auth.restoreSession();
      return OfflineSync(queue: queue, auth: auth);
    }

    Widget wrap(OfflineSync sync) => MaterialApp(
      home: Scaffold(body: PendingSyncIndicator(sync: sync)),
    );

    testWidgets('is hidden when online with nothing waiting', (tester) async {
      final sync = (await tester.runAsync(buildSync))!;
      await tester.pumpWidget(wrap(sync));
      expect(find.byType(InkWell), findsNothing);
      expect(find.textContaining('sync'), findsNothing);
      expect(find.textContaining('Offline'), findsNothing);
    });

    testWidgets('shows offline, then the number of waiting logs', (
      tester,
    ) async {
      final sync = (await tester.runAsync(buildSync))!;
      await tester.pumpWidget(wrap(sync));

      ConnectivityStatus.instance.reportOffline();
      // Once started, OfflineSync relays these changes; rebuild directly here.
      await tester.pumpWidget(wrap(sync));
      expect(find.textContaining('Offline'), findsOneWidget);

      await tester.runAsync(() async {
        await queue.add(
          userId: 1,
          kind: PendingLogKind.water,
          payload: {'body': <String, Object>{}},
        );
        await queue.add(
          userId: 1,
          kind: PendingLogKind.water,
          payload: {'body': <String, Object>{}},
        );
      });
      await tester.pumpWidget(wrap(sync));
      expect(
        find.text('2 logs saved on this phone, waiting to sync'),
        findsOneWidget,
      );
      expect(find.text('Sync now'), findsOneWidget);
    });
  });
}

class _MemoryTokenStore implements AuthTokenStore {
  final values = <String, String>{};

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

class _OfflineAuthService extends AuthService {
  @override
  Future<AuthSession> refresh({required String refreshToken}) async {
    throw const AuthFailure(
      'Unable to reach the server.',
      isNetworkError: true,
    );
  }
}

class _RefusingAuthService extends AuthService {
  @override
  Future<AuthSession> refresh({required String refreshToken}) async {
    throw const AuthFailure('Your session has expired.');
  }
}
