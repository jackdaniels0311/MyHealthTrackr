import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/achievement_service.dart';
import 'package:myhealthtrackr/widgets/achievement_badge.dart';

import 'support/fake_api_client.dart';

Map<String, dynamic> badge(
  String key, {
  String category = 'streaks',
  String title = 'Badge',
  double progress = 0,
  double target = 3,
  String unit = 'days',
  String? earnedOn,
  bool isNew = false,
  bool available = true,
}) => {
  'key': key,
  'category': category,
  'title': title,
  'description': 'What it is for.',
  'progress': progress,
  'target': target,
  'unit': unit,
  'earned': earnedOn != null,
  'earned_on': earnedOn,
  'is_new': isNew,
  'available': available,
};

Map<String, dynamic> response({
  List<String> featured = const [],
  bool chosen = false,
}) => {
  'earned_count': 2,
  'total_count': 4,
  'featured_keys': featured,
  'featured_chosen': chosen,
  'achievements': [
    badge(
      'streak_3',
      title: 'Warming up',
      progress: 3,
      earnedOn: '2026-12-05',
      isNew: true,
    ),
    badge('streak_7', title: 'On a roll', progress: 4, target: 7),
    badge(
      'first_log',
      category: 'logging',
      title: 'First step',
      progress: 1,
      target: 1,
      earnedOn: '2026-12-03',
    ),
    badge(
      'weight_goal',
      category: 'weight',
      title: 'Goal reached',
      target: 100,
      unit: '%',
      available: false,
    ),
  ],
};

Widget host(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  group('AchievementsData', () {
    test('parses badges, progress and the profile pick', () {
      final data = AchievementsData.fromApi(
        response(featured: ['first_log', 'streak_3'], chosen: true),
      );
      expect(data.totalCount, 4);
      expect(data.earnedCount, 2);
      expect(data.featuredChosen, isTrue);
      expect(data.featured.map((a) => a.key), ['first_log', 'streak_3']);
      expect(data.newlyEarned.map((a) => a.key), ['streak_3']);

      final streak7 = data.achievements[1];
      expect(streak7.earned, isFalse);
      expect(streak7.fraction, closeTo(4 / 7, 0.001));
      expect(streak7.progressLabel, '4 of 7 days');
      expect(data.achievements[0].earnedOn, DateTime(2026, 12, 5));
      expect(data.achievements[3].available, isFalse);
      expect(data.inCategory(AchievementCategory.weight), hasLength(1));
    });

    test('the profile never shows a badge that is not earned', () {
      final data = AchievementsData.fromApi(
        response(featured: ['streak_7', 'first_log']),
      );
      expect(data.featured.map((a) => a.key), ['first_log']);
    });

    test('withAllSeen clears the new flags', () {
      final data = AchievementsData.fromApi(response()).withAllSeen();
      expect(data.newlyEarned, isEmpty);
      expect(data.earnedCount, 2);
    });

    test('next to earn is the closest available locked badges', () {
      final data = AchievementsData.fromApi(response());
      expect(nextToEarn(data, 3).map((a) => a.key), ['streak_7']);
    });
  });

  group('AchievementService', () {
    setUp(
      () => AchievementsStore.instance.set(
        null,
        AchievementsData.fromApi(response()),
      ),
    );

    test('fetch sends the device day and offset and fills the store', () async {
      final api = FakeApiClient({'GET /users/1/achievements': response()});
      final data = await AchievementService(apiClient: api).fetchAchievements(
        session: fakeSession(),
        now: DateTime(2026, 12, 10, 9),
      );
      final request = api.requests.single;
      expect(request.uri.queryParameters['today'], '2026-12-10');
      expect(request.uri.queryParameters, contains('utc_offset_minutes'));
      expect(AchievementsStore.instance.valueFor(1), same(data));
      expect(AchievementsStore.instance.valueFor(2), isNull);
    });

    test('marking seen clears new badges in the store', () async {
      final api = FakeApiClient({
        'GET /users/1/achievements': response(),
        'POST /users/1/achievements/seen': <String, dynamic>{},
      });
      final service = AchievementService(apiClient: api);
      await service.fetchAchievements(session: fakeSession());
      await service.markSeen(session: fakeSession());
      expect(api.requestsTo('POST /users/1/achievements/seen'), hasLength(1));
      expect(AchievementsStore.instance.valueFor(1)!.newlyEarned, isEmpty);
    });

    test('picking the top three sends the keys in order', () async {
      final api = FakeApiClient({
        'PUT /users/1/achievements/featured': response(
          featured: ['first_log', 'streak_3'],
          chosen: true,
        ),
      });
      final data = await AchievementService(
        apiClient: api,
      ).setFeatured(session: fakeSession(), keys: ['first_log', 'streak_3']);
      expect(api.requests.single.body, {
        'keys': ['first_log', 'streak_3'],
      });
      expect(data.featuredChosen, isTrue);
    });
  });

  group('widgets', () {
    testWidgets('the profile card shows the picked badges and the count', (
      tester,
    ) async {
      AchievementsStore.instance.set(
        1,
        AchievementsData.fromApi(
          response(featured: ['first_log', 'streak_3'], chosen: true),
        ),
      );
      var chose = 0;
      await tester.pumpWidget(
        host(
          ProfileAchievementsCard(
            userId: 1,
            onOpen: () {},
            onChoose: () => chose++,
          ),
        ),
      );
      expect(find.text('First step'), findsOneWidget);
      expect(find.text('Warming up'), findsOneWidget);
      expect(find.text('3 Dec 2026'), findsOneWidget);
      expect(find.text('Pick a badge'), findsOneWidget);
      expect(find.text('2 of 4 badges earned'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('profile-achievements-choose')),
      );
      expect(chose, 1);
    });

    testWidgets('with nothing earned the card shows what is up next', (
      tester,
    ) async {
      final data = AchievementsData.fromApi({
        ...response(),
        'achievements': [
          badge('streak_3', title: 'Warming up', progress: 2),
          badge('streak_7', title: 'On a roll', progress: 2, target: 7),
        ],
      });
      AchievementsStore.instance.set(1, data);
      await tester.pumpWidget(
        host(
          ProfileAchievementsCard(userId: 1, onOpen: () {}, onChoose: () {}),
        ),
      );
      expect(find.text('Warming up'), findsOneWidget);
      expect(find.text('2 of 3 days'), findsOneWidget);
      expect(find.textContaining('Up next'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('profile-achievements-choose')),
        findsNothing,
      );
    });

    testWidgets('the new badge sheet names a single badge', (tester) async {
      final data = AchievementsData.fromApi(response());
      await tester.pumpWidget(
        host(NewAchievementsSheet(achievements: data.newlyEarned)),
      );
      expect(find.text('New badge'), findsOneWidget);
      expect(find.text('Warming up'), findsOneWidget);
    });

    testWidgets('a badge sheet offers to show an earned badge', (tester) async {
      final data = AchievementsData.fromApi(response());
      var toggled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAchievementSheet(
                context,
                data.achievements.first,
                onProfile: false,
                onToggleProfile: () => toggled = true,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('5 Dec 2026'), findsOneWidget);
      await tester.tap(find.text('Show on profile'));
      await tester.pumpAndSettle();
      expect(toggled, isTrue);
    });
  });
}
