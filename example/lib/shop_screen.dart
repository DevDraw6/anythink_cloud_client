import 'dart:async';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:flutter/material.dart';

import 'shop_controller.dart';
import 'subscriptions.dart';

class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key, required this.client, required this.store});

  final AnythinkClient client;
  final SubscriptionStore store;

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  late final _shop = ShopController(widget.client, widget.store);

  @override
  void initState() {
    super.initState();
    unawaited(_shop.load());
  }

  @override
  void dispose() {
    _shop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _shop,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Coin shop'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: widget.client.auth.signOut,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _shop.load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Balance(shop: _shop),
            if (_shop.error case final error?) ...[
              const SizedBox(height: 12),
              _ErrorCard(message: error, onRetry: _shop.retry),
            ],
            const _Heading('Spend coins'),
            for (final item in shopItems) _ItemTile(shop: _shop, item: item),
            const _Heading('Pro'),
            Card(
              child: ListTile(
                title: Text(_shop.isPro ? 'Pro is active' : 'Go Pro'),
                subtitle: const Text('500 coins every month'),
                trailing: _shop.isPro
                    ? const Icon(Icons.verified)
                    : FilledButton(
                        onPressed: _shop.isBusy || !_shop.isReady
                            ? null
                            : _shop.subscribe,
                        child: const Text('Subscribe'),
                      ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _shop.isBusy || !_shop.isReady
                    ? null
                    : _shop.restore,
                child: const Text('Restore purchases'),
              ),
            ),
            if (_shop.lastVerification case final result?)
              _VerificationCard(
                result: result,
                entitlementId: _shop.subscriptionId,
              ),
            const _Heading('History'),
            for (final entry in _shop.history)
              ListTile(
                dense: true,
                title: Text(entry.reason),
                subtitle: Text('Balance after: ${entry.balanceAfter}'),
                trailing: Text(
                  entry.amount > 0 ? '+${entry.amount}' : '${entry.amount}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Balance extends StatelessWidget {
  const _Balance({required this.shop});

  final ShopController shop;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(
              shop.isReady ? '${shop.balance}' : '–',
              key: const Key('balance'),
              style: Theme.of(context).textTheme.displayLarge?.copyWith(
                color: colors.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text('coins', style: TextStyle(color: colors.onPrimaryContainer)),
            const SizedBox(height: 12),
            SizedBox(
              height: 4,
              child: shop.isBusy ? const LinearProgressIndicator() : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.shop, required this.item});

  final ShopController shop;
  final ShopItem item;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      title: Text(item.name),
      subtitle: Text(item.detail),
      trailing: FilledButton.tonal(
        onPressed: shop.isBusy || !shop.isReady ? null : () => shop.buy(item),
        child: Text('${item.price} coins'),
      ),
    ),
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.errorContainer,
      child: ListTile(
        title: Text(message, style: TextStyle(color: colors.onErrorContainer)),
        trailing: onRetry == null
            ? null
            : TextButton(onPressed: onRetry, child: const Text('Try again')),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// Shows what Anythink returned, so a tester can record it.
class _VerificationCard extends StatelessWidget {
  const _VerificationCard({required this.result, required this.entitlementId});

  final AppleVerification result;
  final String? entitlementId;

  @override
  Widget build(BuildContext context) {
    final rows = {
      'Plan matched': '${result.matchedKnownPlan}',
      'Has access': '${result.hasAccess}',
      'Plan': result.planName ?? '–',
      'Product': result.productId ?? '–',
      'Status': result.status ?? '–',
      'Subscription id': result.subscriptionId ?? '–',
      'Entitlement id': entitlementId ?? '–',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Last verification',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (final MapEntry(:key, :value) in rows.entries)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: SelectableText('$key: $value'),
              ),
          ],
        ),
      ),
    );
  }
}
