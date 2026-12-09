import 'dart:convert';
import 'dart:io';

/// A request the [FakeServer] received.
class ReceivedRequest {
  ReceivedRequest(this.method, this.path, this.headers, this.body);

  final String method;
  final String path;
  final HttpHeaders headers;
  final String body;

  Map<String, dynamic> get json => jsonDecode(body) as Map<String, dynamic>;
}

/// A loopback HTTP server for testing the real HTTP clients.
///
/// [handler] returns (status code, body). Use [proxyClient] to send requests
/// for any http:// address through this server, which lets code with a fixed
/// API base URL be tested too.
class FakeServer {
  FakeServer._(this._server);

  final HttpServer _server;
  final List<ReceivedRequest> requests = [];
  (int, Object?) Function(ReceivedRequest request) handler = (_) => (200, {});

  static Future<FakeServer> start() async {
    final server = FakeServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    server._server.listen(server._handle);
    return server;
  }

  Uri uri(String path) => Uri.parse('http://127.0.0.1:${_server.port}$path');

  HttpClient proxyClient() =>
      HttpClient()..findProxy = (_) => 'PROXY 127.0.0.1:${_server.port}';

  Future<void> _handle(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    final received = ReceivedRequest(
      request.method,
      request.uri.path,
      request.headers,
      body,
    );
    requests.add(received);
    final (status, responseBody) = handler(received);
    request.response.statusCode = status;
    if (responseBody is String) {
      request.response.write(responseBody);
    } else if (responseBody != null) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(responseBody));
    }
    await request.response.close();
  }

  Future<void> close() => _server.close(force: true);
}
