import 'dart:async';
import 'dart:convert';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

typedef Handler = FutureOr<http.Response> Function(http.Request request);

/// A stand-in for the API that follows its documented token rules: access
/// tokens last 30 minutes and refresh tokens work once.
class FakeAnythink {
  DateTime now = DateTime.utc(2026, 12, 18, 12);
  final store = MemorySessionStore();
  final requests = <http.Request>[];
  final waits = <Duration>[];
  final routes = <String, Handler>{};

  /// Runs before the refresh endpoint answers.
  FutureOr<http.Response?> Function()? beforeRefresh;

  int refreshCalls = 0;
  int _tokens = 0;
  final _access = <String, DateTime>{};
  final _refresh = <String>{};

  AnythinkClient client() => AnythinkClient(
    projectId: 42,
    sessionStore: store,
    httpClient: MockClient(_handle),
    clock: () => now,
    wait: (delay) async => waits.add(delay),
  );

  Future<AnythinkClient> signedIn() async {
    final result = client();
    await result.auth.signIn(email: 'ada@example.com', password: 'Passw0rd!');
    requests.clear();
    return result;
  }

  void revokeAccessTokens() => _access.clear();
  void revokeRefreshTokens() => _refresh.clear();

  List<http.Request> to(String path) =>
      requests.where((r) => r.url.path == '/org/42$path').toList();

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    final path = request.url.path.replaceFirst('/org/42', '');
    if (path == '/auth/v1/token') return _issue();
    if (path == '/auth/v1/logout') {
      _refresh.remove(_token(request));
      return http.Response('', 200);
    }
    if (path == '/auth/v1/refresh') {
      refreshCalls++;
      final early = await beforeRefresh?.call();
      if (early != null) return early;
      if (!_refresh.remove(_token(request))) {
        return http.Response('Invalid refresh token', 401);
      }
      return _issue();
    }
    final handler =
        routes['${request.method} $path'] ?? (_) => http.Response('', 404);
    if (path.startsWith('/auth/') || path == '/push/action-events') {
      return handler(request);
    }
    final bearer = request.headers['authorization']?.replaceFirst(
      'Bearer ',
      '',
    );
    final expiry = _access[bearer];
    if (expiry == null || !now.isBefore(expiry)) {
      return json({'title': 'Unauthorized', 'status': 401}, 401);
    }
    return handler(request);
  }

  String? _token(http.Request r) =>
      (jsonDecode(r.body) as Map<String, Object?>)['token'] as String?;

  http.Response _issue() {
    final n = ++_tokens;
    _access['access$n'] = now.add(const Duration(minutes: 30));
    _refresh.add('refresh$n');
    return json({
      'access_token': 'access$n',
      'refresh_token': 'refresh$n',
      'expires_in': 1800,
    });
  }
}

http.Response json(
  Object? body, [
  int status = 200,
  Map<String, String> headers = const {},
]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json', ...headers},
);

Map<String, Object?> page(
  List<Map<String, Object?>> items, {
  int number = 1,
  bool more = false,
}) => {
  'items': items,
  'page': number,
  'page_size': 25,
  'total_items': items.length,
  'has_next_page': more,
};
