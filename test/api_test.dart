import 'dart:convert';
import 'dart:typed_data';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'fake_anythink.dart';

void main() {
  late FakeAnythink api;
  late AnythinkClient client;

  setUp(() async {
    api = FakeAnythink();
    client = await api.signedIn();
  });

  Object? bodyOf(http.Request request) => jsonDecode(request.body);

  group('list', () {
    test('sends filters, sorting and paging as documented', () async {
      api.routes['GET /entities/orders/items'] = (_) => json(page([]));
      await client
          .collection('orders')
          .list(
            where: {
              'status': Filter.isIn(['paid', 'shipped']),
              'total': Filter.gte(6) & Filter.lt(30),
              'placed_at': Filter.gt(DateTime.utc(2026, 1, 2)),
            },
            select: ['reference', 'customer.name'],
            sortBy: 'total',
            descending: true,
            page: 2,
            pageSize: 50,
          );
      expect(api.requests.single.url.queryParameters, {
        'status': 'IN:paid,shipped',
        'total': 'GTE:6,LT:30',
        'placed_at': 'GT:2026-01-02T00:00:00.000Z',
        'fields': 'reference,customer.name',
        'sortBy': 'total',
        'sortDirection': 'desc',
        'page': '2',
        'pageSize': '50',
      });
      expect(
        api.requests.single.headers['authorization'],
        startsWith('Bearer '),
      );
    });

    test('reads non-ASCII text correctly', () async {
      api.routes['GET /entities/orders/items'] = (_) => json(
        page([
          {'id': 1, 'name': 'Ọbáfẹ́mi'},
        ]),
      );
      final result = await client.collection('orders').list();
      expect(result.items.single['name'], 'Ọbáfẹ́mi');
    });

    test('catches a misspelt field when the fields are known', () {
      final orders = client.collection('orders', fields: {'status'});
      expect(
        () => orders.list(where: {'staus': Filter.eq('paid')}),
        throwsArgumentError,
      );
      expect(api.requests, isEmpty);
    });

    test('all() loads every page, and only as needed', () async {
      api.routes['GET /entities/orders/items'] = (request) {
        final n = int.parse(request.url.queryParameters['page']!);
        return json(
          page(
            [
              {'id': n * 2 - 1},
              {'id': n * 2},
            ],
            number: n,
            more: n < 3,
          ),
        );
      };
      final orders = client.typedCollection(
        'orders',
        fromJson: (json) => json['id']! as int,
      );
      expect(await orders.all().toList(), [1, 2, 3, 4, 5, 6]);
      api.requests.clear();
      expect(await orders.all().take(2).toList(), [1, 2]);
      expect(api.requests, hasLength(1));
    });
  });

  group('writes', () {
    test('create returns the record from the response body', () async {
      api.routes['POST /entities/orders/items'] = (_) =>
          json({'id': 7, 'total': 5}, 201);
      expect(
        await client.collection('orders').create({'total': 5}),
        containsPair('id', 7),
      );
    });

    test('create follows the Location header when there is no body', () async {
      api.routes['POST /entities/orders/items'] = (_) => http.Response(
        '',
        201,
        headers: {'location': '/org/42/entities/orders/items/7'},
      );
      api.routes['GET /entities/orders/items/7'] = (_) => json({'id': 7});
      expect(await client.collection('orders').create({'total': 5}), {'id': 7});
    });

    test('update, delete and deleteMany use the right calls', () async {
      api.routes['PUT /entities/orders/items/7'] = (_) =>
          http.Response('', 204);
      api.routes['DELETE /entities/orders/items/7'] = (_) =>
          http.Response('', 204);
      api.routes['POST /entities/orders/items/delete-many'] = (_) =>
          http.Response('', 204);
      final orders = client.collection('orders');
      await orders.update(7, {'total': 9});
      await orders.delete(7);
      await orders.deleteMany([1, 2]);
      expect(bodyOf(api.requests.first), {'total': 9});
      expect(bodyOf(api.requests.last), [1, 2]);
    });
  });

  group('rate limits', () {
    test('waits as long as the server asks, then retries', () async {
      var calls = 0;
      api.routes['GET /entities/orders/items'] = (_) => ++calls == 1
          ? json({'error': 'Rate limit exceeded', 'retry_after': 3}, 429)
          : json(page([]));
      await client.collection('orders').list();
      expect(api.waits, [const Duration(seconds: 3)]);
    });

    test('gives up at once when the wait is too long', () async {
      api.routes['GET /entities/orders/items'] = (_) => json({
        'error': 'Rate limit exceeded',
        'message': 'Slow down',
        'retry_after': 60,
      }, 429);
      await expectLater(
        client.collection('orders').list(),
        throwsA(
          isA<AnythinkRateLimitException>().having(
            (e) => e.retryAfter,
            'retryAfter',
            const Duration(seconds: 60),
          ),
        ),
      );
      expect(api.waits, isEmpty);
    });

    test('stops after the maximum number of retries', () async {
      api.routes['GET /entities/orders/items'] = (_) =>
          json({'retry_after': 1}, 429);
      await expectLater(
        client.collection('orders').list(),
        throwsA(isA<AnythinkRateLimitException>()),
      );
      expect(api.requests, hasLength(3));
    });
  });

  group('errors', () {
    Future<AnythinkException> errorFor(http.Response response) async {
      api.routes['GET /entities/orders/items/1'] = (_) => response;
      try {
        await client.collection('orders').get(1);
      } on AnythinkException catch (e) {
        return e;
      }
      fail('Expected an exception');
    }

    test('handles an empty body', () async {
      expect(
        await errorFor(http.Response('', 403)),
        isA<AnythinkForbiddenException>(),
      );
    });

    test('handles plain text', () async {
      const text = 'Record is locked - no changes can be made';
      final error = await errorFor(http.Response(text, 400));
      expect(error, isA<AnythinkApiException>());
      expect(error.message, text);
    });

    test('handles validation and trace details', () async {
      final error =
          await errorFor(
                json({
                  'title': 'Validation failed',
                  'traceId': 'abc',
                  'errors': {
                    'password': ['Too short'],
                  },
                }, 400),
              )
              as AnythinkApiException;
      expect(error.traceId, 'abc');
      expect(error.errors['password'], ['Too short']);
    });

    test('says when the email is not confirmed', () {
      expect(
        const AnythinkUnauthorizedException(
          'User email address is not confirmed',
        ).isEmailNotConfirmed,
        isTrue,
      );
    });
  });

  test('native sign-in sends the identity token', () async {
    api.routes['POST /auth/v1/native/apple'] = (_) =>
        json({'access_token': 'a', 'refresh_token': 'r', 'expires_in': 1800});
    await client.auth.signInWithIdToken(
      provider: NativeProvider.apple,
      identityToken: 'jwt',
      userIdentifier: 'sub',
      givenName: 'Ada',
    );
    expect(bodyOf(api.requests.single), {
      'identity_token': 'jwt',
      'user_identifier': 'sub',
      'given_name': 'Ada',
    });
    expect(client.auth.session!.accessToken, 'a');
  });

  test('upload sends one file part, and again after a refresh', () async {
    api.routes['POST /files'] = (request) {
      expect(
        latin1.decode(request.bodyBytes),
        contains('name="file"; filename="a.txt"'),
      );
      return json({'id': 3, 'original_file_name': 'a.txt'}, 201);
    };
    api.revokeAccessTokens();
    final file = await client.files.upload(
      bytes: Uint8List.fromList([1, 2, 3]),
      filename: 'a.txt',
      isPublic: true,
    );
    expect(file.id, 3);
    expect(api.to('/files'), hasLength(2));
    expect(api.requests.last.url.queryParameters['isPublic'], 'true');
  });

  test('temporaryUrl returns the signed link', () async {
    api.routes['GET /files/3/url'] = (_) =>
        json({'url': 'https://cdn.example.com/x?sig=1'});
    expect(
      await client.files.temporaryUrl(3),
      Uri.parse('https://cdn.example.com/x?sig=1'),
    );
  });

  test('payments: verify, then read the entitlement', () async {
    const base = '/integrations/anythinkpay/subscriptions';
    api.routes['POST $base/apple/verify'] = (_) => json({
      'has_access': true,
      'matched_known_plan': false,
      'subscription_id': 'sub-1',
      'product_id': 'pro.monthly',
    });
    api.routes['GET $base/me/entitlement'] = (_) => json({
      'has_access': true,
      'status': 'active',
      'is_trial': false,
      'expires_at': '2027-01-18T12:00:00Z',
    });
    final result = await client.payments.verifyApplePurchase('a.b.c');
    expect(bodyOf(api.requests.single), {'signed_transaction': 'a.b.c'});
    expect(result.matchedKnownPlan, isFalse);
    expect(result.subscriptionId, 'sub-1');
    final access = await client.payments.entitlement();
    expect(access.hasAccess, isTrue);
    expect(access.expiresAt, DateTime.utc(2027, 1, 18, 12));
  });

  test('push: actions are reported without a session', () async {
    api.routes['POST /push/action-events'] = (_) => http.Response('', 202);
    await api.client().push.reportAction(
      notificationId: 'signed',
      category: 'order_update',
      actionId: 'snooze',
      receivedAt: DateTime.utc(2026),
      respondedAt: DateTime.utc(2026),
    );
    expect(api.requests.single.headers, isNot(contains('authorization')));
  });

  group('Filter', () {
    test('rejects values Anythink would misread', () {
      expect(() => Filter.eq('GT:5'), throwsArgumentError);
      expect(() => Filter.eq('!draft'), throwsArgumentError);
      expect(() => Filter.eq('null:'), throwsArgumentError);
      expect(() => Filter.isIn(['a,b']), throwsArgumentError);
      expect(() => Filter.isIn([]), throwsArgumentError);
      expect(() => Filter.isIn(['a']) & Filter.notEq('b'), throwsArgumentError);
    });

    test('leaves ordinary values alone', () {
      expect(Filter.eq('Note: call back').toQueryValue(), 'Note: call back');
      expect(Filter.eq(true).toQueryValue(), 'true');
      expect(Filter.isEmpty().toQueryValue(), 'NULL:');
    });
  });
}
