import 'dart:math';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:anythink_coin_shop/break_it.dart';
import 'package:anythink_coin_shop/coin_ledger.dart';
import 'package:anythink_coin_shop/demo_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final scenario in scenarios) {
    test('scenario: ${scenario.title}', () async {
      final steps = <String>[];
      final server = DemoServer(latency: Duration.zero);
      expect(await scenario.run(server, steps.add), isTrue, reason: '$steps');
    });
  }

  test('a double tap charges once', () async {
    final server = DemoServer(latency: Duration.zero);
    final ledger = CoinLedger(await server.signIn('ada'), playerId: 'ada');
    await ledger.record(operationId: 'start', amount: 100, reason: 'Start');
    await Future.wait([
      for (var i = 0; i < 2; i++)
        ledger.record(operationId: 'tap', amount: -30, reason: 'Hint'),
    ]);
    expect((await ledger.history()).first.balanceAfter, 70);
  });

  test('three phones on a bad network never lose or invent coins', () async {
    final random = Random(7);
    final server = DemoServer(latency: Duration.zero);
    final phones = [
      for (var i = 0; i < 3; i++)
        CoinLedger(await server.signIn('ada'), playerId: 'ada'),
    ];
    final accepted = <String>{};
    final refused = <String>{};

    Future<void> tap(CoinLedger phone, String id, int amount) async {
      while (true) {
        if (random.nextInt(3) == 0) server.loseNextReply = true;
        try {
          await phone.record(operationId: id, amount: amount, reason: 'Test');
          accepted.add(id);
          return;
        } on NotEnoughCoins {
          refused.add(id);
          return;
        } on AnythinkNetworkException {
          // The player tries the same tap again.
        }
      }
    }

    for (var round = 0; round < 100; round++) {
      await Future.wait([
        for (final (i, phone) in phones.indexed)
          tap(phone, 'r$round-p$i', random.nextInt(101) - 55),
      ]);
    }

    var balance = 0;
    for (final (i, entry) in server.entries.indexed) {
      balance += entry['amount']! as int;
      expect(entry['sequence'], i + 1);
      expect(entry['balance_after'], balance);
      expect(balance, greaterThanOrEqualTo(0));
    }
    expect(server.entries.map((e) => e['operation_id']).toSet(), accepted);
    expect(accepted.length + refused.length, 300);
    expect(refused, isNotEmpty);
  });
}
