import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/widgets/water_tracker_card.dart';

void main() {
  final day = DateTime(2026, 12, 9);
  WaterEntryData entry(int id, int amountMl, int hour) => WaterEntryData(
    id: id,
    amountMl: amountMl,
    logDay: day,
    loggedAt: DateTime(2026, 12, 9, hour),
  );

  group('WaterDayData', () {
    test('totals entries and measures progress against the target', () {
      final data = WaterDayData(
        date: day,
        entries: [entry(1, 250, 8), entry(2, 500, 12)],
        targetMl: 2000,
      );
      expect(data.totalMl, 750);
      expect(data.remainingMl, 1250);
      expect(data.progress, closeTo(0.375, 1e-9));
      expect(data.targetReached, isFalse);
    });

    test('caps progress once the target is passed', () {
      final data = WaterDayData(
        date: day,
        entries: [entry(1, 1500, 8), entry(2, 1000, 12)],
        targetMl: 2000,
      );
      expect(data.remainingMl, 0);
      expect(data.progress, 1.0);
      expect(data.targetReached, isTrue);
    });

    test('has no progress without a target', () {
      final data = WaterDayData(date: day, entries: [entry(1, 250, 8)]);
      expect(data.progress, isNull);
      expect(data.remainingMl, isNull);
    });

    test('falls back to the app target only when the server has none', () {
      final noTarget = WaterDayData.empty(day);
      expect(noTarget.withFallbackTarget(2449.6).targetMl, 2450);
      expect(noTarget.withFallbackTarget(0).targetMl, isNull);
      expect(noTarget.withFallbackTarget(null).targetMl, isNull);

      final withTarget = WaterDayData.empty(day, targetMl: 1800);
      expect(withTarget.withFallbackTarget(2450).targetMl, 1800);
    });

    test('parses API entries', () {
      final parsed = WaterEntryData.fromApi({
        'water_entry_id': 7,
        'user_id': 1,
        'amount_ml': 330,
        'log_day': '2026-12-09',
        'logged_at': '2026-12-09T08:15:00Z',
        'created_at': '2026-12-09T08:15:00Z',
      });
      expect(parsed.id, 7);
      expect(parsed.amountMl, 330);
      expect(parsed.logDay, DateTime(2026, 12, 9));
    });
  });

  test('formats amounts', () {
    expect(WaterService.formatAmount(250), '250 ml');
    expect(WaterService.formatAmount(1000), '1 L');
    expect(WaterService.formatAmount(1500), '1.5 L');
    expect(WaterService.formatAmount(1250), '1.25 L');
    expect(
      WaterService.formatLogDay(DateTime(2026, 3, 4, 23, 59)),
      '2026-03-04',
    );
  });

  Future<void> pumpCard(
    WidgetTester tester,
    WaterDayData data, {
    Size size = const Size(390, 844),
    double textScale = 1,
    bool compact = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: WaterTrackerCard(
                data: data,
                compact: compact,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows progress, quick adds and entries', (tester) async {
    await pumpCard(
      tester,
      WaterDayData(
        date: day,
        entries: [entry(1, 250, 8), entry(2, 500, 12)],
        targetMl: 2000,
      ),
    );
    expect(find.text('750 ml of 2 L'), findsOneWidget);
    expect(find.text('38%'), findsOneWidget);
    expect(find.text('1.25 L to go'), findsOneWidget);
    for (final label in ['+250', '+330', '+500', 'Other']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('250 ml'), findsOneWidget);
    expect(find.text('500 ml'), findsOneWidget);
  });

  testWidgets('fits narrow phones at large text sizes', (tester) async {
    await pumpCard(
      tester,
      WaterDayData(date: day, entries: [entry(1, 3000, 8)], targetMl: 2000),
      size: const Size(320, 640),
      textScale: 1.6,
    );
    expect(find.text('Hydration target reached.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom amount dialog validates input', (tester) async {
    await pumpCard(tester, WaterDayData.empty(day));
    expect(find.text('0 ml logged'), findsOneWidget);
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '9000');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Log at most 5000 ml at a time.'), findsOneWidget);
  });

  testWidgets('compact row shows the amount and opens quick adds', (
    tester,
  ) async {
    await pumpCard(
      tester,
      WaterDayData(date: day, entries: [entry(1, 1250, 8)], targetMl: 3000),
      compact: true,
    );
    expect(find.text('1.25 L'), findsOneWidget);
    expect(find.text('of 3 L water'), findsOneWidget);
    expect(find.text('+250'), findsNothing);

    await tester.tap(find.byTooltip('Add water'));
    await tester.pumpAndSettle();
    for (final label in ['+250', '+330', '+500', 'Other']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('compact row fits narrow phones at large text sizes', (
    tester,
  ) async {
    await pumpCard(
      tester,
      WaterDayData(date: day, entries: [entry(1, 1250, 8)], targetMl: 3000),
      size: const Size(320, 640),
      textScale: 1.6,
      compact: true,
    );
    expect(tester.takeException(), isNull);
  });
}
