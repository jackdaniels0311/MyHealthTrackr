import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/widgets/calorie_breakdown_card.dart';
import 'package:myhealthtrackr/widgets/nutrition_breakdown_card.dart';

Future<void> pump(
  WidgetTester tester,
  Widget child, {
  double width = 360,
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

void main() {
  testWidgets('macro card shows each macro as a share of total grams', (
    tester,
  ) async {
    await pump(
      tester,
      const NutritionBreakdownCard(
        protein: 30,
        carbs: 50,
        fat: 20,
        calories: 500,
      ),
    );
    expect(find.text('500 kcal'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('macro card without values shows a placeholder', (tester) async {
    await pump(
      tester,
      const NutritionBreakdownCard(protein: null, carbs: 0, fat: null),
    );
    expect(find.text('--'), findsOneWidget);
    expect(find.textContaining('will appear here'), findsOneWidget);
  });

  testWidgets('calorie card fits a narrow phone at large text', (tester) async {
    await pump(
      tester,
      const CalorieBreakdownCard(
        title: "Today's calories",
        caloriesConsumed: 1850,
        calorieGoal: 2200,
        segments: [
          CalorieBreakdownSegment(
            label: 'Breakfast',
            calories: 450,
            colour: Colors.orange,
          ),
          CalorieBreakdownSegment(
            label: 'Lunch',
            calories: 700,
            colour: Colors.green,
          ),
          CalorieBreakdownSegment(
            label: 'Dinner',
            calories: 700,
            colour: Colors.blue,
          ),
        ],
        stats: [
          CalorieBreakdownStat(label: 'Goal', value: '2200'),
          CalorieBreakdownStat(label: 'Remaining', value: '350'),
        ],
      ),
      width: 320,
      textScale: 1.6,
    );
    expect(find.text("Today's calories"), findsOneWidget);
    expect(find.text('Remaining'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('calorie card copes with no goal and going over', (tester) async {
    await pump(
      tester,
      const CalorieBreakdownCard(
        title: 'Calories',
        caloriesConsumed: 3000,
        calorieGoal: null,
        segments: [
          CalorieBreakdownSegment(
            label: 'Snacks',
            calories: 3000,
            colour: Colors.red,
          ),
        ],
        stats: [],
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
