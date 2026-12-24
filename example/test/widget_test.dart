import 'package:anythink_coin_shop/demo_server.dart';
import 'package:anythink_coin_shop/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<DemoServer> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1179, 2556)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final server = DemoServer();
    final client = (await tester.runAsync(() => server.signIn('ada')))!;
    await tester.pumpWidget(
      CoinShopApp(client: client, store: DemoStore(), isDemo: true),
    );
    await tester.pumpAndSettle();
    return server;
  }

  String balance(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('balance'))).data!;

  testWidgets('spend coins, then subscribe', (tester) async {
    await open(tester);
    expect(balance(tester), '100');
    await tester.tap(find.text('30 coins'));
    await tester.pumpAndSettle();
    expect(balance(tester), '70');
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    expect(find.text('Pro is active'), findsOneWidget);
    expect(balance(tester), '570');
  });

  testWidgets('trying again after a lost reply charges once', (tester) async {
    final server = await open(tester);
    server.loseNextReply = true;
    await tester.tap(find.text('30 coins'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(balance(tester), '70');
  });

  testWidgets('the Break it tab runs a scenario', (tester) async {
    await open(tester);
    await tester.tap(find.text('Break it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run').first);
    await tester.pumpAndSettle();
    expect(find.text('✓ The player is safe'), findsOneWidget);
  });
}
