import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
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

const _cola = FoodProduct(
  barcode: '789',
  name: 'Cola',
  sourceId: '789',
  source: 'open_food_facts',
  quantity: '330 ml',
  servingSize: '1 can (330 ml)',
  servingQuantity: 330,
  servingUnit: 'ml',
  nutrients: FoodProductNutrients(caloriesPer100g: 42, carbsPer100g: 10.6),
);

const _juice = FoodProduct(
  barcode: '790',
  name: 'Orange juice',
  sourceId: '790',
  source: 'open_food_facts',
  quantity: '1 l',
  nutrients: FoodProductNutrients(caloriesPer100g: 44),
);

Future<void> _pumpEdit(WidgetTester tester, DiaryMealItem item) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final split = FoodProduct.splitLoggedName(item.name);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AddFoodSheet(
          product: FoodProduct(
            barcode: 'diary-1',
            name: split.name,
            brand: split.brand,
            sourceId: '1',
            source: 'diary',
            servingSize: item.servingSize == null
                ? null
                : '${item.servingSize}',
            apiUnit: item.unit.suffix,
          ),
          initialMealType: item.mealType,
          editing: item,
        ),
      ),
    ),
  );
}

/// Opens the unit menu and picks [label].
Future<void> _pickUnit(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const ValueKey('unit-dropdown')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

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

    expect(find.text('serving'), findsOneWidget);
    expect(find.text('1 serving: 40g'), findsOneWidget);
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

    await _pickUnit(tester, 'Grams (g)');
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

    expect(find.text('g'), findsOneWidget);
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

  testWidgets('drinks use their serving in ml', (tester) async {
    await _pump(tester, _cola);

    expect(find.text('serving'), findsOneWidget);
    expect(find.text('330ml'), findsOneWidget);
    expect(find.text('139'), findsOneWidget); // 330ml of 42 kcal/100ml
    expect(find.text('1 serving: 1 can (330 ml)'), findsOneWidget);

    await _pickUnit(tester, 'Millilitres (ml)');
    expect(find.text('ml'), findsOneWidget);
    expect(find.widgetWithText(TextField, '330'), findsOneWidget);
    expect(find.text('500ml'), findsOneWidget);
  });

  testWidgets('a drink without a serving starts at a 250ml glass', (
    tester,
  ) async {
    await _pump(tester, _juice);

    expect(find.text('ml'), findsOneWidget);
    expect(find.widgetWithText(TextField, '250'), findsOneWidget);
    expect(find.text('110'), findsOneWidget);

    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    expect(find.widgetWithText(TextField, '275'), findsOneWidget);
  });

  testWidgets('a diary item opens at its logged portion', (tester) async {
    await _pumpEdit(
      tester,
      const DiaryMealItem(
        id: 1,
        mealLogId: 1,
        mealType: 'Lunch',
        name: 'Cola (Brand)',
        servingSize: 330,
        unit: FoodUnit.millilitres,
        quantity: 2,
        calories: 278,
      ),
    );

    expect(find.text('Cola'), findsOneWidget);
    expect(find.text('Brand • In Lunch'), findsOneWidget);
    expect(find.text('servings'), findsOneWidget);
    expect(find.text('1 serving: 330ml'), findsOneWidget);
    expect(find.widgetWithText(TextField, '2'), findsOneWidget);
    expect(find.text('278'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);
    expect(find.text('Remove from diary'), findsOneWidget);

    await tester.tap(find.text('1'));
    await tester.pump();
    expect(find.text('139'), findsOneWidget);
  });

  testWidgets('a calories-only diary item scales by servings', (tester) async {
    await _pumpEdit(
      tester,
      const DiaryMealItem(
        id: 2,
        mealLogId: 1,
        mealType: 'Snacks',
        name: 'Quick add',
        quantity: 1,
        calories: 200,
      ),
    );

    expect(find.byKey(const ValueKey('unit-dropdown')), findsNothing);
    expect(find.text('200'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    expect(find.text('300'), findsOneWidget);
  });

  testWidgets('a food guessed as grams can be switched to ml', (tester) async {
    await _pump(tester, _noServing);

    await _pickUnit(tester, 'Millilitres (ml)');
    // The number stays: 100 g is 100 ml.
    expect(find.widgetWithText(TextField, '100'), findsOneWidget);
    expect(find.text('100ml'), findsWidgets);
    expect(find.text('250ml'), findsOneWidget); // ml presets
    expect(find.text('130'), findsOneWidget);
  });

  testWidgets('the unit menu in the amount field lists every unit', (
    tester,
  ) async {
    await _pump(tester, _cola);

    final menu = find.byKey(const ValueKey('unit-dropdown'));
    expect(
      find.descendant(of: find.byType(TextField), matching: menu),
      findsOneWidget,
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Servings of 330ml'), findsOneWidget);
    expect(find.text('Grams (g)'), findsOneWidget);
    expect(find.text('Millilitres (ml)'), findsOneWidget);
  });
}
