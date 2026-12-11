import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';

/// The user's appearance: Dark (the default) or Light, and an accent
/// colour (orange by default).
///
/// Saved to the account through [remote], so the look follows the user to
/// their other devices. It is also kept on the device for each account, so
/// the app opens in it straight away and works offline, and two people
/// sharing a phone keep their own look. A change made offline is marked
/// unsynced and sent the next time the account syncs. The last look used is
/// also saved without an account, so a signed-in launch opens in it instead
/// of flashing dark. Signed out, the app is always dark.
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

  /// Set while a change on this device hasn't reached the account yet.
  static String unsyncedKey(int userId) => '$_keyPrefix.user.$userId.unsynced';

  /// Where the look is saved on the account. Null in tests and before the
  /// app has set it up; the look is then kept on the device only.
  AppearanceRemote? remote;

  /// Bumped by every change the user makes and every account switch, so a
  /// reply from the account that arrives after one is ignored.
  int _generation = 0;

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
    _generation++;
    if (userId == null) {
      _apply((AppThemeMode.dark, AccentColour.orange), save: false);
      return;
    }
    final prefs = await _safePrefs();
    final saved = prefs?.getString(userKey(userId));
    if (saved == null) {
      // First time on this device: keep what's on screen until the account
      // says otherwise.
      await _save();
    } else {
      _apply(_decode(saved), save: false);
      await prefs?.setString(lastKey, saved);
    }
    await syncWithAccount();
  }

  /// Brings this device and the account into line: sends a change made
  /// here that hasn't reached the account yet, or else uses the look saved
  /// to the account (which another device may have changed). An account
  /// with no look saved gets this device's. Failures, such as being
  /// offline, leave the look as it is and are tried again next time.
  Future<void> syncWithAccount() async {
    final userId = _userId;
    final remote = this.remote;
    if (userId == null || remote == null) return;
    final prefs = await _safePrefs();
    if (prefs?.getBool(unsyncedKey(userId)) ?? false) {
      await _push(userId);
      return;
    }
    final generation = _generation;
    final (AppThemeMode, AccentColour)? saved;
    try {
      saved = await remote.fetch(userId);
    } catch (error) {
      debugPrint('Could not load the look from the account: $error');
      return;
    }
    // Signed out, switched account or picked a new look meanwhile.
    if (generation != _generation || userId != _userId) return;
    if (saved == null) {
      await _push(userId);
      return;
    }
    await _apply(saved, save: false);
    await _save();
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
    if (save) {
      _generation++;
      await _save();
      final userId = _userId;
      if (userId != null && remote != null) {
        final prefs = await _safePrefs();
        await prefs?.setBool(unsyncedKey(userId), true);
        await _push(userId);
      }
    }
  }

  /// Sends the current look to [userId]'s account, and clears the unsynced
  /// mark if nothing changed while it was on its way.
  Future<void> _push(int userId) async {
    final remote = this.remote;
    if (remote == null || userId != _userId) return;
    final generation = _generation;
    try {
      await remote.save(userId, _mode, _accent);
    } catch (error) {
      debugPrint('Could not save the look to the account: $error');
      final prefs = await _safePrefs();
      await prefs?.setBool(unsyncedKey(userId), true);
      return;
    }
    if (generation != _generation) return;
    final prefs = await _safePrefs();
    await prefs?.remove(unsyncedKey(userId));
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

  /// Keeps the look on the device, for a fast start and offline use.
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

/// Saves the look to the user's account, so it follows them to other
/// devices. [fetch] returns null when the account has none saved yet.
abstract class AppearanceRemote {
  Future<(AppThemeMode, AccentColour)?> fetch(int userId);
  Future<void> save(int userId, AppThemeMode mode, AccentColour accent);
}
