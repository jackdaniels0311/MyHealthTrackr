import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/avatar_service.dart';
import 'package:myhealthtrackr/themes/avatar_presets.dart';
import 'package:myhealthtrackr/widgets/avatar_picker_sheet.dart';
import 'package:myhealthtrackr/widgets/profile_avatar.dart';

import 'support/fake_api_client.dart';

void main() {
  final session = fakeSession();

  group('ProfileAvatar', () {
    test('reads a preset, a photo, or nothing', () {
      expect(ProfileAvatar.fromJson(null).isSet, isFalse);
      expect(
        ProfileAvatar.fromJson({
          'preset': null,
          'image_base64': null,
          'updated_at': null,
        }).isSet,
        isFalse,
      );

      final preset = ProfileAvatar.fromJson({'preset': 'runner'});
      expect(preset.presetId, 'runner');
      expect(preset.hasImage, isFalse);

      final photo = ProfileAvatar.fromJson({
        'image_base64': base64Encode([1, 2, 3]),
        'updated_at': '2026-12-10T18:00:00Z',
      });
      expect(photo.hasImage, isTrue);
      expect(photo.imageBytes, [1, 2, 3]);
      expect(photo.updatedAt, isNotNull);
    });

    test('every preset id is unique and can be looked up', () {
      final ids = AvatarPresets.all.map((preset) => preset.id).toSet();
      expect(ids.length, AvatarPresets.all.length);
      for (final preset in AvatarPresets.all) {
        expect(RegExp(r'^[a-z0-9_-]{1,32}$').hasMatch(preset.id), isTrue);
        expect(AvatarPresets.byId(preset.id), same(preset));
      }
      expect(AvatarPresets.byId('unknown'), isNull);
    });
  });

  group('AvatarService', () {
    test('setting a preset sends it and updates the shared store', () async {
      final api = FakeApiClient({
        'PUT /users/me/avatar': {'preset': 'leaf', 'image_base64': null},
      });
      final avatar = await AvatarService(
        apiClient: api,
      ).setPreset(session: session, presetId: 'leaf');

      expect(api.requests.single.body, {'preset': 'leaf'});
      expect(avatar.presetId, 'leaf');
      expect(AvatarStore.instance.valueFor(session.userId).presetId, 'leaf');
      expect(AvatarStore.instance.valueFor(999).isSet, isFalse);
    });

    test('uploads a photo as base64', () async {
      final bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0x00]);
      final api = FakeApiClient({
        'PUT /users/me/avatar': (RecordedRequest request) => {
          'preset': null,
          'image_base64': request.body!['image_base64'],
        },
      });
      final avatar = await AvatarService(
        apiClient: api,
      ).setImage(session: session, imageBytes: bytes);

      expect(api.requests.single.body, {'image_base64': base64Encode(bytes)});
      expect(avatar.imageBytes, bytes);
    });

    test('refuses a photo over the limit before uploading', () async {
      final api = FakeApiClient();
      expect(
        AvatarService(apiClient: api).setImage(
          session: session,
          imageBytes: Uint8List(AvatarService.maxImageBytes + 1),
        ),
        throwsA(isA<ApiFailure>()),
      );
      expect(api.requests, isEmpty);
    });

    test('clearing deletes it and empties the store', () async {
      final api = FakeApiClient({'DELETE /users/me/avatar': null});
      AvatarStore.instance.set(
        session.userId,
        const ProfileAvatar(presetId: 'sun'),
      );
      await AvatarService(apiClient: api).clear(session: session);
      expect(api.requestsTo('DELETE /users/me/avatar'), hasLength(1));
      expect(AvatarStore.instance.valueFor(session.userId).isSet, isFalse);
    });
  });

  group('ProfileAvatarView', () {
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('shows initials, then a preset icon', (tester) async {
      await tester.pumpWidget(
        host(
          const ProfileAvatarView(avatar: ProfileAvatar.none, initials: 'JD'),
        ),
      );
      expect(find.text('JD'), findsOneWidget);

      await tester.pumpWidget(
        host(
          const ProfileAvatarView(
            avatar: ProfileAvatar(presetId: 'runner'),
            initials: 'JD',
          ),
        ),
      );
      expect(find.text('JD'), findsNothing);
      expect(find.byIcon(Icons.directions_run_rounded), findsOneWidget);
    });

    testWidgets('shows an emoji preset', (tester) async {
      await tester.pumpWidget(
        host(
          const ProfileAvatarView(
            avatar: ProfileAvatar(presetId: 'emoji-fox'),
            initials: 'JD',
          ),
        ),
      );
      expect(find.text('🦊'), findsOneWidget);
      expect(find.text('JD'), findsNothing);
    });
  });

  testWidgets('the picker returns the tapped preset', (tester) async {
    AvatarPick? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await showAvatarPickerSheet(context, hasPicture: true);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Choose photo'), findsOneWidget);
    expect(find.text('Remove picture'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('avatar-preset-yoga')));
    await tester.pumpAndSettle();
    expect(picked, isA<AvatarPickPreset>());
    expect((picked! as AvatarPickPreset).preset.id, 'yoga');
  });

  testWidgets('the picker stays short and closes after scrolling to emojis', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final pick = await showAvatarPickerSheet(
                context,
                hasPicture: false,
              );
              closed = pick == null;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final sheet = tester.getRect(find.byType(BottomSheet));
    expect(sheet.height, lessThanOrEqualTo(874 * 0.6 + 0.5));

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('avatar-preset-emoji-rainbow')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const ValueKey('avatar-close')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('avatar-close')));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });
}
