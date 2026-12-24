import 'transport.dart';

/// Creates the payments API. Internal.
AnythinkPayments createPayments(Transport transport) =>
    AnythinkPayments._(transport);

/// A subscription plan set up in the dashboard.
final class SubscriptionPlan {
  /// Creates a plan.
  const SubscriptionPlan({
    required this.id,
    required this.name,
    required this.isActive,
    this.description = '',
    this.billingInterval,
    this.appleProductId,
  });

  /// Reads a plan response.
  factory SubscriptionPlan.fromJson(Map<String, Object?> json) =>
      SubscriptionPlan(
        id: (json['id']! as num).toInt(),
        name: json['plan_name'] as String? ?? json['name'] as String? ?? '',
        isActive: json['is_active'] as bool? ?? false,
        description: json['description'] as String? ?? '',
        billingInterval: json['billing_interval'] as String?,
        appleProductId: json['apple_product_id'] as String?,
      );

  /// Plan id.
  final int id;

  /// Display name.
  final String name;

  /// Whether it can be bought.
  final bool isActive;

  /// Description for the paywall.
  final String description;

  /// Billing interval, as the API names it.
  final String? billingInterval;

  /// App Store product id. Load the price to display from the App Store.
  final String? appleProductId;
}

/// Whether the user has paid access, and why.
final class Entitlement {
  /// Creates an entitlement.
  const Entitlement({
    required this.hasAccess,
    this.subscriptionId,
    this.status,
    this.provider,
    this.productId,
    this.expiresAt,
    this.isTrial = false,
    this.trialDaysRemaining,
  });

  /// Reads an entitlement response.
  factory Entitlement.fromJson(Map<String, Object?> json) => Entitlement(
    hasAccess: json['has_access'] as bool? ?? false,
    subscriptionId: json['subscription_id'] as String?,
    status: json['status'] as String?,
    provider: json['provider'] as String?,
    productId: json['product_id'] as String?,
    expiresAt: dateOf(json['expires_at']),
    isTrial: json['is_trial'] as bool? ?? false,
    trialDaysRemaining: (json['trial_days_remaining'] as num?)?.toInt(),
  );

  /// The field to gate features on. Do not work it out from [status].
  final bool hasAccess;

  /// Anythink's id for the subscription, when there is one.
  final String? subscriptionId;

  /// Status text. Null when there is no subscription and no trial.
  final String? status;

  /// Who bills the user, such as `apple`.
  final String? provider;

  /// Product or subscription name.
  final String? productId;

  /// End of the current period or trial.
  final DateTime? expiresAt;

  /// Whether this is the app's own free trial.
  final bool isTrial;

  /// Days left in that trial.
  final int? trialDaysRemaining;
}

/// Result of verifying an App Store purchase.
final class AppleVerification {
  /// Creates a verification result.
  const AppleVerification({
    required this.hasAccess,
    required this.matchedKnownPlan,
    this.subscriptionId,
    this.planName,
    this.productId,
    this.status,
    this.expiresAt,
  });

  /// Reads a verify response.
  factory AppleVerification.fromJson(Map<String, Object?> json) =>
      AppleVerification(
        hasAccess: json['has_access'] as bool? ?? false,
        matchedKnownPlan: json['matched_known_plan'] as bool? ?? false,
        subscriptionId: json['subscription_id'] as String?,
        planName: json['plan_name'] as String?,
        productId: json['product_id'] as String?,
        status: json['status'] as String?,
        expiresAt: dateOf(json['expires_at']),
      );

  /// Whether the purchase gives access now.
  final bool hasAccess;

  /// False when no plan has this App Store product id. Do not unlock features
  /// then, even if [hasAccess] is true.
  final bool matchedKnownPlan;

  /// Anythink's id for the subscription. Verifying the same purchase again
  /// returns the same id.
  final String? subscriptionId;

  /// Name of the matched plan.
  final String? planName;

  /// App Store product id.
  final String? productId;

  /// Subscription status.
  final String? status;

  /// End of the paid period.
  final DateTime? expiresAt;
}

/// Subscription plans, access checks and App Store verification.
final class AnythinkPayments {
  AnythinkPayments._(this._transport);

  static const _base = '/integrations/anythinkpay';

  final Transport _transport;

  /// Lists the subscription plans.
  Future<List<SubscriptionPlan>> plans() async => jsonObjects(
    await _transport.request('GET', '$_base/subscription-plans'),
  ).map(SubscriptionPlan.fromJson).toList();

  /// Checks the signed-in user's access.
  Future<Entitlement> entitlement() async => Entitlement.fromJson(
    jsonObject(
      await _transport.request('GET', '$_base/subscriptions/me/entitlement'),
    ),
  );

  /// Verifies an App Store purchase and links it to the signed-in user.
  ///
  /// [signedTransaction] is the StoreKit 2 JWS. With `in_app_purchase` that is
  /// `purchase.verificationData.serverVerificationData`. Verifying twice is
  /// safe, so finish the transaction only after this succeeds.
  Future<AppleVerification> verifyApplePurchase(String signedTransaction) =>
      _verify({'signed_transaction': signedTransaction});

  /// Restores a purchase from its original transaction id. The project needs
  /// its App Store Connect key saved for this.
  Future<AppleVerification> restoreApplePurchase(
    String originalTransactionId,
  ) => _verify({'original_transaction_id': originalTransactionId});

  Future<AppleVerification> _verify(Map<String, Object?> body) async =>
      AppleVerification.fromJson(
        jsonObject(
          await _transport.request(
            'POST',
            '$_base/subscriptions/apple/verify',
            body: body,
          ),
        ),
      );
}
