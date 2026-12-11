import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/widgets/add_food_sheet.dart';

const _oats = FoodProduct(
  barcode: '123',
  name: 'Porridge oats',
  sourceId: '123',
  source: 'open_food_facts',
  brand: 'Oat Co',
  servingSize: '40g',
  nutrients: FoodProductNutrients(
    caloriesPer100g: 375,
    proteinPer100g: 12.5,
    carbsPer100g: 60,
    fatPer100g: 8,
  ),
);

const _noServing = FoodProduct(
  barcode: '456',
  name: 'Rice',
  sourceId: '456',
  source: 'open_food_facts',
  nutrients: FoodProductNutrients(caloriesPer100g: 130),
);

Future<void> _pump(WidgetTester tester, FoodProduct product) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AddFoodSheet(product: product, initialMealType: 'Lunch'),
      ),
    ),
  );
}

void main() {
  testWidgets('starts at one serving and previews its calories', (
    tester,
  ) async {
    await _pump(tester, _oats);

    expect(find.text('Servings of 40g'), findsOneWidget);
    expect(find.text('150'), findsOneWidget); // 40g of 375 kcal/100g
    expect(find.text('40g'), findsOneWidget);
    expect(find.text('Add to Lunch'), findsOneWidget);
  });

  testWidgets('steppers, presets and grams all update the preview', (
    tester,
  ) async {
    await _pump(tester, _oats);

    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    expect(find.text('225'), findsOneWidget); // 1.5 servings

    await tester.tap(find.text('2'));
    await tester.pump();
    expect(find.text('300'), findsOneWidget);

    await tester.tap(find.text('Grams'));
    await tester.pump();
    expect(find.widgetWithText(TextField, '80'), findsOneWidget);
    expect(find.text('300'), findsOneWidget);

    await tester.tap(find.byTooltip('Less'));
    await tester.pump();
    expect(find.widgetWithText(TextField, '70'), findsOneWidget);
  });

  testWidgets('picks a different meal', (tester) async {
    await _pump(tester, _oats);

    await tester.tap(find.bySemanticsLabel('Dinner'));
    await tester.pump();
    expect(find.text('Add to Dinner'), findsOneWidget);
  });

  testWidgets('foods without a serving size start at 100g', (tester) async {
    await _pump(tester, _noServing);

    expect(find.text('Grams'), findsNothing);
    expect(find.widgetWithText(TextField, '100'), findsOneWidget);
    expect(find.text('130'), findsOneWidget);
  });

  testWidgets('an empty amount disables adding', (tester) async {
    await _pump(tester, _oats);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    final button = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Add to Lunch'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(button.onPressed, isNull);
  });
}
