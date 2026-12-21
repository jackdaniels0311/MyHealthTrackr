import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/pages/describe_meal_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_photo_picker.dart';
import 'package:myhealthtrackr/services/meal_estimate_service.dart';

import 'support/fake_api_client.dart';

const _estimateRoute = 'POST /users/1/meal-estimates';
const _logRoute = 'POST /users/1/meal-estimates/log';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

const _eggs = {
  'name': 'Fried eggs',
  'amount': 120,
  'unit': 'g',
  'calories': 240.0,
  'protein': 16.0,
  'carbs': 1.0,
  'fat': 18.0,
  'fibre': 0.0,
  'sugar': 0.5,
};
const _latte = {
  'name': 'Latte',
  'amount': 300,
  'unit': 'ml',
  'calories': 150.0,
  'protein': 8.0,
  'carbs': 12.0,
  'fat': 7.0,
  'fibre': 0.0,
  'sugar': 12.0,
};

class _SignedInController extends AuthController {
  @override
  Future<T> withAuthenticatedSession<T>(
    Future<T> Function(AuthSession session) action,
  ) => action(fakeSession());
}

class _FakePicker extends FoodPhotoPicker {
  const _FakePicker();

  @override
  Future<Uint8List?> pick({required bool fromCamera}) async => _pixel;
}

void main() {
  late FakeApiClient api;
  String? poppedMeal;

  setUp(() {
    poppedMeal = null;
    api = FakeApiClient({
      _estimateRoute: {
        'items': [_eggs, _latte],
        'estimate_notice': 'Estimates',
      },
      _logRoute: {'food_log_id': 1, 'meal_log_id': 1, 'items_created': 2},
    });
  });

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AuthScope(
        controller: _SignedInController(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                poppedMeal = await Navigator.of(context).push<String>(
                  MaterialPageRoute<String>(
                    builder: (_) => DescribeMealPage(
                      initialMealType: 'Lunch',
                      logDate: DateTime(2026, 12, 20, 13),
                      service: MealEstimateService(apiClient: api),
                      photoPicker: const _FakePicker(),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> describeAndEstimate(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'two eggs and a latte');
    await tester.pump();
    await tester.tap(find.text('Estimate meal'));
    await tester.pumpAndSettle();
  }

  testWidgets('estimates a sentence, then logs what the user checked', (
    tester,
  ) async {
    await pumpPage(tester);

    // Nothing to send yet.
    await tester.tap(find.text('Estimate meal'));
    await tester.pump();
    expect(api.requests, isEmpty);

    await describeAndEstimate(tester);
    expect(api.requestsTo(_estimateRoute).single.body, {
      'text': 'two eggs and a latte',
    });
    expect(find.text('Check your meal'), findsOneWidget);
    expect(find.text('Total: 390 kcal'), findsOneWidget);
    expect(api.requestsTo(_logRoute), isEmpty);

    // Halving the eggs halves their nutrition.
    await tester.tap(find.text('Fried eggs'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '120'), '60');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('60g • 120 kcal'), findsOneWidget);
    expect(find.text('Total: 270 kcal'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove Latte'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Dinner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 item to Dinner'));
    await tester.pumpAndSettle();

    final body = api.requestsTo(_logRoute).single.body!;
    expect(body['meal_type'], 'Dinner');
    expect(body['log_date'], startsWith('2026-12-20'));
    final item = (body['items'] as List).single as Map<String, dynamic>;
    expect(item['name'], 'Fried eggs');
    expect(item['amount'], 60);
    expect(item['calories'], 120);
    expect(item['sugar'], 0.25);
    expect(poppedMeal, 'Dinner');
  });

  testWidgets('sends a photo on its own', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove photo'), findsOneWidget);

    await tester.tap(find.text('Estimate meal'));
    await tester.pumpAndSettle();
    expect(api.requestsTo(_estimateRoute).single.body, {
      'image_base64': base64Encode(_pixel),
    });
    expect(find.text('Latte'), findsOneWidget);
  });

  testWidgets('keeps the description when the estimate fails', (tester) async {
    api.on(_estimateRoute, const ApiFailure('No food was found in that.'));
    await pumpPage(tester);
    await describeAndEstimate(tester);

    expect(find.text('No food was found in that.'), findsOneWidget);
    expect(find.text('two eggs and a latte'), findsOneWidget);
    expect(find.text('Estimate meal'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('back from checking returns to the description', (tester) async {
    await pumpPage(tester);
    await describeAndEstimate(tester);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('two eggs and a latte'), findsOneWidget);
    expect(find.text('Estimate meal'), findsOneWidget);
  });

  test('an estimate with an unreadable food is rejected', () async {
    api.on(_estimateRoute, {
      'items': [
        _eggs,
        {'name': 'Toast'},
      ],
    });
    await expectLater(
      MealEstimateService(
        apiClient: api,
      ).estimate(session: fakeSession(), text: 'eggs'),
      throwsA(isA<ApiFailure>()),
    );
  });
}
