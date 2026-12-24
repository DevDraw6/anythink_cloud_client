import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Prints each Anythink request and response, with tokens, passwords and
/// signed transactions removed, so a test run can be recorded.
class LoggingClient extends http.BaseClient {
  final _inner = http.Client();

  static final _secret = RegExp(
    r'"(access_token|refresh_token|token|password|signed_transaction)"'
    r'\s*:\s*"[^"]*"',
  );

  static String _redact(String text) =>
      text.replaceAllMapped(_secret, (m) => '"${m[1]}":"[removed]"');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final sent = request is http.Request ? _redact(request.body) : '';
    final response = await _inner.send(request);
    final bytes = await response.stream.toBytes();
    final received = _redact(utf8.decode(bytes, allowMalformed: true));
    debugPrint(
      '[anythink] ${request.method} ${request.url.path} '
      '-> ${response.statusCode}\n'
      '[anythink]   sent: ${sent.isEmpty ? '(none)' : sent}\n'
      '[anythink]   received: ${received.isEmpty ? '(empty)' : received}',
      wrapWidth: 1024,
    );
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      headers: response.headers,
      request: response.request,
    );
  }

  @override
  void close() => _inner.close();
}
