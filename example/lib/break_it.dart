import 'dart:async';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';

import 'coin_ledger.dart';
import 'demo_server.dart';
import 'subscriptions.dart';

/// A failure to act out. It runs the app's real ledger, purchase and SDK code
/// against the demo server, and reports each step as it happens.
class Scenario {
  const Scenario({
    required this.title,
    required this.question,
    required this.run,
  });

  final String title;
  final String question;

  /// Adds a line for each step. Returns whether the player was treated fairly.
  final Future<bool> Function(DemoServer server, void Function(String) log) run;
}

final scenarios = [
  Scenario(
    title: 'Lose the connection while paying',
    question:
        'The server takes 30 coins, but its reply never arrives. '
        'Does trying again charge twice?',
    run: (server, log) async {
      final (:ledger, client: _) = await _newPlayer(server, coins: 100);
      log('Player has 100 coins and buys a hint for 30.');
      final tap = newOperationId();
      Future<CoinEntry> pay() =>
          ledger.record(operationId: tap, amount: -30, reason: 'Hint');

      server.loseNextReply = true;
      try {
        await pay();
      } on AnythinkNetworkException {
        log('Connection lost. The app cannot tell if the payment worked.');
      }
      final result = await pay();
      log('Player tries again. The app finds the first payment and reuses it.');
      final history = await ledger.history();
      final charges = history.where((entry) => entry.amount < 0).length;
      log('Charged $charges time. Balance: ${result.balanceAfter}.');
      return charges == 1 && history.first.balanceAfter == 70;
    },
  ),
  Scenario(
    title: 'Spend the same coins on two phones',
    question:
        'The player has 50 coins and taps a 50-coin item on both phones '
        'at the same moment. Do they get both?',
    run: (server, log) async {
      final (:ledger, client: _) = await _newPlayer(server, coins: 50);
      final otherPhone = CoinLedger(
        await server.signIn(ledger.playerId),
        playerId: ledger.playerId,
      );
      Future<bool> buy(String phone, CoinLedger ledger) async {
        try {
          await ledger.record(
            operationId: newOperationId(),
            amount: -50,
            reason: 'Skip a level',
          );
          log('$phone: bought it.');
          return true;
        } on NotEnoughCoins catch (e) {
          log('$phone: refused, ${e.balance} coins left.');
          return false;
        }
      }

      log('Both phones see 50 coins and buy.');
      final bought = await Future.wait([
        buy('Phone A', ledger),
        buy('Phone B', otherPhone),
      ]);
      final balance = (await ledger.history()).first.balanceAfter;
      log('Final balance: $balance.');
      return bought.where((ok) => ok).length == 1 && balance == 0;
    },
  ),
  Scenario(
    title: 'Close the app before a purchase is verified',
    question:
        'Apple has taken the money, but the app dies before the server '
        'hears about it. Does the player lose their subscription?',
    run: (server, log) async {
      final (:client, ledger: _) = await _newPlayer(server);
      final store = DemoStore();

      Future<bool> openApp(Future<void> Function(SubscriptionManager) use) {
        final outcome = Completer<bool>();
        final manager = SubscriptionManager(
          client,
          store,
          onVerified: (_) => outcome.complete(true),
          onError: (_) => outcome.complete(false),
        )..start();
        return use(
          manager,
        ).then((_) => outcome.future).whenComplete(manager.stop);
      }

      await openApp((manager) async {
        await manager.buy();
        server.isOffline = true;
        log('Apple takes the payment. Then the connection drops.');
      });
      server.isOffline = false;
      log(
        'The app did not finish the purchase, so Apple keeps '
        '${store.unfinished.length} waiting.',
      );
      log('Player opens the app the next day.');
      await openApp((_) async {});
      final access = await client.payments.entitlement();
      log(
        'Apple delivers it again and the server verifies it. '
        'Pro is ${access.hasAccess ? 'on' : 'off'}.',
      );
      return access.hasAccess && store.unfinished.isEmpty;
    },
  ),
];

Future<({AnythinkClient client, CoinLedger ledger})> _newPlayer(
  DemoServer server, {
  int coins = 0,
}) async {
  final player = 'test-${newOperationId()}';
  final client = await server.signIn(player);
  final ledger = CoinLedger(client, playerId: player);
  if (coins > 0) {
    await ledger.record(
      operationId: newOperationId(),
      amount: coins,
      reason: 'Starting coins',
    );
  }
  return (client: client, ledger: ledger);
}
