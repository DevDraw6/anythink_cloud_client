import 'dart:io';

import 'package:in_app_purchase/in_app_purchase.dart';

import 'subscriptions.dart';

/// The real App Store, through StoreKit 2.
class AppStore implements SubscriptionStore {
  final _store = InAppPurchase.instance;

  @override
  Stream<StoreTransaction> get transactions async* {
    if (!Platform.isIOS) return;
    await for (final purchases in _store.purchaseStream) {
      for (final purchase in purchases) {
        switch (purchase.status) {
          case PurchaseStatus.purchased || PurchaseStatus.restored:
            yield StoreTransaction(
              // With StoreKit 2 this is the signed transaction (JWS).
              signed: purchase.verificationData.serverVerificationData,
              handle: purchase,
            );
          case PurchaseStatus.canceled || PurchaseStatus.error:
            if (purchase.pendingCompletePurchase) {
              await _store.completePurchase(purchase);
            }
          case PurchaseStatus.pending:
            break;
        }
      }
    }
  }

  @override
  Future<void> buy({
    required String productId,
    required String accountId,
  }) async {
    if (!Platform.isIOS) {
      throw const PurchaseException(
        'Anythink sells through Stripe checkout on Android.',
      );
    }
    final found = await _store.queryProductDetails({productId});
    if (found.productDetails.isEmpty) {
      throw const PurchaseException('The App Store could not find this plan.');
    }
    await _store.buyNonConsumable(
      purchaseParam: PurchaseParam(
        productDetails: found.productDetails.first,
        // Becomes appAccountToken, which ties the purchase to this player.
        applicationUserName: accountId,
      ),
    );
  }

  @override
  Future<void> restore({required String accountId}) async {
    if (!Platform.isIOS) return;
    await _store.restorePurchases(applicationUserName: accountId);
  }

  @override
  Future<void> finish(StoreTransaction transaction) async {
    final purchase = transaction.handle as PurchaseDetails;
    if (purchase.pendingCompletePurchase) {
      await _store.completePurchase(purchase);
    }
  }
}
