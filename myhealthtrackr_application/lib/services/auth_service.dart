import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:myhealthtrackr/config/app_config.dart';

class AuthFailure implements Exception {
  const AuthFailure(
    this.message, {
    this.isNetworkError = false,
    this.statusCode,
  });

  final String message;

  /// The API's HTTP status, when the API refused the request.
  final int? statusCode;

  /// The server couldn't be reached, so nothing is known about the session.
  final bool isNetworkError;

  @override
  String toString() => message;
}

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    this.isNewUser = false,
  });

  final String accessToken;
  final String refreshToken;
  final String tokenType;

  /// True when the sign-in that produced this session created the account.
  final bool isNewUser;

  String get authorizationValue => '$tokenType $accessToken';

  int? get userId {
    final payload = _decodeJwtPayload(accessToken);
    final subject = payload?['sub'];
    return switch (subject) {
      int value => value,
      String value => int.tryParse(value),
      _ => null,
    };
  }

  bool get isExpired {
    return _isTokenExpired(accessToken);
  }

  bool get isRefreshTokenExpired {
    return _isTokenExpired(refreshToken);
  }

  static Map<String, dynamic>? _decodeJwtPayload(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;

    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      return json is Map<String, dynamic> ? json : null;
    } on FormatException {
      return null;
    }
  }

  static bool _isTokenExpired(String token) {
    final payload = _decodeJwtPayload(token);
    if (payload == null) return true;

    final exp = payload['exp'];
    final expirySeconds = switch (exp) {
      int value => value,
      String value => int.tryParse(value) ?? -1,
      _ => -1,
    };

    if (expirySeconds <= 0) return true;

    final expiry = DateTime.fromMillisecondsSinceEpoch(
      expirySeconds * 1000,
      isUtc: true,
    );

    return !expiry.isAfter(DateTime.now().toUtc());
  }
}

class AuthService {
  const AuthService({HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory;

  final HttpClient Function()? _clientFactory;

  /// Exchanges a Firebase ID token for MyHealthTrackr API tokens.
  ///
  /// [name] is only used if this sign-in creates the account.
  Future<AuthSession> exchangeFirebaseToken({
    required String idToken,
    String? name,
  }) async {
    final httpClient = (_clientFactory ?? HttpClient.new).call();

    try {
      final request = await httpClient.postUrl(AppConfig.authFirebaseUri());
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      final trimmedName = name?.trim() ?? '';
      request.write(
        jsonEncode({
          'id_token': idToken,
          if (trimmedName.isNotEmpty) 'name': trimmedName,
        }),
      );

      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );

      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));

      final responseJson = _decodeObject(responseBody);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return _sessionFromResponse(responseJson);
      }

      throw AuthFailure(
        responseJson?['detail']?.toString() ??
            'Sign-in failed. Please try again.',
        statusCode: response.statusCode,
      );
    } on TimeoutException {
      throw const AuthFailure(
        'Sign-in timed out. Check your connection and try again.',
        isNetworkError: true,
      );
    } on SocketException {
      throw const AuthFailure(
        'Unable to reach the server. Check your connection and try again.',
        isNetworkError: true,
      );
    } on HttpException {
      throw const AuthFailure(
        'Unable to reach the server. Check your connection and try again.',
        isNetworkError: true,
      );
    } on FormatException {
      throw const AuthFailure('The server response was not valid JSON.');
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<AuthSession> refresh({required String refreshToken}) async {
    final httpClient = (_clientFactory ?? HttpClient.new).call();

    try {
      final request = await httpClient.postUrl(AppConfig.authRefreshUri());
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.write(jsonEncode({'refresh_token': refreshToken}));

      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );

      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));

      final responseJson = _decodeObject(responseBody);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return _sessionFromResponse(responseJson);
      }

      throw AuthFailure(
        responseJson?['detail']?.toString() ??
            'Your session has expired. Please sign in again.',
      );
    } on TimeoutException {
      throw const AuthFailure(
        'Session refresh timed out. Please check your connection and try again.',
        isNetworkError: true,
      );
    } on SocketException {
      throw const AuthFailure(
        'Unable to reach the server to refresh your session.',
        isNetworkError: true,
      );
    } on HttpException {
      throw const AuthFailure(
        'Unable to reach the server to refresh your session.',
        isNetworkError: true,
      );
    } on FormatException {
      throw const AuthFailure('The server response was not valid JSON.');
    } finally {
      httpClient.close(force: true);
    }
  }

  Map<String, dynamic>? _decodeObject(String responseBody) {
    if (responseBody.trim().isEmpty) return null;

    final decoded = jsonDecode(responseBody);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }

    throw const FormatException('Expected a JSON object.');
  }

  AuthSession _sessionFromResponse(Map<String, dynamic>? responseJson) {
    final accessToken = responseJson?['access_token']?.toString();
    if (accessToken == null || accessToken.isEmpty) {
      throw const AuthFailure('The server did not return an access token.');
    }

    final refreshToken = responseJson?['refresh_token']?.toString();
    if (refreshToken == null || refreshToken.isEmpty) {
      throw const AuthFailure('The server did not return a refresh token.');
    }

    return AuthSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: responseJson?['token_type']?.toString() ?? 'bearer',
      isNewUser: responseJson?['is_new_user'] == true,
    );
  }
}
