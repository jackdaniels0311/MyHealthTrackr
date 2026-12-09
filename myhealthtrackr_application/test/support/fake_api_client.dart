import 'dart:convert';

import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';

/// One request a service made through [FakeApiClient].
class RecordedRequest {
  RecordedRequest(this.method, this.uri, this.body, this.session);

  final String method;
  final Uri uri;
  final Map<String, dynamic>? body;
  final AuthSession? session;

  /// "GET /users/1/goals" (query string left out).
  String get route => '$method ${uri.path}';

  @override
  String toString() => '$method $uri ${body ?? ''}';
}

/// An [ApiClient] that answers from canned responses instead of the network.
///
/// Register answers with [on] using "METHOD /path" keys. A value can be a
/// JSON map, a list of maps, an [ApiFailure] to throw, or a function of the
/// request returning one of those.
class FakeApiClient extends ApiClient {
  FakeApiClient([Map<String, Object?>? responses])
    : _responses = {...?responses};

  final Map<String, Object?> _responses;
  final List<RecordedRequest> requests = [];

  void on(String route, Object? response) => _responses[route] = response;

  List<RecordedRequest> requestsTo(String route) =>
      requests.where((request) => request.route == route).toList();

  Object? _answer(
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
    AuthSession? session,
  }) {
    // Round-trip the body through JSON, as the real client does.
    final encodedBody = body == null
        ? null
        : jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
    final request = RecordedRequest(method, uri, encodedBody, session);
    requests.add(request);

    if (!_responses.containsKey(request.route)) {
      throw StateError('No fake response for ${request.route}');
    }
    var response = _responses[request.route];
    if (response is Function) {
      response = response(request);
    }
    if (response is ApiFailure) {
      throw response;
    }
    return response;
  }

  @override
  Future<Map<String, dynamic>?> getJson(
    Uri uri, {
    AuthSession? session,
  }) async => _answer('GET', uri, session: session) as Map<String, dynamic>?;

  @override
  Future<List<Map<String, dynamic>>> getJsonList(
    Uri uri, {
    AuthSession? session,
  }) async {
    final response = _answer('GET', uri, session: session);
    return (response as List?)?.cast<Map<String, dynamic>>() ?? const [];
  }

  @override
  Future<Map<String, dynamic>?> postJson(
    Uri uri, {
    AuthSession? session,
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 15),
  }) async =>
      _answer('POST', uri, body: body, session: session)
          as Map<String, dynamic>?;

  @override
  Future<Map<String, dynamic>?> putJson(
    Uri uri, {
    AuthSession? session,
    Map<String, dynamic>? body,
  }) async =>
      _answer('PUT', uri, body: body, session: session)
          as Map<String, dynamic>?;

  @override
  Future<void> delete(Uri uri, {AuthSession? session}) async {
    _answer('DELETE', uri, session: session);
  }
}

/// A JWT-shaped token. The app only decodes the payload, so no signature.
String fakeJwt({
  required int userId,
  Duration validFor = const Duration(hours: 1),
}) {
  String encode(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final expiry =
      DateTime.now().toUtc().add(validFor).millisecondsSinceEpoch ~/ 1000;
  return '${encode({'alg': 'none'})}.${encode({'sub': '$userId', 'exp': expiry})}.sig';
}

AuthSession fakeSession({int userId = 1}) => AuthSession(
  accessToken: fakeJwt(userId: userId),
  refreshToken: fakeJwt(userId: userId, validFor: const Duration(days: 30)),
  tokenType: 'bearer',
);
