import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/offline/connectivity_status.dart';
import 'package:myhealthtrackr/services/offline/offline_cache.dart';

class ApiFailure implements Exception {
  const ApiFailure(
    this.message, {
    this.statusCode,
    this.isNetworkError = false,
  });

  /// The phone could not reach the server (no connection, or it timed out).
  const ApiFailure.offline([
    this.message = "You're offline. Check your connection and try again.",
  ]) : statusCode = null,
       isNetworkError = true;

  final String message;
  final int? statusCode;

  /// True when the request never got an answer from the server, so the
  /// caller can fall back to cached data or queue the change for later.
  final bool isNetworkError;

  @override
  String toString() => message;
}

class ApiClient {
  const ApiClient({HttpClient Function()? clientFactory, OfflineCache? cache})
    : _clientFactory = clientFactory,
      _cache = cache;

  final HttpClient Function()? _clientFactory;
  final OfflineCache? _cache;

  /// The app-wide cache unless one was passed in. Null in tests by default.
  OfflineCache? get _activeCache => _cache ?? OfflineCache.shared;

  Future<Map<String, dynamic>?> getJson(Uri uri, {AuthSession? session}) async {
    final cached = await _withOfflineFallback(
      uri,
      session,
      () => _sendJsonRequest(uri, method: 'GET', session: session),
    );
    return cached is Map<String, dynamic> ? cached : null;
  }

  Future<List<Map<String, dynamic>>> getJsonList(
    Uri uri, {
    AuthSession? session,
  }) async {
    final cached = await _withOfflineFallback(
      uri,
      session,
      () => _sendJsonListRequest(uri, session: session),
    );
    return cached is List
        ? cached.whereType<Map<String, dynamic>>().toList()
        : const <Map<String, dynamic>>[];
  }

  /// Runs a GET, saving its answer for offline use. When the phone is
  /// offline, answers from the last saved copy instead, if there is one.
  Future<Object?> _withOfflineFallback(
    Uri uri,
    AuthSession? session,
    Future<Object?> Function() request,
  ) async {
    final cache = _activeCache;
    final cacheable = cache != null && OfflineCache.isCacheable(uri);
    try {
      final result = await request();
      if (cacheable) {
        await cache.write(uri, session, result);
      }
      return result;
    } on ApiFailure catch (error) {
      if (!cacheable || !error.isNetworkError) rethrow;
      final cached = await cache.read(uri, session);
      if (cached == null) rethrow;
      return cached.json;
    }
  }

  Future<Map<String, dynamic>?> postJson(
    Uri uri, {
    AuthSession? session,
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    return _sendJsonRequest(
      uri,
      method: 'POST',
      session: session,
      body: body,
      timeout: timeout,
    );
  }

  Future<Map<String, dynamic>?> putJson(
    Uri uri, {
    AuthSession? session,
    Map<String, dynamic>? body,
  }) async {
    return _sendJsonRequest(uri, method: 'PUT', session: session, body: body);
  }

  Future<void> delete(Uri uri, {AuthSession? session}) async {
    await _sendJsonRequest(uri, method: 'DELETE', session: session);
  }

  Future<Map<String, dynamic>?> _sendJsonRequest(
    Uri uri, {
    required String method,
    AuthSession? session,
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final httpClient = (_clientFactory ?? HttpClient.new).call();

    try {
      final request = switch (method) {
        'GET' => await httpClient.getUrl(uri),
        'POST' => await httpClient.postUrl(uri),
        'PUT' => await httpClient.putUrl(uri),
        'DELETE' => await httpClient.deleteUrl(uri),
        _ => throw UnsupportedError('Unsupported HTTP method: $method'),
      };

      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      if (session != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          session.authorizationValue,
        );
      }

      if (body != null) {
        request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        request.write(jsonEncode(body));
      }

      final response = await request.close().timeout(timeout);
      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      ConnectivityStatus.instance.reportOnline();
      final responseJson = _decodeObject(responseBody);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return responseJson;
      }

      throw ApiFailure(
        responseJson?['detail']?.toString() ??
            responseJson?['message']?.toString() ??
            'Request failed with status ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    } on SocketException {
      ConnectivityStatus.instance.reportOffline();
      throw const ApiFailure.offline();
    } on HttpException {
      ConnectivityStatus.instance.reportOffline();
      throw const ApiFailure.offline();
    } on TimeoutException {
      ConnectivityStatus.instance.reportOffline();
      throw const ApiFailure.offline(
        "The server didn't answer in time. Check your connection and try again.",
      );
    } on FormatException {
      throw const ApiFailure('The API response was not valid JSON.');
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<List<Map<String, dynamic>>> _sendJsonListRequest(
    Uri uri, {
    AuthSession? session,
  }) async {
    final httpClient = (_clientFactory ?? HttpClient.new).call();

    try {
      final request = await httpClient.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      if (session != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          session.authorizationValue,
        );
      }

      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      ConnectivityStatus.instance.reportOnline();

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return _decodeList(responseBody);
      }

      final responseJson = _decodeObject(responseBody);
      throw ApiFailure(
        responseJson?['detail']?.toString() ??
            responseJson?['message']?.toString() ??
            'Request failed with status ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    } on SocketException {
      ConnectivityStatus.instance.reportOffline();
      throw const ApiFailure.offline();
    } on HttpException {
      ConnectivityStatus.instance.reportOffline();
      throw const ApiFailure.offline();
    } on TimeoutException {
      ConnectivityStatus.instance.reportOffline();
      throw const ApiFailure.offline(
        "The server didn't answer in time. Check your connection and try again.",
      );
    } on FormatException {
      throw const ApiFailure('The API response was not valid JSON.');
    } finally {
      httpClient.close(force: true);
    }
  }

  Map<String, dynamic>? _decodeObject(String responseBody) {
    if (responseBody.trim().isEmpty) return null;

    final decoded = jsonDecode(responseBody);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  List<Map<String, dynamic>> _decodeList(String responseBody) {
    if (responseBody.trim().isEmpty) return const <Map<String, dynamic>>[];

    final decoded = jsonDecode(responseBody);
    if (decoded is! List) {
      throw const FormatException('Expected a JSON array.');
    }

    return decoded.map((item) {
      if (item is Map<String, dynamic>) {
        return item;
      }

      throw const FormatException(
        'Expected each array item to be a JSON object.',
      );
    }).toList();
  }
}
