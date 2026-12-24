import 'dart:async';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:flutter/material.dart';

import 'app_store.dart';
import 'debug_log.dart';
import 'break_it_screen.dart';
import 'demo_server.dart';
import 'secure_session_store.dart';
import 'shop_screen.dart';
import 'sign_in_screen.dart';
import 'subscriptions.dart';

/// Run with `--dart-define=ANYTHINK_PROJECT_ID=12345678` to use a real project.
const projectId = int.fromEnvironment('ANYTHINK_PROJECT_ID');

/// Prints every request and response, without secrets, to the console.
const logRequests = bool.fromEnvironment('ANYTHINK_LOG');

/// The project's API URL from Settings, such as https://api.uk01-lon.anythink.cloud.
const apiUrl = String.fromEnvironment(
  'ANYTHINK_API_URL',
  defaultValue: 'https://api.my.anythink.cloud',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (projectId == 0) {
    runApp(
      CoinShopApp(
        client: await DemoServer().signIn('demo-player'),
        store: DemoStore(),
        isDemo: true,
      ),
    );
    return;
  }
  final client = AnythinkClient(
    projectId: projectId,
    apiUrl: apiUrl,
    sessionStore: const SecureSessionStore(),
    httpClient: logRequests ? LoggingClient() : null,
  );
  await client.restoreSession();
  runApp(CoinShopApp(client: client, store: AppStore()));
}

class CoinShopApp extends StatelessWidget {
  const CoinShopApp({
    super.key,
    required this.client,
    required this.store,
    this.isDemo = false,
  });

  final AnythinkClient client;
  final SubscriptionStore store;
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFFB07A00);
    return MaterialApp(
      title: 'Coin shop',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: _Home(client: client, store: store, isDemo: isDemo),
    );
  }
}

class _Home extends StatefulWidget {
  const _Home({
    required this.client,
    required this.store,
    required this.isDemo,
  });

  final AnythinkClient client;
  final SubscriptionStore store;
  final bool isDemo;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  late final StreamSubscription<AuthEvent> _events;
  String? _notice;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _events = widget.client.auth.events.listen((event) {
      if (event == AuthEvent.refreshed) return;
      setState(
        () => _notice = event == AuthEvent.expired
            ? 'Your session ended. Please sign in again.'
            : null,
      );
    });
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.client.auth.isSignedIn) {
      return SignInScreen(
        auth: widget.client.auth,
        notice: widget.isDemo
            ? 'Demo: any email and password will work.'
            : _notice,
      );
    }
    final shop = ShopScreen(client: widget.client, store: widget.store);
    if (!widget.isDemo) return shop;
    return Scaffold(
      body: IndexedStack(index: _tab, children: [shop, const BreakItScreen()]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.storefront), label: 'Shop'),
          NavigationDestination(icon: Icon(Icons.bolt), label: 'Break it'),
        ],
      ),
    );
  }
}
