import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/auth_token_store.dart';
import 'package:myhealthtrackr/services/identity_provider.dart';
import 'package:myhealthtrackr/services/offline/offline_cache.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AuthStatus { loading, authenticated, unauthenticated }

class AuthController extends ChangeNotifier {
  AuthController({
    AuthService? authService,
    AuthTokenStore? tokenStore,
    IdentityProvider? identityProvider,
    Future<SharedPreferences>? preferences,
    ApiClient? apiClient,
  }) : _authService = authService ?? const AuthService(),
       _apiClient = apiClient ?? const ApiClient(),
       _tokenStore = tokenStore ?? const SecureAuthTokenStore(),
       _identity = identityProvider ?? FirebaseIdentityProvider(),
       _preferences = preferences ?? SharedPreferences.getInstance();

  static const _accessTokenKey = 'auth.access_token';
  static const _refreshTokenKey = 'auth.refresh_token';
  static const _tokenTypeKey = 'auth.token_type';
  static const _emailKey = 'auth.email';

  final AuthService _authService;
  final ApiClient _apiClient;
  final AuthTokenStore _tokenStore;
  final IdentityProvider _identity;
  final Future<SharedPreferences> _preferences;

  AuthStatus _status = AuthStatus.loading;
  AuthSession? _session;
  String? _currentEmail;
  Future<AuthSession?>? _refreshInFlight;

  AuthStatus get status => _status;
  AuthSession? get session => _session;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  String? get currentEmail => _currentEmail;

  /// The display name from the latest sign-in (e.g. the Google account's).
  String? get lastSignInName => _lastSignInName;
  String? _lastSignInName;

  Future<void> restoreSession() async {
    _status = AuthStatus.loading;
    notifyListeners();

    try {
      final preferences = await _preferences;
      final storedTokens = await _readStoredSessionTokens(preferences);
      final accessToken = storedTokens.accessToken;
      final refreshToken = storedTokens.refreshToken;
      final tokenType = storedTokens.tokenType;
      _currentEmail = preferences.getString(_emailKey);

      if (accessToken == null || tokenType == null) {
        await _setUnauthenticated(clearStorage: true);
        return;
      }

      final restoredSession = AuthSession(
        accessToken: accessToken,
        refreshToken: refreshToken ?? '',
        tokenType: tokenType,
      );

      if (restoredSession.isExpired) {
        if (refreshToken != null && refreshToken.isNotEmpty) {
          final AuthSession? refreshedSession;
          try {
            refreshedSession = await refreshSession(notify: false);
          } on AuthFailure catch (error) {
            if (!error.isNetworkError) rethrow;
            // Offline: stay signed in with the stored tokens so cached data
            // and offline logging work. The refresh is retried on the next
            // request once the server can be reached.
            _session = restoredSession;
            _status = AuthStatus.authenticated;
            notifyListeners();
            return;
          }
          if (refreshedSession != null) {
            _session = refreshedSession;
            _status = AuthStatus.authenticated;
            notifyListeners();
            return;
          }
        }

        await _setUnauthenticated(clearStorage: true);
        return;
      }

      _session = restoredSession;
      _status = AuthStatus.authenticated;
      notifyListeners();
    } catch (error, stackTrace) {
      debugPrint('Failed to restore session: $error');
      debugPrintStack(stackTrace: stackTrace);
      await _setUnauthenticated(clearStorage: true);
    }
  }

  /// Signs in with an email and password held by Firebase.
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final identity = await _identity.signInWithEmail(
      email: email,
      password: password,
    );
    return _completeSignIn(identity, fallbackEmail: email);
  }

  /// Creates a Firebase email/password account and signs in with it.
  Future<AuthSession> createAccount({
    required String name,
    required String email,
    required String password,
  }) async {
    final identity = await _identity.createAccountWithEmail(
      name: name,
      email: email,
      password: password,
    );
    return _completeSignIn(identity, fallbackEmail: email, name: name);
  }

  /// Signs in (or up) with Google. Returns null if the user cancelled.
  Future<AuthSession?> signInWithGoogle() async {
    final identity = await _identity.signInWithGoogle();
    if (identity == null) return null;
    return _completeSignIn(identity, name: identity.displayName);
  }

  Future<void> sendPasswordReset(String email) {
    return _identity.sendPasswordReset(email.trim());
  }

  Future<AuthSession> _completeSignIn(
    IdentityToken identity, {
    String? fallbackEmail,
    String? name,
  }) async {
    final AuthSession session;
    try {
      session = await _authService.exchangeFirebaseToken(
        idToken: identity.idToken,
        name: name,
      );
    } on AuthFailure catch (error) {
      if (error.statusCode == 409 &&
          !identity.emailVerified &&
          error.message.contains('Verify your email')) {
        // An account from before the move to Firebase has this email. It is
        // linked once the address is verified, so send the link again.
        try {
          await _identity.sendEmailVerification();
        } on AuthFailure catch (sendError) {
          debugPrint('Could not resend verification email: $sendError');
        }
        await _identity.signOut();
        throw AuthFailure(
          'You already have a MyHealthTrackr account with this email. '
          "We've sent a verification link to ${identity.email ?? fallbackEmail}. "
          'Open it, then sign in again to keep your data.',
          statusCode: 409,
        );
      }
      await _identity.signOut();
      rethrow;
    }

    final email = identity.email ?? fallbackEmail;
    await _storeSession(session, email: email);
    _session = session;
    _currentEmail = email;
    _lastSignInName = identity.displayName ?? name;
    _status = AuthStatus.authenticated;
    notifyListeners();
    return session;
  }

  Future<AuthSession?> ensureValidSession() async {
    final session = _session;
    if (session == null) return null;
    if (!session.isExpired) return session;
    try {
      return await refreshSession();
    } on AuthFailure catch (error) {
      if (!error.isNetworkError) rethrow;
      // Offline: hand back the expired session. Requests made with it fail
      // as offline, so callers can use cached data or queue the change.
      return session;
    }
  }

  Future<AuthSession?> refreshSession({bool notify = true}) async {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final future = _refreshSessionInternal(notify: notify);
    _refreshInFlight = future;

    try {
      return await future;
    } finally {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    }
  }

  Future<T> withAuthenticatedSession<T>(
    Future<T> Function(AuthSession session) action,
  ) async {
    final session = await ensureValidSession();
    if (session == null) {
      throw const AuthFailure('Please sign in again to continue.');
    }

    try {
      return await action(session);
    } on ApiFailure catch (error) {
      if (error.statusCode != 401 && error.statusCode != 403) {
        rethrow;
      }

      final AuthSession? refreshedSession;
      try {
        refreshedSession = await refreshSession();
      } on AuthFailure catch (refreshError) {
        if (!refreshError.isNetworkError) rethrow;
        throw const ApiFailure.offline();
      }
      if (refreshedSession == null) {
        throw const AuthFailure(
          'Your session has expired. Please sign in again.',
        );
      }

      return action(refreshedSession);
    }
  }

  Future<void> logout() async {
    await _identity.signOut();
    await _setUnauthenticated(clearStorage: true);
  }

  /// How the user confirms it's them before deleting their account.
  Future<ReauthMethod> accountReauthMethod() => _identity.reauthMethod();

  /// Confirms the user with their password, ahead of [deleteAccount].
  Future<void> reauthenticateWithPassword(String password) async {
    final email = _currentEmail;
    if (email == null || email.isEmpty) {
      throw const AuthFailure('Please sign in again to continue.');
    }
    await _identity.reauthenticateWithPassword(
      email: email,
      password: password,
    );
  }

  /// Confirms the user with Google, ahead of [deleteAccount]. Returns false
  /// if they closed the Google sheet.
  Future<bool> reauthenticateWithGoogle() {
    return _identity.reauthenticateWithGoogle(expectedEmail: _currentEmail);
  }

  /// Permanently deletes the account: first everything the API stores, then
  /// the Firebase sign-in, then what this device keeps for the user. Ends
  /// signed out.
  ///
  /// Confirm the user first with [reauthenticateWithPassword] or
  /// [reauthenticateWithGoogle], because Firebase only deletes a sign-in made
  /// in the last few minutes.
  Future<void> deleteAccount() async {
    final userId = _session?.userId;
    await withAuthenticatedSession(
      (session) => _apiClient.delete(AppConfig.userMeUri(), session: session),
    );

    // The data is gone at this point, so a failure here mustn't stop the
    // sign-out. Signing in again would only start a new, empty account.
    try {
      await _identity.deleteSignInAccount();
    } on AuthFailure catch (error) {
      debugPrint('Could not delete the Firebase sign-in: $error');
    }
    if (userId != null) {
      try {
        await PendingSyncQueue.shared?.removeUser(userId);
      } catch (error) {
        debugPrint('Could not clear offline logs: $error');
      }
    }
    await logout();
  }

  Map<String, String> buildAuthHeaders() {
    final session = _session;
    if (session == null) {
      throw StateError('No authenticated session is available.');
    }

    return <String, String>{
      HttpHeaders.authorizationHeader: session.authorizationValue,
    };
  }

  Future<void> _storeSession(AuthSession session, {String? email}) async {
    await _tokenStore.write(_accessTokenKey, session.accessToken);
    await _tokenStore.write(_refreshTokenKey, session.refreshToken);
    await _tokenStore.write(_tokenTypeKey, session.tokenType);
    if (email != null) {
      final preferences = await _preferences;
      await preferences.setString(_emailKey, email);
      _currentEmail = email;
    }
  }

  Future<void> _clearStoredSession() async {
    final preferences = await _preferences;
    await _tokenStore.delete(_accessTokenKey);
    await _tokenStore.delete(_refreshTokenKey);
    await _tokenStore.delete(_tokenTypeKey);
    await preferences.remove(_accessTokenKey);
    await preferences.remove(_refreshTokenKey);
    await preferences.remove(_tokenTypeKey);
    await preferences.remove(_emailKey);
    // Saved copies of the user's data go with the session. Logs still
    // waiting to sync are kept and sync when that user signs in again.
    await OfflineCache.shared?.clear();
  }

  Future<AuthSession?> _refreshSessionInternal({required bool notify}) async {
    final refreshToken =
        _session?.refreshToken ?? await _readStoredValue(_refreshTokenKey);

    if (refreshToken == null || refreshToken.isEmpty) {
      await _setUnauthenticated(clearStorage: true, notify: notify);
      return null;
    }

    try {
      final refreshedSession = await _authService.refresh(
        refreshToken: refreshToken,
      );
      await _storeSession(refreshedSession, email: _currentEmail);
      _session = refreshedSession;
      _status = AuthStatus.authenticated;
      if (notify) {
        notifyListeners();
      }
      return refreshedSession;
    } on AuthFailure catch (error) {
      // A network failure says nothing about the tokens: keep them.
      if (error.isNetworkError) rethrow;
      await _setUnauthenticated(clearStorage: true, notify: notify);
      return null;
    }
  }

  Future<String?> _readStoredValue(String key) async {
    return _tokenStore.read(key);
  }

  Future<_StoredSessionTokens> _readStoredSessionTokens(
    SharedPreferences preferences,
  ) async {
    var accessToken = await _tokenStore.read(_accessTokenKey);
    var refreshToken = await _tokenStore.read(_refreshTokenKey);
    var tokenType = await _tokenStore.read(_tokenTypeKey);

    final legacyAccessToken = preferences.getString(_accessTokenKey);
    final legacyRefreshToken = preferences.getString(_refreshTokenKey);
    final legacyTokenType = preferences.getString(_tokenTypeKey);
    final hasLegacyTokens =
        legacyAccessToken != null ||
        legacyRefreshToken != null ||
        legacyTokenType != null;

    if (accessToken == null && legacyAccessToken != null) {
      accessToken = legacyAccessToken;
      await _tokenStore.write(_accessTokenKey, legacyAccessToken);
    }
    if (refreshToken == null && legacyRefreshToken != null) {
      refreshToken = legacyRefreshToken;
      await _tokenStore.write(_refreshTokenKey, legacyRefreshToken);
    }
    if (tokenType == null && legacyTokenType != null) {
      tokenType = legacyTokenType;
      await _tokenStore.write(_tokenTypeKey, legacyTokenType);
    }

    if (hasLegacyTokens) {
      await preferences.remove(_accessTokenKey);
      await preferences.remove(_refreshTokenKey);
      await preferences.remove(_tokenTypeKey);
    }

    return _StoredSessionTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: tokenType,
    );
  }

  Future<void> _setUnauthenticated({
    required bool clearStorage,
    bool notify = true,
  }) async {
    if (clearStorage) {
      await _clearStoredSession();
    }

    _session = null;
    _currentEmail = null;
    _status = AuthStatus.unauthenticated;

    if (notify) {
      notifyListeners();
    }
  }
}

class _StoredSessionTokens {
  const _StoredSessionTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
  });

  final String? accessToken;
  final String? refreshToken;
  final String? tokenType;
}
