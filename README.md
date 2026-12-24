# anythink_cloud_client

A Dart and Flutter client for the [Anythink](https://anythink.cloud) backend.

> **Unofficial.** This is a community package, not made or endorsed by
> Anythink. It is also unrelated to `anythink_sdk` on pub.dev, which is an
> advertising SDK.

```dart
final anythink = AnythinkClient(
  projectId: 12345678, // the number after /org/ in the dashboard address
  sessionStore: const SecureSessionStore(), // see "Storing the session"
);
await anythink.restoreSession();

await anythink.auth.signIn(email: email, password: password);

final orders = anythink.collection('orders', fields: {'status', 'total'});
final page = await orders.list(
  where: {'status': Filter.eq('paid'), 'total': Filter.gte(10) & Filter.lt(100)},
  sortBy: 'total',
  descending: true,
);
```

## What it covers

| Area | Methods |
| --- | --- |
| Accounts | register, confirm email, sign in, reset and change password |
| Native sign-in | Apple, Google and LinkedIn ID tokens |
| Records | list, stream every page, get, create, update, delete, bulk |
| Files | upload, list, temporary links, delete |
| Payments | plans, entitlement, App Store verify and restore |
| Push | register a device, report button taps |

Not covered yet: search, browser-based social sign-in, Stripe checkout, groups
and workflows. Use `auth.session` to call those endpoints yourself.

## How sessions behave

Anythink's refresh tokens work once, so careless refreshing signs people out.
This client follows these rules, and each one has a test:

- Requests that need a refresh at the same moment share a single one.
- Tokens are refreshed just before they expire, and after a `401` the request is
  repeated once.
- Losing the connection, a `429` or a server error during a refresh **keeps the
  user signed in**. Only a `401` from the refresh endpoint ends the session.
- Signing out during a refresh stays signed out.
- A request started by one user is never repeated with the next user's token.

One case cannot be solved in the client. If the server uses up a refresh token
but its reply is lost, the next refresh is rejected and the user signs in again.

## Storing the session

Without a `sessionStore`, the session lives in memory. This adapter uses
[flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage):

```dart
class SecureSessionStore implements SessionStore {
  const SecureSessionStore();

  static const _storage = FlutterSecureStorage();
  static const _key = 'anythink_session';

  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
  @override
  Future<void> delete() => _storage.delete(key: _key);
}
```

## Filters

Anythink ignores a filter on a field it does not know, so a typo returns every
record. Pass `fields` to `collection` and the client throws instead.

Your own models work too:

```dart
final orders = anythink.typedCollection('orders', fromJson: Order.fromJson);
await for (final order in orders.all(where: {'status': Filter.eq('paid')})) {
  // Pages load as you go.
}
```

## App Store subscriptions

`in_app_purchase` provides the signed transaction that Anythink verifies. Pass
the user's `gid` when buying, and finish the transaction only after it is
verified, so an interrupted purchase is delivered again:

```dart
final user = await anythink.auth.me();
await InAppPurchase.instance.buyNonConsumable(
  purchaseParam: PurchaseParam(
    productDetails: product,
    applicationUserName: user.gid,
  ),
);

// Later, in your purchaseStream listener:
await anythink.payments.verifyApplePurchase(
  purchase.verificationData.serverVerificationData,
);
await InAppPurchase.instance.completePurchase(purchase);

final access = await anythink.payments.entitlement();
if (access.hasAccess) showProFeatures();
```

If `matchedKnownPlan` is false in the verify result, the product is not linked to
a plan, so do not unlock anything.

## Errors

Every error is an `AnythinkException`. The class is sealed, so a `switch` can
cover all of them:

```dart
final message = switch (error) {
  AnythinkNetworkException() => 'You are offline.',
  AnythinkUnauthorizedException(isEmailNotConfirmed: true) => 'Check your inbox.',
  AnythinkUnauthorizedException() => 'Please sign in again.',
  AnythinkForbiddenException() => 'You are not allowed to do that.',
  AnythinkNotFoundException() => 'That no longer exists.',
  AnythinkRateLimitException() => 'Too many requests. Try again soon.',
  AnythinkApiException(:final message) => message,
};
```

Rate-limited requests wait as long as the server asks and retry, up to twice.

## Example app

[`example`](example) is a coin shop for a game, with a verified App Store
subscription. It starts as a demo, so no project is needed:

```bash
cd example
flutter run
```

Its **Break it** tab acts out lost connections, double spending and interrupted
purchases, using the app's real payment code.

To use a real project, create the data with the
[Anythink CLI](https://github.com/anythink-cloud/anythink-cli):

```bash
anythink entities create coin_entries --rls
anythink fields add coin_entries owner --type varchar --required --indexed
anythink fields add coin_entries entry_key --type varchar --required --unique
anythink fields add coin_entries operation_id --type varchar --required --unique
anythink fields add coin_entries sequence --type integer --required
anythink fields add coin_entries amount --type integer --required
anythink fields add coin_entries balance_after --type integer --required
anythink fields add coin_entries reason --type varchar --required
```

Then give your default role read and create on `coin_entries`, and nothing
else, so saved entries can't be edited or deleted. Add
`anythink_subscription_plans:read`, and run:

```bash
flutter run --dart-define=ANYTHINK_PROJECT_ID=12345678
```

## Development

```bash
dart test
```

The tests use a fake server that follows the documented token rules.
`tool/live_check.dart` runs the same features against a real project.
