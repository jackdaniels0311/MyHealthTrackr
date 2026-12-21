import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:myhealthtrackr/pages/barcode_scanner_page.dart';
import 'package:myhealthtrackr/pages/nutrition_label_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_photo_picker.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/label_food_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_client.dart';
import 'support/fake_identity_provider.dart';

const _barcode = '5000123456789';
const _scanRoute = 'POST /users/me/foods/label-scan';
const _saveRoute = 'PUT /users/me/foods/barcode/$_barcode';
const _lookupRoute = 'GET /foods/barcode/$_barcode';

Map<String, dynamic> _labelJson({bool needsChecking = false, num? fat = 20}) =>
    {
      'name': 'Oat Biscuits',
      'brand': 'Oat Co',
      'unit': 'g',
      'serving_size': 30,
      'calories_per_100g': 471,
      'protein_per_100g': 7.5,
      'carbs_per_100g': 62.5,
      'fat_per_100g': fat,
      'fibre_per_100g': 5.5,
      'sugar_per_100g': 21,
      'needs_checking': needsChecking,
    };

const _savedJson = <String, dynamic>{
  'source': 'my_label',
  'source_id': _barcode,
  'barcode': _barcode,
  'name': 'Oat Biscuits',
  'brand': 'Oat Co',
  'serving_size': '30 g',
  'serving_quantity': 30,
  'serving_unit': 'g',
  'unit': 'g',
  'nutrients': {'calories_per_100g': 471, 'protein_per_100g': 7.5},
};

void main() {
  late FakeApiClient api;
  late _FakePicker picker;
  late AuthController auth;
  FoodProduct? popped;

  setUp(() {
    SharedPreferences.setMockInitialValues({'camera_permission_granted': true});
    api = FakeApiClient({_scanRoute: _labelJson(), _saveRoute: _savedJson});
    picker = _FakePicker(Uint8List.fromList([1, 2, 3]));
    auth = _SignedInController();
    popped = null;
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AuthScope(
        controller: auth,
        child: MaterialApp(home: home),
      ),
    );
    await tester.pump();
  }

  Future<void> openPage(WidgetTester tester, {FoodProduct? saved}) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            popped = await Navigator.of(context).push<FoodProduct>(
              MaterialPageRoute(
                builder: (_) => NutritionLabelPage(
                  barcode: _barcode,
                  saved: saved,
                  service: LabelFoodService(apiClient: api),
                  photoPicker: picker,
                ),
              ),
            );
          },
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Finder field(String key) => find.byKey(ValueKey('label-$key'));
  String valueOf(WidgetTester tester, String key) =>
      tester.widget<TextFormField>(field(key)).controller!.text;

  Future<void> tapSave(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save food'));
    await tester.tap(find.text('Save food'));
    await tester.pumpAndSettle();
  }

  group('NutritionLabelPage', () {
    testWidgets('reads a photo, lets the user correct it, and saves', (
      tester,
    ) async {
      await openPage(tester);
      await tester.tap(find.text('Take photo'));
      await tester.pumpAndSettle();

      expect(picker.fromCamera, [true]);
      expect(api.requestsTo(_scanRoute).single.body, {
        'image_base64': base64Encode([1, 2, 3]),
      });
      expect(find.text('Check the details'), findsOneWidget);
      expect(find.textContaining('Read from your photo'), findsOneWidget);
      expect(valueOf(tester, 'name'), 'Oat Biscuits');
      expect(valueOf(tester, 'calories'), '471');
      expect(valueOf(tester, 'protein'), '7.5');

      await tester.enterText(field('protein'), '8,5');
      await tapSave(tester);

      expect(api.requestsTo(_saveRoute).single.body, {
        ..._labelJson()..remove('needs_checking'),
        'protein_per_100g': 8.5,
      });
      expect(popped?.isFromMyLabel, isTrue);
      expect(popped?.servingAmount, 30);
    });

    testWidgets('asks for a closer look when the numbers do not add up', (
      tester,
    ) async {
      api.on(_scanRoute, _labelJson(needsChecking: true, fat: null));
      await openPage(tester);
      await tester.tap(find.text('Choose photo'));
      await tester.pumpAndSettle();

      expect(picker.fromCamera, [false]);
      expect(find.textContaining('don’t add up'), findsOneWidget);
      expect(valueOf(tester, 'fat'), '');
    });

    testWidgets('an unreadable photo can be tried again', (tester) async {
      api.on(_scanRoute, const ApiFailure('No table there.', statusCode: 422));
      await openPage(tester);
      await tester.tap(find.text('Take photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('No table there.'), findsOneWidget);
      expect(find.text('Take photo'), findsOneWidget);
      // Let the message's own timer finish.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('backing out of the camera changes nothing', (tester) async {
      picker.photo = null;
      await openPage(tester);
      await tester.tap(find.text('Take photo'));
      await tester.pumpAndSettle();
      expect(api.requests, isEmpty);
      expect(find.text('Take photo'), findsOneWidget);
    });

    testWidgets('can be typed in, with a name and sensible calories', (
      tester,
    ) async {
      await openPage(tester);
      await tester.tap(find.text('Type it in instead'));
      await tester.pumpAndSettle();
      await tapSave(tester);
      expect(find.text('Give it a name'), findsOneWidget);
      expect(find.text('Needed'), findsOneWidget);

      await tester.enterText(field('name'), 'Cola');
      await tester.enterText(field('calories'), '1974');
      await tester.pump();
      expect(find.text('Too high'), findsOneWidget);
      await tapSave(tester);
      expect(api.requests, isEmpty);

      await tester.enterText(field('calories'), '42');
      await tester.ensureVisible(find.text('ml'));
      await tester.tap(find.text('ml'));
      await tester.pump();
      await tapSave(tester);
      final body = api.requestsTo(_saveRoute).single.body!;
      expect(body['unit'], 'ml');
      expect(body['calories_per_100g'], 42);
      expect(body['brand'], isNull);
      expect(body['fat_per_100g'], isNull);
    });

    testWidgets('a saved food opens on its numbers', (tester) async {
      await openPage(tester, saved: FoodProduct.fromApi(_savedJson));
      expect(find.text('Edit nutrition'), findsOneWidget);
      expect(valueOf(tester, 'serving'), '30');
      expect(valueOf(tester, 'calories'), '471');
    });
  });

  group('BarcodeScannerPage', () {
    late _FakeScanner scanner;

    setUp(() {
      scanner = _FakeScanner();
      MobileScannerPlatform.instance = scanner;
    });

    Future<void> scan(WidgetTester tester) async {
      await pump(
        tester,
        BarcodeScannerPage(foodService: FoodService(apiClient: api)),
      );
      // The camera starts once the saved permission has been read.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      scanner.barcodes.add(
        const BarcodeCapture(barcodes: [Barcode(rawValue: _barcode)]),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('offers the label when the barcode is not found', (
      tester,
    ) async {
      api.on(_lookupRoute, const ApiFailure('No product', statusCode: 404));
      await scan(tester);

      expect(find.text("We don't have this one yet"), findsOneWidget);
      await tester.tap(find.text('Add from label'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(NutritionLabelPage), findsOneWidget);
      expect(find.text('Barcode $_barcode'), findsOneWidget);
    });

    testWidgets('other failures do not offer the label', (tester) async {
      api.on(_lookupRoute, const ApiFailure('Down', statusCode: 502));
      await scan(tester);
      expect(find.text('We could not match that barcode'), findsOneWidget);
      expect(find.text('Add from label'), findsNothing);
    });

    testWidgets('a food added before is found, and can be corrected', (
      tester,
    ) async {
      api.on(_lookupRoute, _savedJson);
      await scan(tester);
      expect(find.text('Oat Biscuits'), findsOneWidget);

      await tester.tap(find.text('Edit nutrition'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(NutritionLabelPage), findsOneWidget);
      expect(valueOf(tester, 'name'), 'Oat Biscuits');
    });
  });
}

class _FakePicker extends FoodPhotoPicker {
  _FakePicker(this.photo);

  Uint8List? photo;
  final List<bool> fromCamera = [];

  @override
  Future<Uint8List?> pick({required bool fromCamera}) async {
    this.fromCamera.add(fromCamera);
    return photo;
  }
}

class _SignedInController extends AuthController {
  _SignedInController() : super(identityProvider: FakeIdentityProvider());

  @override
  Future<T> withAuthenticatedSession<T>(
    Future<T> Function(AuthSession session) action,
  ) => action(fakeSession());
}

class _FakeScanner extends MobileScannerPlatform {
  final barcodes = StreamController<BarcodeCapture?>.broadcast();

  @override
  Stream<BarcodeCapture?> get barcodesStream => barcodes.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async =>
      const MobileScannerViewAttributes(
        cameraDirection: CameraFacing.back,
        currentTorchMode: TorchState.off,
        size: Size(1080, 1920),
      );

  @override
  Future<void> stop() async {}

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> dispose() async {}
}
