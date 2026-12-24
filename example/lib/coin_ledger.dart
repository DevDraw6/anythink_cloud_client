import 'dart:math';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';

/// One change to a player's coins. Entries are never edited.
class CoinEntry {
  const CoinEntry({
    required this.operationId,
    required this.sequence,
    required this.amount,
    required this.balanceAfter,
    required this.reason,
  });

  factory CoinEntry.fromJson(Map<String, Object?> json) => CoinEntry(
    operationId: json['operation_id']! as String,
    sequence: (json['sequence']! as num).toInt(),
    amount: (json['amount']! as num).toInt(),
    balanceAfter: (json['balance_after']! as num).toInt(),
    reason: json['reason']! as String,
  );

  final String operationId;
  final int sequence;
  final int amount;
  final int balanceAfter;
  final String reason;
}

class NotEnoughCoins implements Exception {
  const NotEnoughCoins(this.balance);
  final int balance;
}

/// A coin balance that stays right when the network fails or two devices spend
/// at once.
///
/// Anythink's docs describe no multi-step transactions, so this relies on two
/// unique fields instead:
///
/// * `operation_id` names one tap. Retrying it finds the first result, so the
///   player is never charged twice.
/// * `entry_key` is the player plus the next sequence number. If two devices
///   spend together, both ask for the same number and the database lets only
///   one have it. The other reads the new balance and tries again.
///
/// This protects against accidents, not cheating. A modified app could still
/// give itself coins, so a real game must award them from a trusted server.
class CoinLedger {
  CoinLedger(AnythinkClient client, {required this.playerId})
    : _entries = client.typedCollection(
        'coin_entries',
        fromJson: CoinEntry.fromJson,
        fields: {'owner', 'operation_id', 'sequence'},
      );

  final String playerId;
  final AnythinkCollection<CoinEntry> _entries;

  Future<List<CoinEntry>> history({int limit = 50}) async =>
      (await _entries.list(
        where: {'owner': Filter.eq(playerId)},
        sortBy: 'sequence',
        descending: true,
        pageSize: limit,
      )).items;

  /// Adds [amount] coins, or spends them when it is negative.
  ///
  /// After an [AnythinkNetworkException] the result is unknown. Call this again
  /// with the same [operationId] to find out safely.
  Future<CoinEntry> record({
    required String operationId,
    required int amount,
    required String reason,
  }) async {
    for (var attempt = 1; ; attempt++) {
      final done = await _find(operationId);
      if (done != null) return done;

      final latest = (await history(limit: 1)).firstOrNull;
      final balance = latest?.balanceAfter ?? 0;
      if (balance + amount < 0) throw NotEnoughCoins(balance);
      final sequence = (latest?.sequence ?? 0) + 1;
      try {
        return await _entries.create({
          'owner': playerId,
          'entry_key': '$playerId:$sequence',
          'operation_id': operationId,
          'sequence': sequence,
          'amount': amount,
          'balance_after': balance + amount,
          'reason': reason,
        });
      } on AnythinkApiException catch (e) {
        // A 400 may mean another device took this sequence number. If nobody
        // did, it is a real problem, so report it.
        if (e.statusCode != 400 || attempt == 10) rethrow;
        final now = (await history(limit: 1)).firstOrNull;
        if ((now?.sequence ?? 0) < sequence) rethrow;
      }
    }
  }

  Future<CoinEntry?> _find(String operationId) async => (await _entries.list(
    where: {
      'owner': Filter.eq(playerId),
      'operation_id': Filter.eq(operationId),
    },
    pageSize: 1,
  )).items.firstOrNull;
}

/// A random id for one tap.
String newOperationId() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
