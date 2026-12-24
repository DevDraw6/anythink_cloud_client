import 'dart:async';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:flutter/foundation.dart';

import 'coin_ledger.dart';
import 'subscriptions.dart';

typedef ShopItem = ({String name, String detail, int price});

const shopItems = <ShopItem>[
  (name: 'Hint', detail: 'Reveal one letter', price: 30),
  (name: 'Skip a level', detail: 'Move on when you are stuck', price: 50),
];

/// State for the shop: coins, history and the Pro subscription.
class ShopController extends ChangeNotifier {
  ShopController(this._client, SubscriptionStore store) {
    _subscriptions = SubscriptionManager(
      _client,
      store,
      onVerified: (result) {
        lastVerification = result;
        unawaited(load());
      },
      onError: _fail,
    );
  }

  final AnythinkClient _client;
  late final SubscriptionManager _subscriptions;
  CoinLedger? _ledger;

  List<CoinEntry> history = const [];

  /// The most recent verification, shown so a tester can record it.
  AppleVerification? lastVerification;

  /// Anythink's subscription id from the entitlement.
  String? subscriptionId;
  bool isPro = false;
  bool isBusy = false;
  bool isReady = false;
  String? error;

  /// Runs the last action again. A payment keeps its operation id, so trying
  /// again can never charge twice.
  Future<void> Function()? retry;
  bool _disposed = false;

  int get balance => history.firstOrNull?.balanceAfter ?? 0;

  Future<void> load() => _run(load, () async {
    final ledger = await _openLedger();
    final access = await _client.payments.entitlement();
    if (access.hasAccess) await _giveMonthlyCoins(ledger);
    history = await ledger.history();
    isPro = access.hasAccess;
    subscriptionId = access.subscriptionId;
    isReady = true;
    _subscriptions.start();
  });

  Future<void> buy(ShopItem item) => _pay(item, newOperationId());

  Future<void> _pay(ShopItem item, String operationId) =>
      _run(() => _pay(item, operationId), () async {
        final ledger = await _openLedger();
        await ledger.record(
          operationId: operationId,
          amount: -item.price,
          reason: item.name,
        );
        history = await ledger.history();
      });

  Future<void> subscribe() => _run(subscribe, _subscriptions.buy);

  Future<void> restore() => _run(restore, _subscriptions.restore);

  Future<CoinLedger> _openLedger() async {
    if (_ledger case final ledger?) return ledger;
    final player = (await _client.auth.me()).gid;
    final ledger = CoinLedger(_client, playerId: player);
    // The fixed id means a player is welcomed once, on any number of devices.
    await ledger.record(
      operationId: 'welcome-$player',
      amount: 100,
      reason: 'Welcome gift',
    );
    return _ledger = ledger;
  }

  Future<void> _giveMonthlyCoins(CoinLedger ledger) {
    final now = DateTime.now().toUtc();
    return ledger.record(
      operationId: 'pro-${ledger.playerId}-${now.year}-${now.month}',
      amount: 500,
      reason: 'Pro monthly coins',
    );
  }

  Future<void> _run(
    Future<void> Function() again,
    Future<void> Function() action,
  ) async {
    isBusy = true;
    error = null;
    retry = null;
    _notify();
    try {
      await action();
    } on Exception catch (e) {
      error = describeError(e);
      retry = e is AnythinkNetworkException ? again : null;
    }
    isBusy = false;
    _notify();
  }

  void _fail(Object e) {
    error = describeError(e);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscriptions.stop());
    super.dispose();
  }
}

/// Turns an error into something worth showing to a player.
String describeError(Object error) => switch (error) {
  NotEnoughCoins(:final balance) =>
    'You have $balance coins, which is not enough for that.',
  AnythinkNetworkException() =>
    'The connection dropped. Try again; you will not be charged twice.',
  AnythinkUnauthorizedException(isEmailNotConfirmed: true) =>
    'Confirm your email address first. The link is in your inbox.',
  AnythinkForbiddenException() => 'Your account is not allowed to do that.',
  AnythinkRateLimitException() => 'Too many requests. Try again in a minute.',
  AnythinkException(:final message) => message,
  PurchaseException(:final message) => message,
  _ => 'Something went wrong. Please try again.',
};
