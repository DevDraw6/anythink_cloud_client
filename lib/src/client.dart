import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';

import 'auth.dart';
import 'data.dart';
import 'files.dart';
import 'payments.dart';
import 'push.dart';
import 'session.dart';
import 'transport.dart';

/// Connects an app to one Anythink project.
///
/// ```dart
/// final anythink = AnythinkClient(projectId: 12345678, sessionStore: store);
/// await anythink.restoreSession();
/// await anythink.auth.signIn(email: email, password: password);
/// final orders = await anythink.collection('orders').list();
/// ```
///
/// Make one per project and keep it for the life of the app. It deliberately
/// has no API key option, because keys must never ship inside an app.
final class AnythinkClient {
  /// Creates a client for the project with [projectId], the number after
  /// `/org/` in the dashboard address.
  AnythinkClient({
    required int projectId,
    SessionStore? sessionStore,
    http.Client? httpClient,
    String apiUrl = 'https://api.my.anythink.cloud',
    Duration timeout = const Duration(seconds: 30),
    int maxRateLimitRetries = 2,
    Duration maxRateLimitWait = const Duration(seconds: 10),
    @visibleForTesting DateTime Function() clock = DateTime.now,
    @visibleForTesting
    Future<void> Function(Duration) wait = Future<void>.delayed,
  }) : _transport = Transport(
         projectUrl: Uri.parse(
           '${apiUrl.replaceFirst(RegExp(r'/+$'), '')}/org/$projectId',
         ),
         httpClient: httpClient ?? http.Client(),
         store: sessionStore ?? MemorySessionStore(),
         timeout: timeout,
         maxRateLimitRetries: maxRateLimitRetries,
         maxRateLimitWait: maxRateLimitWait,
         clock: clock,
         wait: wait,
       );

  final Transport _transport;

  /// Sign-up, sign-in and account methods.
  late final AnythinkAuth auth = createAuth(_transport);

  /// File storage.
  late final AnythinkFiles files = createFiles(_transport);

  /// Subscriptions and access checks.
  late final AnythinkPayments payments = createPayments(_transport);

  /// Push notifications.
  late final AnythinkPush push = createPush(_transport);

  /// Loads the saved session. Await this once, before showing the first screen.
  ///
  /// It makes no network call, so it also works offline.
  Future<void> restoreSession() => _transport.restore();

  /// Records of [entity] as JSON maps.
  ///
  /// Pass [fields] to catch misspelt filter names, which Anythink ignores.
  AnythinkCollection<Map<String, Object?>> collection(
    String entity, {
    Set<String>? fields,
  }) => createCollection(_transport, entity, (json) => json, fields);

  /// Records of [entity] as [T], built with [fromJson].
  AnythinkCollection<T> typedCollection<T>(
    String entity, {
    required T Function(Map<String, Object?>) fromJson,
    Set<String>? fields,
  }) => createCollection(_transport, entity, fromJson, fields);

  /// Closes the HTTP client and the event stream.
  Future<void> close() => _transport.close();
}
