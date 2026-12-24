// Internal: not exported from the package.
// ignore_for_file: public_member_api_docs

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'exceptions.dart';
import 'session.dart';

/// Why a session changed.
enum SessionChange { restored, signedIn, refreshed, signedOut, expired }

/// Sends requests, and owns the session and its refresh rules.
class Transport {
  Transport({
    required this.projectUrl,
    required this.httpClient,
    required this.store,
    required this.timeout,
    required this.maxRateLimitRetries,
    required this.maxRateLimitWait,
    required this.clock,
    required this.wait,
  });

  final Uri projectUrl;
  final http.Client httpClient;
  final SessionStore store;
  final Duration timeout;
  final int maxRateLimitRetries;
  final Duration maxRateLimitWait;
  final DateTime Function() clock;
  final Future<void> Function(Duration) wait;

  final changes = StreamController<SessionChange>.broadcast();

  /// Refresh this long before expiry, to allow for latency and clock drift.
  static const expiryMargin = Duration(seconds: 30);

  AnythinkSession? session;
  Future<AnythinkSession>? _refreshing;
  Future<void> _lastWrite = Future.value();

  /// Goes up whenever the user signs in or out, so that a slow refresh for an
  /// earlier session cannot bring that session back.
  int _epoch = 0;

  Future<void> restore() async {
    final epoch = _epoch;
    final text = await store.read();
    if (text == null || epoch != _epoch) return;
    try {
      session = AnythinkSession.decode(text);
    } on Object {
      await store.delete(); // Unreadable: treat as signed out.
      return;
    }
    changes.add(SessionChange.restored);
  }

  Future<void> startSession(AnythinkSession value) async {
    _epoch++;
    _refreshing = null;
    session = value;
    await _persist(value);
    changes.add(SessionChange.signedIn);
  }

  Future<void> endSession(SessionChange reason) async {
    _epoch++;
    _refreshing = null;
    session = null;
    await _persist(null);
    changes.add(reason);
  }

  /// Writes run one after another, so an older write can never land last.
  Future<void> _persist(AnythinkSession? value) {
    final previous = _lastWrite;
    Future<void> write() async {
      try {
        await previous;
      } on Object {
        // The caller of that write has already been told.
      }
      await (value == null ? store.delete() : store.write(value.encode()));
    }

    return _lastWrite = write();
  }

  /// Refreshes the tokens. Concurrent callers share one request, because a
  /// refresh token only works once.
  Future<AnythinkSession> refresh() {
    final running = _refreshing;
    if (running != null) return running;
    late final Future<AnythinkSession> future;
    future = _refresh().whenComplete(() {
      if (identical(_refreshing, future)) _refreshing = null;
    });
    return _refreshing = future;
  }

  Future<AnythinkSession> _refresh() async {
    final epoch = _epoch;
    final current = session;
    if (current == null) {
      throw const AnythinkUnauthorizedException('Not signed in');
    }
    final http.Response response;
    try {
      response = await _send(
        () => _jsonRequest('POST', '/auth/v1/refresh', const {}, {
          'token': current.refreshToken,
        }),
        token: null,
      );
      if (response.statusCode >= 400) throw exceptionFromResponse(response);
    } on AnythinkUnauthorizedException {
      // Only a clear "no" from the server ends the session. Being offline, a
      // 429 or a 5xx leaves the user signed in.
      if (epoch == _epoch) await endSession(SessionChange.expired);
      rethrow;
    }
    final next = AnythinkSession.fromTokenResponse(
      jsonDecode(response.body) as Map<String, Object?>,
      now: clock(),
    );
    if (epoch != _epoch) {
      throw const AnythinkUnauthorizedException('Signed out during refresh');
    }
    session = next;
    await _persist(next);
    changes.add(SessionChange.refreshed);
    return next;
  }

  Future<http.Response> request(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? body,
    bool authenticated = true,
  }) => send(
    () => _jsonRequest(method, path, query, body),
    authenticated: authenticated,
  );

  /// Sends the request from [build], which must create a new one each call,
  /// because a request cannot be sent twice.
  Future<http.Response> send(
    http.BaseRequest Function() build, {
    bool authenticated = true,
  }) async {
    if (!authenticated) return _checked(await _send(build, token: null));

    var active = session;
    if (active == null) {
      throw const AnythinkUnauthorizedException('Not signed in');
    }
    if (!clock().toUtc().isBefore(active.expiresAt.subtract(expiryMargin))) {
      active = await refresh();
    }
    final epoch = _epoch;
    var response = await _send(build, token: active.accessToken);
    if (response.statusCode == 401) {
      // Never replay one user's request with another user's token.
      if (epoch != _epoch) throw exceptionFromResponse(response);
      // Another request may have refreshed while this one was in flight.
      final latest = session;
      final fresh = latest != null && latest.accessToken != active.accessToken
          ? latest
          : await refresh();
      response = await _send(build, token: fresh.accessToken);
    }
    return _checked(response);
  }

  http.Response _checked(http.Response response) => response.statusCode >= 400
      ? throw exceptionFromResponse(response)
      : response;

  Future<http.Response> _send(
    http.BaseRequest Function() build, {
    required String? token,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final request = build();
      if (token != null) request.headers['authorization'] = 'Bearer $token';
      final http.Response response;
      try {
        response = await httpClient
            .send(request)
            .then(http.Response.fromStream)
            .timeout(timeout);
      } on TimeoutException catch (e) {
        throw AnythinkNetworkException('The request timed out', cause: e);
      } on Exception catch (e) {
        throw AnythinkNetworkException('Could not reach Anythink', cause: e);
      }
      // A 429 is refused before it is processed, so writes are safe to repeat.
      if (response.statusCode != 429 || attempt >= maxRateLimitRetries) {
        return response;
      }
      final delay = retryAfterOf(response) ?? Duration(seconds: 1 << attempt);
      if (delay > maxRateLimitWait) return response;
      await wait(delay);
    }
  }

  http.Request _jsonRequest(
    String method,
    String path,
    Map<String, String> query,
    Object? body,
  ) {
    final request = http.Request(method, url(path, query));
    request.headers['accept'] = 'application/json';
    if (body != null) {
      request.headers['content-type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    return request;
  }

  Uri url(String path, [Map<String, String> query = const {}]) {
    final uri = Uri.parse('$projectUrl$path');
    return query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  Future<void> close() async {
    httpClient.close();
    await changes.close();
  }
}

/// Decodes a JSON object body.
Map<String, Object?> jsonObject(http.Response response) =>
    jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;

/// Decodes a JSON array of objects.
List<Map<String, Object?>> jsonObjects(http.Response response) =>
    (jsonDecode(utf8.decode(response.bodyBytes)) as List<Object?>).cast();

/// Reads an optional timestamp.
DateTime? dateOf(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
