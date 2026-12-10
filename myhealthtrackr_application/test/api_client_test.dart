// Plain tests (no testWidgets), so real sockets work.
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';

import 'support/fake_api_client.dart';
import 'support/fake_server.dart';

void main() {
  late FakeServer server;
  const client = ApiClient();

  setUp(() async => server = await FakeServer.start());
  tearDown(() => server.close());

  test('sends JSON with the bearer token and decodes the response', () async {
    server.handler = (request) => (201, {'id': 5, 'echo': request.json});
    final session = fakeSession(userId: 5);

    final response = await client.postJson(
      server.uri('/things'),
      session: session,
      body: {'name': 'Oats'},
    );

    expect(response, {
      'id': 5,
      'echo': {'name': 'Oats'},
    });
    final request = server.requests.single;
    expect(request.method, 'POST');
    expect(
      request.headers.value('authorization'),
      'bearer ${session.accessToken}',
    );
    expect(request.headers.contentType?.mimeType, 'application/json');
  });

  test('GET, PUT and DELETE use the right methods', () async {
    server.handler = (request) =>
        (200, request.method == 'DELETE' ? null : {'ok': true});
    await client.getJson(server.uri('/a'));
    await client.putJson(server.uri('/a'), body: {});
    await client.delete(server.uri('/a'));
    expect(server.requests.map((r) => r.method), ['GET', 'PUT', 'DELETE']);
  });

  test('decodes lists, and treats an empty body as an empty list', () async {
    server.handler = (_) => (
      200,
      [
        {'id': 1},
        {'id': 2},
      ],
    );
    expect(await client.getJsonList(server.uri('/list')), [
      {'id': 1},
      {'id': 2},
    ]);
    server.handler = (_) => (200, '');
    expect(await client.getJsonList(server.uri('/list')), isEmpty);
  });

  test('errors carry the API detail and status code', () async {
    server.handler = (_) => (
      429,
      {'detail': 'Too many attempts. Please wait 1 minute and try again.'},
    );
    await expectLater(
      client.postJson(server.uri('/users/1/meal-plans/generate')),
      throwsA(
        isA<ApiFailure>()
            .having((e) => e.statusCode, 'statusCode', 429)
            .having((e) => e.message, 'message', contains('Too many attempts')),
      ),
    );

    server.handler = (_) => (404, {'detail': 'Not found'});
    await expectLater(
      client.getJsonList(server.uri('/list')),
      throwsA(isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 404)),
    );
  });

  test('errors without a detail get a generic message', () async {
    server.handler = (_) => (500, '');
    await expectLater(
      client.getJson(server.uri('/boom')),
      throwsA(
        isA<ApiFailure>().having((e) => e.message, 'message', contains('500')),
      ),
    );
  });

  test('invalid JSON is reported', () async {
    server.handler = (_) => (200, '<html>');
    await expectLater(
      client.getJson(server.uri('/html')),
      throwsA(
        isA<ApiFailure>().having(
          (e) => e.message,
          'message',
          contains('not valid JSON'),
        ),
      ),
    );
    server.handler = (_) => (200, {'not': 'a list'});
    await expectLater(
      client.getJsonList(server.uri('/x')),
      throwsA(isA<ApiFailure>()),
    );
  });

  test('an unreachable server is reported', () async {
    final address = server.uri('/x');
    await server.close();
    await expectLater(
      client.getJson(address),
      throwsA(
        isA<ApiFailure>()
            .having((e) => e.message, 'message', contains('offline'))
            .having((e) => e.isNetworkError, 'isNetworkError', isTrue),
      ),
    );
  });
}
