// Plain tests (no testWidgets), so real sockets work.
import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/offline/connectivity_status.dart';
import 'package:myhealthtrackr/services/offline/offline_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_client.dart';
import 'support/fake_server.dart';

void main() {
  final session = fakeSession();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ConnectivityStatus.instance.reset();
  });

  group('OfflineCache with the real client', () {
    late FakeServer server;
    late OfflineCache cache;
    late ApiClient client;

    setUp(() async {
      server = await FakeServer.start();
      cache = OfflineCache(saveDelay: Duration.zero);
      client = ApiClient(cache: cache);
    });
    tearDown(() => server.close());

    test(
      'answers from the saved copy when the server is unreachable',
      () async {
        server.handler = (_) => (
          200,
          [
            {'food_log_id': 7},
          ],
        );
        final address = server.uri('/users/1/food-logs?log_day=2026-12-09');
        expect(await client.getJsonList(address, session: session), [
          {'food_log_id': 7},
        ]);
        expect(ConnectivityStatus.instance.isOffline, isFalse);

        await server.close();
        expect(await client.getJsonList(address, session: session), [
          {'food_log_id': 7},
        ]);
        expect(ConnectivityStatus.instance.isOffline, isTrue);
      },
    );

    test('keeps each user\'s copy separate', () async {
      server.handler = (_) => (200, {'id': 1});
      final address = server.uri('/users/me');
      await client.getJson(address, session: session);
      await server.close();

      expect(await client.getJson(address, session: session), {'id': 1});
      await expectLater(
        client.getJson(address, session: fakeSession(userId: 2)),
        throwsA(isA<ApiFailure>().having((e) => e.isNetworkError, 'net', true)),
      );
    });

    test('does not save food search results', () async {
      server.handler = (_) => (200, <Object>[]);
      final search = server.uri('/users/me/foods/search?q=oat');
      await client.getJsonList(search, session: session);
      await server.close();
      await expectLater(
        client.getJsonList(search, session: session),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('does not use the saved copy for server errors', () async {
      server.handler = (_) => (200, {'id': 1});
      final address = server.uri('/users/me');
      await client.getJson(address, session: session);
      server.handler = (_) => (500, {'detail': 'boom'});
      await expectLater(
        client.getJson(address, session: session),
        throwsA(isA<ApiFailure>().having((e) => e.statusCode, 'status', 500)),
      );
    });
  });
}
