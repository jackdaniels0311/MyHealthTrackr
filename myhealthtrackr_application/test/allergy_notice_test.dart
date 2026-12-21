import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/food_allergy_check.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/widgets/add_food_sheet.dart';
import 'package:myhealthtrackr/widgets/allergy_notice.dart';

import 'support/fake_api_client.dart';

FoodProduct _product(FoodAllergyCheck? check) => FoodProduct(
  barcode: '123',
  name: 'Choc bar',
  sourceId: '123',
  source: 'open_food_facts',
  nutrients: const FoodProductNutrients(caloriesPer100g: 500),
  allergyCheck: check,
);

Future<void> _pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

void main() {
  group('FoodAllergyCheck', () {
    test('reads the API and words each result', () {
      final check = FoodAllergyCheck.fromApi({
        'contains': ['dairy', 'eggs'],
        'likely': ['wheat'],
        'may_contain': ['peanuts', 'tree nuts', 'sesame'],
        'not_listed': ['fish', 'soy'],
        'unknown': ['kiwi'],
        'complete': false,
      })!;

      expect(check.isComplete, isFalse);
      expect(check.warnings, [
        'Contains dairy and eggs',
        'Likely contains wheat',
        'May contain peanuts, tree nuts and sesame',
      ]);
      expect(
        check.note,
        'No fish or soy listed. No details about kiwi for this food.',
      );
    });

    test('is null without saved allergies or from an older API', () {
      expect(FoodAllergyCheck.fromApi(null), isNull);
    });

    test('stays on a food when it is starred', () {
      const check = FoodAllergyCheck(contains: ['dairy']);
      expect(_product(check).withFavourite(true).allergyCheck, check);
    });
  });

  test('barcode lookup sends the session so allergies are checked', () async {
    final session = fakeSession();
    final api = FakeApiClient({
      'GET /foods/barcode/123': {
        'barcode': '123',
        'name': 'Choc bar',
        'source_id': '123',
        'source': 'open_food_facts',
        'allergy_check': {
          'contains': ['dairy'],
        },
      },
    });

    final product = await FoodService(
      apiClient: api,
    ).lookupFoodByBarcode('123', session: session);

    expect(api.requests.single.session, session);
    expect(product.allergyCheck?.contains, ['dairy']);
  });

  testWidgets('the add-food sheet warns above the amount', (tester) async {
    await _pump(
      tester,
      AddFoodSheet(
        product: _product(const FoodAllergyCheck(contains: ['dairy'])),
        initialMealType: 'Lunch',
      ),
    );

    expect(find.text('Contains dairy'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Contains dairy')).dy,
      lessThan(tester.getTopLeft(find.text('Amount')).dy),
    );
    expect(find.text('Add to Lunch'), findsOneWidget);
  });

  testWidgets('never calls a food safe', (tester) async {
    await _pump(
      tester,
      AllergyNotice(
        product: _product(const FoodAllergyCheck(notListed: ['eggs'])),
      ),
    );

    expect(
      find.text('No eggs listed. Always check the label.'),
      findsOneWidget,
    );
  });

  testWidgets('shows nothing without saved allergies', (tester) async {
    await _pump(tester, AllergyNotice(product: _product(null)));

    expect(find.byType(Text), findsNothing);
  });

  testWidgets('looks up the ingredients a search result lacks', (tester) async {
    final lookup = Completer<FoodAllergyCheck?>();
    await _pump(
      tester,
      AllergyNotice(
        product: _product(
          const FoodAllergyCheck(unknown: ['kiwi'], isComplete: false),
        ),
        lookUp: () => lookup.future,
      ),
    );
    expect(find.text('Checking the ingredients…'), findsOneWidget);

    lookup.complete(const FoodAllergyCheck(contains: ['kiwi']));
    await tester.pumpAndSettle();

    expect(find.text('Contains kiwi'), findsOneWidget);
    expect(find.text('Checking the ingredients…'), findsNothing);
  });

  testWidgets('keeps the search result when the lookup fails', (tester) async {
    await _pump(
      tester,
      AllergyNotice(
        product: _product(
          const FoodAllergyCheck(
            mayContain: ['nuts'],
            notListed: ['eggs'],
            isComplete: false,
          ),
        ),
        lookUp: () async => throw Exception('offline'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('May contain nuts'), findsOneWidget);
    expect(find.textContaining('No eggs listed'), findsNothing);
    expect(
      find.text(
        "Couldn't get the full allergen details. Always check the label.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('list badge only shows for a warning', (tester) async {
    await _pump(
      tester,
      const Column(
        children: [
          AllergyBadge(check: FoodAllergyCheck(notListed: ['eggs'])),
          AllergyBadge(check: FoodAllergyCheck(mayContain: ['nuts'])),
        ],
      ),
    );

    expect(find.byType(Text), findsOneWidget);
    expect(find.text('May contain nuts'), findsOneWidget);
  });
}
