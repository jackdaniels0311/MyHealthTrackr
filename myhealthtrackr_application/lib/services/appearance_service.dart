import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_controller.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/theme_controller.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';

/// Saves the theme mode and accent to the signed-in user's account.
class AccountAppearanceRemote implements AppearanceRemote {
  AccountAppearanceRemote(this._auth, {ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  final AuthController _auth;
  final ApiClient _apiClient;

  @override
  Future<(AppThemeMode, AccentColour)?> fetch(int userId) async {
    final json = await _auth.withAuthenticatedSession((session) {
      _checkUser(session, userId);
      return _apiClient.getJson(
        AppConfig.userAppearanceUri(),
        session: session,
      );
    });
    return parse(json);
  }

  @override
  Future<void> save(int userId, AppThemeMode mode, AccentColour accent) {
    return _auth.withAuthenticatedSession((session) {
      _checkUser(session, userId);
      return _apiClient.putJson(
        AppConfig.userAppearanceUri(),
        session: session,
        body: {'theme_mode': mode.id, 'accent': accent.id},
      );
    });
  }

  /// The look in the API's reply, or null if the account has none saved.
  static (AppThemeMode, AccentColour)? parse(Map<String, dynamic>? json) {
    final mode = json?['theme_mode'] as String?;
    final accent = json?['accent'] as String?;
    if (mode == null || accent == null) return null;
    return (AppThemeMode.fromId(mode), AccentColour.fromId(accent));
  }

  /// Never mix up two accounts if someone else signed in meanwhile.
  static void _checkUser(AuthSession session, int userId) {
    if (session.userId != userId) {
      throw StateError('Signed in as another account.');
    }
  }
}
