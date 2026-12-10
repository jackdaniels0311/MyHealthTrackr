import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';

/// How many days in a row the user has logged food, water or a weigh-in.
@immutable
class StreakData {
  const StreakData({
    required this.currentDays,
    required this.longestDays,
    required this.loggedToday,
  });

  static const StreakData none = StreakData(
    currentDays: 0,
    longestDays: 0,
    loggedToday: false,
  );

  /// Days in a row ending today, or yesterday while nothing is logged yet
  /// today (the streak only breaks once a whole day passes empty).
  final int currentDays;
  final int longestDays;
  final bool loggedToday;

  /// A streak that will break tonight unless something is logged today.
  bool get isAtRisk => currentDays > 0 && !loggedToday;

  factory StreakData.fromApi(Map<String, dynamic> json) => StreakData(
    currentDays: (json['current_days'] as num?)?.round() ?? 0,
    longestDays: (json['longest_days'] as num?)?.round() ?? 0,
    loggedToday: json['logged_today'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is StreakData &&
      other.currentDays == currentDays &&
      other.longestDays == longestDays &&
      other.loggedToday == loggedToday;

  @override
  int get hashCode => Object.hash(currentDays, longestDays, loggedToday);
}

/// The signed-in user's streak, shared by Home and Profile so both show the
/// same number. Null until the first load.
class StreakStore extends ValueNotifier<StreakData?> {
  StreakStore._() : super(null);

  static final StreakStore instance = StreakStore._();

  int? _userId;

  /// The streak for [userId], or null if the store holds another user's.
  StreakData? valueFor(int? userId) =>
      userId != null && userId == _userId ? value : null;

  void set(int? userId, StreakData streak) {
    _userId = userId;
    value = streak;
  }
}

class StreakService {
  const StreakService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  final ApiClient _apiClient;

  /// Loads the streak into [StreakStore]. The device's own date and time
  /// zone decide what "today" is.
  Future<StreakData> fetchStreak({
    required AuthSession session,
    DateTime? now,
  }) async {
    final userId = session.userId;
    if (userId == null) {
      throw const ApiFailure('Your session has no user id.');
    }
    final local = now ?? DateTime.now();
    final json = await _apiClient.getJson(
      AppConfig.userStreakUri(
        userId,
        today: _formatDay(local),
        utcOffsetMinutes: local.timeZoneOffset.inMinutes,
      ),
      session: session,
    );
    if (json == null) {
      throw const ApiFailure('The server returned an empty streak.');
    }
    final streak = StreakData.fromApi(json);
    StreakStore.instance.set(userId, streak);
    return streak;
  }

  static String _formatDay(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}
