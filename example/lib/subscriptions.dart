import 'dart:async';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';

/// A purchase handed over by the store, waiting to be finished.
class StoreTransaction {
  const StoreTransaction({required this.signed, required this.handle});

  /// The signed transaction that Anythink verifies.
  final String signed;

  /// The store's own object.
  final Object handle;
}

/// The parts of a store this app needs. The App Store and the demo store both
/// implement it, so the demo runs the same purchase code as the real app.
abstract interface class SubscriptionStore {
  /// New purchases, and any from earlier that were never finished.
  Stream<StoreTransaction> get transactions;

  /// Opens the payment sheet.
  Future<void> buy({required String productId, required String accountId});

  /// Asks the store to deliver past purchases again.
  Future<void> restore({required String accountId});

  /// Tells the store the purchase has been delivered.
  Future<void> finish(StoreTransaction transaction);
}

class PurchaseException implements Exception {
  const PurchaseException(this.message);
  final String message;
}

/// Sells the subscription and has the server verify each purchase.
class SubscriptionManager {
  SubscriptionManager(
    this._client,
    this._store, {
    required this.onVerified,
    required this.onError,
  });

  final AnythinkClient _client;
  final SubscriptionStore _store;
  final void Function(AppleVerification result) onVerified;
  final void Function(Object error) onError;
  StreamSubscription<void>? _listener;

  /// Starts handling purchases. Call it only while a player is signed in,
  /// because verifying links the purchase to them.
  void start() => _listener ??= _store.transactions
      .asyncMap(_deliver)
      .listen(null, onError: onError);

  Future<void> stop() async {
    await _listener?.cancel();
    _listener = null;
  }

  /// Restores past purchases. Each one is verified again; Anythink should
  /// return the same subscription id rather than create a second one.
  Future<void> restore() async {
    final user = await _client.auth.me();
    await _store.restore(accountId: user.gid);
  }

  Future<void> buy() async {
    final plans = await _client.payments.plans();
    final productId = plans
        .where((plan) => plan.isActive && plan.appleProductId != null)
        .firstOrNull
        ?.appleProductId;
    if (productId == null) {
      throw const PurchaseException('No plan has an App Store product yet.');
    }
    final user = await _client.auth.me();
    await _store.buy(productId: productId, accountId: user.gid);
  }

  /// The order matters. The purchase is finished only after the server has
  /// verified it. If the app closes or goes offline first, the store delivers
  /// it again next time, so a player who paid always gets what they paid for.
  Future<void> _deliver(StoreTransaction transaction) async {
    final AppleVerification result;
    try {
      result = await _client.payments.verifyApplePurchase(transaction.signed);
    } on Exception catch (e) {
      onError(e);
      return;
    }
    if (!result.matchedKnownPlan) {
      // Left unfinished on purpose: once the product is linked to a plan in
      // the dashboard, the store delivers it again and it is verified then.
      onError(
        const PurchaseException('This product is not linked to a plan yet.'),
      );
      return;
    }
    await _store.finish(transaction);
    onVerified(result);
  }
}
