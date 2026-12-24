import 'dart:async';
import 'dart:convert';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'subscriptions.dart';

/// An in-memory stand-in for Anythink, so the example runs without a project.
///
/// It enforces unique fields like the real database, and can fail on request.
class DemoServer {
  DemoServer({this.latency = const Duration(milliseconds: 150)});

  final Duration latency;

  /// Refuses every connection.
  bool isOffline = false;

  /// Saves the next record, then drops the connection before replying.
  bool loseNextReply = false;

  final entries = <Map<String, Object?>>[];
  final _subscribers = <String>{};
  final verified = <String>[];

  /// A client signed in as [player].
  Future<AnythinkClient> signIn(String player) async {
    final client = newClient();
    await client.auth.signIn(email: player, password: 'demo');
    return client;
  }

  AnythinkClient newClient() =>
      AnythinkClient(projectId: 1, httpClient: MockClient(_handle));

  Future<http.Response> _handle(http.Request request) async {
    await Future<void>.delayed(latency);
    if (isOffline) throw http.ClientException('Demo: offline');
    final path = request.url.path.replaceFirst('/org/1', '');
    final body = request.body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(request.body) as Map<String, Object?>;
    final player = request.headers['authorization']?.replaceFirst(
      'Bearer ',
      '',
    );
    const pay = '/integrations/anythinkpay';

    switch ((request.method, path)) {
      case ('POST', '/auth/v1/token'):
        return _tokens('${body['email']}');
      case ('POST', '/auth/v1/refresh'):
        return _tokens('${body['token']}');
      case ('POST', '/auth/v1/logout'):
        return http.Response('', 200);
      case ('GET', '/users/me'):
        return _json({'id': 1, 'gid': player, 'email': player});
      case ('GET', '/entities/coin_entries/items'):
        return _list(request.url.queryParameters);
      case ('POST', '/entities/coin_entries/items'):
        for (final field in const ['entry_key', 'operation_id']) {
          if (entries.any((entry) => entry[field] == body[field])) {
            return http.Response('Duplicate value for $field', 400);
          }
        }
        final entry = {...body, 'id': entries.length + 1};
        entries.add(entry);
        if (loseNextReply) {
          loseNextReply = false;
          throw http.ClientException('Demo: the reply was lost');
        }
        return _json(entry, 201);
      case ('GET', '$pay/subscription-plans'):
        return _json([
          {
            'id': 1,
            'plan_name': 'Pro',
            'is_active': true,
            'apple_product_id': 'demo.pro.monthly',
          },
        ]);
      case ('GET', '$pay/subscriptions/me/entitlement'):
        final active = _subscribers.contains(player);
        return _json({
          'has_access': active,
          'subscription_id': active ? 'demo-sub-$player' : null,
          'status': active ? 'active' : null,
          'is_trial': false,
        });
      case ('POST', '$pay/subscriptions/apple/verify'):
        verified.add('${body['signed_transaction']}');
        _subscribers.add(player!);
        return _json({
          'has_access': true,
          'matched_known_plan': true,
          'subscription_id': 'demo-sub-$player',
          'plan_name': 'Pro',
          'product_id': 'demo.pro.monthly',
          'status': 'active',
        });
    }
    return http.Response('', 404);
  }

  http.Response _list(Map<String, String> query) {
    final found = entries
        .where(
          (entry) => const ['owner', 'operation_id'].every(
            (field) => query[field] == null || query[field] == entry[field],
          ),
        )
        .toList()
        .reversed
        .toList();
    final size = int.parse(query['pageSize']!);
    return _json({
      'items': found.take(size).toList(),
      'page': 1,
      'page_size': size,
      'total_items': found.length,
      'has_next_page': found.length > size,
    });
  }

  http.Response _tokens(String player) => _json({
    'access_token': player,
    'refresh_token': player,
    'expires_in': 1800,
  });

  http.Response _json(Object? body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);
}

/// A stand-in for the App Store. Like the real one, it delivers a purchase
/// again each time the app opens until the app finishes it.
class DemoStore implements SubscriptionStore {
  final unfinished = <StoreTransaction>[];
  final _new = StreamController<StoreTransaction>.broadcast();
  int _count = 0;

  @override
  Stream<StoreTransaction> get transactions => Stream.multi((listener) {
    unfinished.toList().forEach(listener.add);
    final subscription = _new.stream.listen(listener.add);
    listener.onCancel = subscription.cancel;
  });

  @override
  Future<void> buy({
    required String productId,
    required String accountId,
  }) async {
    final transaction = StoreTransaction(
      signed: 'demo-transaction-$accountId-${++_count}',
      handle: _count,
    );
    unfinished.add(transaction);
    _new.add(transaction);
  }

  final _finished = <StoreTransaction>[];

  @override
  Future<void> restore({required String accountId}) async =>
      _finished.forEach(_new.add);

  @override
  Future<void> finish(StoreTransaction transaction) async {
    if (unfinished.remove(transaction)) _finished.add(transaction);
  }
}
