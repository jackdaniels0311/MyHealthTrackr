import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';

/// The groups badges are shown in, in display order.
enum AchievementCategory {
  streaks('streaks', 'Streaks'),
  logging('logging', 'Logging'),
  goals('goals', 'Daily targets'),
  weight('weight', 'Weight');

  const AchievementCategory(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static AchievementCategory fromApi(String? value) => values.firstWhere(
    (category) => category.apiValue == value,
    orElse: () => AchievementCategory.logging,
  );
}

/// One badge and the user's progress towards it.
@immutable
class Achievement {
  const Achievement({
    required this.key,
    required this.category,
    required this.title,
    required this.description,
    required this.progress,
    required this.target,
    required this.unit,
    required this.earned,
    required this.earnedOn,
    required this.isNew,
    required this.available,
  });

  final String key;
  final AchievementCategory category;
  final String title;
  final String description;
  final double progress;
  final double target;

  /// days, weigh-ins or %.
  final String unit;
  final bool earned;
  final DateTime? earnedOn;

  /// Earned but not celebrated yet.
  final bool isNew;

  /// False when it can't be worked towards yet, such as a weight badge
  /// without a weight goal.
  final bool available;

  double get fraction =>
      target <= 0 ? 0 : (progress / target).clamp(0.0, 1.0).toDouble();

  /// "4 of 7 days" or "60% of the way".
  String get progressLabel {
    if (unit == '%') return '${progress.round()}% of the way';
    final done = progress.round();
    final total = target.round();
    final noun = switch (unit) {
      'weigh-ins' => total == 1 ? 'weigh-in' : 'weigh-ins',
      _ => total == 1 ? 'day' : 'days',
    };
    return '$done of $total $noun';
  }

  factory Achievement.fromApi(Map<String, dynamic> json) {
    final earnedOn = json['earned_on'] as String?;
    return Achievement(
      key: json['key'] as String? ?? '',
      category: AchievementCategory.fromApi(json['category'] as String?),
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      target: (json['target'] as num?)?.toDouble() ?? 1,
      unit: json['unit'] as String? ?? 'days',
      earned: json['earned'] == true,
      earnedOn: earnedOn == null ? null : DateTime.tryParse(earnedOn),
      isNew: json['is_new'] == true,
      available: json['available'] != false,
    );
  }
}

/// Every badge, plus the ones shown on the profile.
@immutable
class AchievementsData {
  const AchievementsData({
    required this.achievements,
    required this.featuredKeys,
    required this.featuredChosen,
  });

  static const int maxFeatured = 3;

  final List<Achievement> achievements;

  /// Up to three earned badges for the profile, in order.
  final List<String> featuredKeys;

  /// True when [featuredKeys] is the user's own pick rather than the most
  /// recent badges.
  final bool featuredChosen;

  int get earnedCount => achievements.where((a) => a.earned).length;
  int get totalCount => achievements.length;

  List<Achievement> get featured => [
    for (final key in featuredKeys)
      ?achievements.where((a) => a.key == key && a.earned).firstOrNull,
  ];

  List<Achievement> get newlyEarned =>
      achievements.where((a) => a.earned && a.isNew).toList();

  List<Achievement> inCategory(AchievementCategory category) =>
      achievements.where((a) => a.category == category).toList();

  /// A copy with nothing marked new, once the celebration has been shown.
  AchievementsData withAllSeen() => AchievementsData(
    achievements: [
      for (final a in achievements)
        a.isNew
            ? Achievement(
                key: a.key,
                category: a.category,
                title: a.title,
                description: a.description,
                progress: a.progress,
                target: a.target,
                unit: a.unit,
                earned: a.earned,
                earnedOn: a.earnedOn,
                isNew: false,
                available: a.available,
              )
            : a,
    ],
    featuredKeys: featuredKeys,
    featuredChosen: featuredChosen,
  );

  factory AchievementsData.fromApi(Map<String, dynamic> json) {
    final items = json['achievements'] as List<dynamic>? ?? const [];
    final featured = json['featured_keys'] as List<dynamic>? ?? const [];
    return AchievementsData(
      achievements: [
        for (final item in items)
          if (item is Map<String, dynamic>) Achievement.fromApi(item),
      ],
      featuredKeys: [for (final key in featured) key.toString()],
      featuredChosen: json['featured_chosen'] == true,
    );
  }
}

/// The signed-in user's badges, shared by Home and Profile. Null until the
/// first load.
class AchievementsStore extends ValueNotifier<AchievementsData?> {
  AchievementsStore._() : super(null);

  static final AchievementsStore instance = AchievementsStore._();

  int? _userId;

  /// The badges for [userId], or null if the store holds another user's.
  AchievementsData? valueFor(int? userId) =>
      userId != null && userId == _userId ? value : null;

  void set(int? userId, AchievementsData data) {
    _userId = userId;
    value = data;
  }
}

class AchievementService {
  const AchievementService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  final ApiClient _apiClient;

  /// Loads every badge into [AchievementsStore]. Newly met badges are
  /// stored as earned by the server.
  Future<AchievementsData> fetchAchievements({
    required AuthSession session,
    DateTime? now,
  }) async {
    final userId = _userId(session);
    final local = now ?? DateTime.now();
    final json = await _apiClient.getJson(
      AppConfig.userAchievementsUri(
        userId,
        today: _formatDay(local),
        utcOffsetMinutes: local.timeZoneOffset.inMinutes,
      ),
      session: session,
    );
    if (json == null) {
      throw const ApiFailure('The server returned no achievements.');
    }
    final data = AchievementsData.fromApi(json);
    AchievementsStore.instance.set(userId, data);
    return data;
  }

  /// Marks every earned badge as celebrated.
  Future<void> markSeen({required AuthSession session}) async {
    final userId = _userId(session);
    await _apiClient.postJson(
      AppConfig.userAchievementsSeenUri(userId),
      session: session,
    );
    final current = AchievementsStore.instance.valueFor(userId);
    if (current != null) {
      AchievementsStore.instance.set(userId, current.withAllSeen());
    }
  }

  /// Shows these earned badges on the profile, in order. An empty list
  /// goes back to the most recent ones.
  Future<AchievementsData> setFeatured({
    required AuthSession session,
    required List<String> keys,
    DateTime? now,
  }) async {
    final userId = _userId(session);
    final local = now ?? DateTime.now();
    final json = await _apiClient.putJson(
      AppConfig.userFeaturedAchievementsUri(
        userId,
        today: _formatDay(local),
        utcOffsetMinutes: local.timeZoneOffset.inMinutes,
      ),
      session: session,
      body: {'keys': keys},
    );
    if (json == null) {
      throw const ApiFailure('The server returned no achievements.');
    }
    final data = AchievementsData.fromApi(json);
    AchievementsStore.instance.set(userId, data);
    return data;
  }

  static int _userId(AuthSession session) {
    final userId = session.userId;
    if (userId == null) {
      throw const ApiFailure('Your session has no user id.');
    }
    return userId;
  }

  static String _formatDay(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}
