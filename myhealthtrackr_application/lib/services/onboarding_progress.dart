import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The part of first-run setup someone is in.
enum OnboardingStage { profile, goal, finish }

/// How far a new account got through setup, and the answers given so far,
/// so closing the app part way through picks up where it stopped.
class OnboardingProgress {
  const OnboardingProgress({
    required this.stage,
    this.step,
    this.answers = const {},
  });

  final OnboardingStage stage;

  /// The screen within [stage], by name, such as "body".
  final String? step;

  /// The stage's answers so far, as plain JSON values.
  final Map<String, Object?> answers;

  OnboardingProgress copyWith({String? step, Map<String, Object?>? answers}) {
    return OnboardingProgress(
      stage: stage,
      step: step ?? this.step,
      answers: answers ?? this.answers,
    );
  }

  Map<String, Object?> toJson() => {
    'stage': stage.name,
    'step': step,
    'answers': answers,
  };

  static OnboardingProgress? fromJson(Object? json) {
    if (json is! Map) return null;
    final stage = OnboardingStage.values
        .where((value) => value.name == json['stage'])
        .firstOrNull;
    if (stage == null) return null;
    final step = json['step'];
    final answers = json['answers'];
    return OnboardingProgress(
      stage: stage,
      step: step is String ? step : null,
      answers: answers is Map ? Map<String, Object?>.from(answers) : const {},
    );
  }
}

/// Keeps [OnboardingProgress] on the device for each account.
///
/// No record means setup is finished, which is also true of every account
/// made before this existed, so nobody who already uses the app is sent
/// back into setup. A record is written when a new account starts setup
/// and removed when setup reaches Home.
class OnboardingProgressStore {
  OnboardingProgressStore({Future<SharedPreferences>? preferences})
    : _preferences = preferences;

  static OnboardingProgressStore instance = OnboardingProgressStore();

  static String key(int userId) => 'onboarding.v1.user.$userId';

  /// Only set by tests. Otherwise asked for on each use (it's cached by
  /// the plugin), so nothing is held across app or test lifetimes.
  final Future<SharedPreferences>? _preferences;

  Future<OnboardingProgress?> load(int? userId) async {
    if (userId == null) return null;
    final prefs = await _safePrefs();
    final saved = prefs?.getString(key(userId));
    if (saved == null) return null;
    try {
      return OnboardingProgress.fromJson(jsonDecode(saved));
    } catch (_) {
      return null;
    }
  }

  Future<void> save(int? userId, OnboardingProgress progress) async {
    if (userId == null) return;
    final prefs = await _safePrefs();
    await prefs?.setString(key(userId), jsonEncode(progress.toJson()));
  }

  Future<void> clear(int? userId) async {
    if (userId == null) return;
    final prefs = await _safePrefs();
    await prefs?.remove(key(userId));
  }

  Future<SharedPreferences?> _safePrefs() async {
    try {
      return await (_preferences ?? SharedPreferences.getInstance());
    } catch (_) {
      return null;
    }
  }
}
