import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';

/// The user's appearance: Dark (the default) or Light, and an accent
/// colour (orange by default).
///
/// Saved on the device for each account, so two people sharing a phone
/// keep their own look. The last look used is also saved without an
/// account, so a signed-in launch opens in it instead of flashing dark.
/// Signed out, the app is always dark.
///
/// Changing it swaps [AppColours.palette]; the app listens and rebuilds
/// every screen.
class ThemeController extends ChangeNotifier {
  ThemeController({Future<SharedPreferences>? preferences})
    : _preferences = preferences;

  static ThemeController instance = ThemeController();

  static const _keyPrefix = 'appearance.v1';
  static String userKey(int userId) => '$_keyPrefix.user.$userId';
  static const lastKey = '$_keyPrefix.last';

  /// Fetched on first use, so creating the controller touches nothing.
  Future<SharedPreferences>? _preferences;

  AppThemeMode _mode = AppThemeMode.dark;
  AccentColour _accent = AccentColour.orange;
  int? _userId;
  bool _accountKnown = false;

  AppThemeMode get mode => _mode;
  AccentColour get accent => _accent;
  bool get isDark => _mode == AppThemeMode.dark;

  /// Applies the last look used on this device. Call before the first
  /// frame.
  Future<void> loadLast() async {
    final prefs = await _safePrefs();
    _apply(_decode(prefs?.getString(lastKey)), save: false);
  }

  /// Switches to [userId]'s saved look, or keeps the current one for a
  /// user who has never picked one. Signed out (null), the app is always
  /// dark: the start and sign-in screens sit on a dark photo.
  Future<void> useAccount(int? userId) async {
    if (_accountKnown && userId == _userId) return;
    _accountKnown = true;
    _userId = userId;
    if (userId == null) {
      _apply((AppThemeMode.dark, AccentColour.orange), save: false);
      return;
    }
    final prefs = await _safePrefs();
    final saved = prefs?.getString(userKey(userId));
    if (saved == null) {
      // First time on this account: keep what's on screen and save it.
      await _save();
      return;
    }
    _apply(_decode(saved), save: false);
    await prefs?.setString(lastKey, saved);
  }

  Future<void> setMode(AppThemeMode mode) async {
    if (mode == _mode) return;
    await _apply((mode, _accent));
  }

  Future<void> setAccent(AccentColour accent) async {
    if (accent.id == _accent.id) return;
    await _apply((_mode, accent));
  }

  Future<void> _apply(
    (AppThemeMode, AccentColour) look, {
    bool save = true,
  }) async {
    final (mode, accent) = look;
    final changed = mode != _mode || accent.id != _accent.id;
    _mode = mode;
    _accent = accent;
    AppColours.palette = AppPalette.of(mode, accent);
    if (changed) notifyListeners();
    if (save) await _save();
  }

  /// Status bar icons that read on the page colour.
  SystemUiOverlayStyle get overlayStyle =>
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

  String _encode() => jsonEncode({'mode': _mode.id, 'accent': _accent.id});

  static (AppThemeMode, AccentColour) _decode(String? raw) {
    if (raw == null) return (AppThemeMode.dark, AccentColour.orange);
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return (
        AppThemeMode.fromId(data['mode'] as String?),
        AccentColour.fromId(data['accent'] as String?),
      );
    } catch (_) {
      return (AppThemeMode.dark, AccentColour.orange);
    }
  }

  Future<void> _save() async {
    final prefs = await _safePrefs();
    if (prefs == null) return;
    final value = _encode();
    await prefs.setString(lastKey, value);
    final userId = _userId;
    if (userId != null) await prefs.setString(userKey(userId), value);
  }

  Future<SharedPreferences?> _safePrefs() async {
    try {
      return await (_preferences ??= SharedPreferences.getInstance());
    } catch (_) {
      return null;
    }
  }
}
