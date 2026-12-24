import 'dart:async';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'fake_anythink.dart';

void main() {
  late FakeAnythink api;

  setUp(() {
    api = FakeAnythink();
    api.routes['GET /entities/orders/items'] = (_) => json(page([]));
  });

  group('refresh', () {
    test('ten requests at once share one refresh', () async {
      final client = await api.signedIn();
      api.now = api.now.add(const Duration(minutes: 31));
      await Future.wait([
        for (var i = 0; i < 10; i++) client.collection('orders').list(),
      ]);
      expect(api.refreshCalls, 1);
      expect(client.auth.isSignedIn, isTrue);
    });

    test('ten rejected requests at once share one refresh', () async {
      final client = await api.signedIn();
      api.revokeAccessTokens();
      await Future.wait([
        for (var i = 0; i < 10; i++) client.collection('orders').list(),
      ]);
      expect(api.refreshCalls, 1);
    });

    test('a late 401 uses tokens another request already refreshed', () async {
      final client = await api.signedIn();
      final slow = Completer<void>();
      var first = true;
      api.routes['GET /entities/slow/items'] = (request) async {
        if (first) {
          first = false;
          await slow.future;
          return http.Response('', 401);
        }
        return json(page([]));
      };
      final slowCall = client.collection('slow').list();
      await pumpEventQueue();
      await client.auth.refresh();
      slow.complete();
      await slowCall;
      expect(api.refreshCalls, 1);
    });

    test('happens before expiry, so no request is wasted', () async {
      final client = await api.signedIn();
      api.now = api.now.add(const Duration(minutes: 29, seconds: 45));
      await client.collection('orders').list();
      expect(api.refreshCalls, 1);
      expect(api.to('/entities/orders/items'), hasLength(1));
    });

    test('saves the new refresh token', () async {
      final client = await api.signedIn();
      await client.auth.refresh();
      final reopened = api.client();
      await reopened.restoreSession();
      await reopened.auth.refresh();
      expect(reopened.auth.isSignedIn, isTrue);
    });

    test('a request is replayed only once', () async {
      final client = await api.signedIn();
      api.routes['GET /entities/orders/items'] = (_) => http.Response('', 401);
      await expectLater(
        client.collection('orders').list(),
        throwsA(isA<AnythinkUnauthorizedException>()),
      );
      expect(api.to('/entities/orders/items'), hasLength(2));
    });
  });

  group('a failed refresh', () {
    test('keeps the user signed in when offline, then recovers', () async {
      final client = await api.signedIn();
      api.now = api.now.add(const Duration(hours: 1));
      api.beforeRefresh = () => throw http.ClientException('offline');
      await expectLater(
        client.collection('orders').list(),
        throwsA(isA<AnythinkNetworkException>()),
      );
      expect(client.auth.isSignedIn, isTrue);
      expect(await api.store.read(), isNotNull);

      api.beforeRefresh = null;
      await client.collection('orders').list();
    });

    test('keeps the user signed in on a server error', () async {
      final client = await api.signedIn();
      api.beforeRefresh = () => http.Response('', 503);
      await expectLater(
        client.auth.refresh(),
        throwsA(isA<AnythinkApiException>()),
      );
      expect(client.auth.isSignedIn, isTrue);
    });

    test('signs the user out when the server rejects the token', () async {
      final client = await api.signedIn();
      final events = <AuthEvent>[];
      client.auth.events.listen(events.add);
      api
        ..revokeAccessTokens()
        ..revokeRefreshTokens();
      await expectLater(
        client.collection('orders').list(),
        throwsA(isA<AnythinkUnauthorizedException>()),
      );
      expect(client.auth.isSignedIn, isFalse);
      expect(await api.store.read(), isNull);
      expect(events, [AuthEvent.expired]);
    });
  });

  group('sign out', () {
    test('during a refresh is not undone by it', () async {
      final client = await api.signedIn();
      final gate = Completer<http.Response?>();
      api.beforeRefresh = () => gate.future;
      final refresh = expectLater(
        client.auth.refresh(),
        throwsA(isA<AnythinkUnauthorizedException>()),
      );
      await pumpEventQueue();
      await client.auth.signOut();
      gate.complete(
        json({
          'access_token': 'late',
          'refresh_token': 'late',
          'expires_in': 1800,
        }),
      );
      await refresh;
      expect(client.auth.isSignedIn, isFalse);
      expect(await api.store.read(), isNull);
    });

    test('works offline', () async {
      final api = FakeAnythink();
      var offline = false;
      final client = AnythinkClient(
        projectId: 42,
        sessionStore: api.store,
        httpClient: _Switchable(() => offline),
      );
      await client.auth.signIn(email: 'a@example.com', password: 'x');
      offline = true;
      await client.auth.signOut();
      expect(client.auth.isSignedIn, isFalse);
      expect(await api.store.read(), isNull);
    });
  });

  test("one user's request is never replayed as the next user", () async {
    final client = await api.signedIn();
    final gate = Completer<void>();
    api.routes['POST /entities/orders/items'] = (_) async {
      await gate.future;
      return http.Response('', 401);
    };
    final write = expectLater(
      client.collection('orders').create({'total': 1}),
      throwsA(isA<AnythinkUnauthorizedException>()),
    );
    await pumpEventQueue();
    await client.auth.signOut();
    await client.auth.signIn(email: 'bob@example.com', password: 'Passw0rd!');
    gate.complete();
    await write;
    expect(api.to('/entities/orders/items'), hasLength(1));
  });

  group('restoreSession', () {
    test('restores without a network call', () async {
      await api.signedIn();
      final client = api.client();
      await client.restoreSession();
      expect(client.auth.isSignedIn, isTrue);
      expect(api.requests, isEmpty);
    });

    test('treats unreadable data as signed out', () async {
      await api.store.write('not json');
      final client = api.client();
      await client.restoreSession();
      expect(client.auth.isSignedIn, isFalse);
      expect(await api.store.read(), isNull);
    });
  });

  test('requests before sign-in fail without a network call', () async {
    await expectLater(
      api.client().collection('orders').list(),
      throwsA(isA<AnythinkUnauthorizedException>()),
    );
    expect(api.requests, isEmpty);
  });

  test('toString does not leak tokens', () async {
    final client = await api.signedIn();
    expect('${client.auth.session}', isNot(contains('access1')));
    expect('${client.auth.session}', isNot(contains('refresh1')));
  });
}

class _Switchable extends http.BaseClient {
  _Switchable(this.isOffline);

  final bool Function() isOffline;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (isOffline()) throw http.ClientException('offline');
    final response = json({
      'access_token': 'a',
      'refresh_token': 'r',
      'expires_in': 1800,
    });
    return http.StreamedResponse(Stream.value(response.bodyBytes), 200);
  }
}
