// Checks this package against a real Anythink project and writes a report.
//
//   ANYTHINK_PROJECT_ID=… ANYTHINK_API_URL=https://api.uk01-lon.anythink.cloud \
//   ANYTHINK_EMAIL=… ANYTHINK_PASSWORD=… dart run tool/live_check.dart
//
// Use a test user with the least-privilege player role, never an
// administrator. It leaves one 0-coin entry behind, because saved entries
// cannot be deleted. Every request and response is written to
// live_check_report.md, with tokens and passwords removed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:http/http.dart' as http;

final _results = <String>[];
final _log = StringBuffer();
var _failures = 0;

Future<void> main() async {
  final env = Platform.environment;
  final projectId = int.tryParse(env['ANYTHINK_PROJECT_ID'] ?? '');
  final email = env['ANYTHINK_EMAIL'];
  final password = env['ANYTHINK_PASSWORD'];
  final apiUrl = (env['ANYTHINK_API_URL'] ?? 'https://api.my.anythink.cloud')
      .replaceFirst(RegExp(r'/+$'), '');
  if (projectId == null || email == null || password == null) {
    stderr.writeln(
      'Set ANYTHINK_PROJECT_ID, ANYTHINK_API_URL, ANYTHINK_EMAIL and '
      'ANYTHINK_PASSWORD.',
    );
    exit(64);
  }

  final recorder = _Recorder(http.Client());
  final client = AnythinkClient(
    projectId: projectId,
    apiUrl: apiUrl,
    httpClient: recorder,
  );
  final base = '$apiUrl/org/$projectId';
  final entries = client.collection(
    'coin_entries',
    fields: {'owner', 'operation_id', 'sequence'},
  );
  final run = 'live-check-${DateTime.now().microsecondsSinceEpoch}';
  final entry = {
    'owner': run,
    'entry_key': '$run:1',
    'operation_id': run,
    'sequence': 1,
    'amount': 0,
    'balance_after': 0,
    'reason': 'Live check',
  };
  int? id;
  String? usedRefreshToken;

  // Raw call with the player's own token, for endpoints the SDK lacks.
  Future<http.Response> raw(String method, String url, [Object? body]) {
    final request = http.Request(method, Uri.parse(url))
      ..headers['authorization'] = 'Bearer ${client.auth.session!.accessToken}'
      ..headers['accept'] = 'application/json';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    return recorder.send(request).then(http.Response.fromStream);
  }

  Future<void> refused(
    String name,
    String method,
    String path, [
    Object? body,
  ]) => _check(name, () async {
    final response = await raw(method, '$base$path', body);
    _expect(
      response.statusCode == 401 || response.statusCode == 403,
      'expected 401 or 403, got ${response.statusCode}',
    );
  });

  _section('Should work');
  await _check(
    'sign in',
    () => client.auth.signIn(email: email, password: password),
  );
  if (!client.auth.isSignedIn) return _finish(apiUrl, projectId);
  await _check('load the signed-in user', () async {
    final me = await client.auth.me();
    _note('role: ${me.roleName}');
  });
  await _check('create a coin entry', () async {
    id = (await entries.create(entry))['id']! as int;
  });
  if (id case final id?) {
    await _check('read it back', () async {
      _expect((await entries.get(id))['owner'] == run, 'wrong record');
    });
    await _check('filter by text', () async {
      final found = await entries.list(where: {'owner': Filter.eq(run)});
      _expect(found.totalItems == 1, 'expected 1, got ${found.totalItems}');
    });
    await _check('filter a range', () async {
      final found = await entries.list(
        where: {'id': Filter.gte(id) & Filter.lte(id)},
      );
      _expect(found.totalItems == 1, 'expected 1, got ${found.totalItems}');
    });
  }
  await _check('refresh, then use the new tokens', () async {
    final before = usedRefreshToken = client.auth.session!.refreshToken;
    await client.auth.refresh();
    _expect(
      client.auth.session!.refreshToken != before,
      'the refresh token did not change',
    );
    await entries.list(pageSize: 1);
  });
  await _check('list subscription plans', () async {
    _note('plans: ${(await client.payments.plans()).length}');
  });
  await _check('read the entitlement', () async {
    _note('has access: ${(await client.payments.entitlement()).hasAccess}');
  });

  _section('Should be refused for a player');
  if (id case final id?) {
    await _check('a duplicate entry is refused with a 400', () async {
      try {
        await entries.create(entry);
      } on AnythinkApiException catch (e) {
        return _expect(e.statusCode == 400, 'got ${e.statusCode}');
      }
      throw StateError('the duplicate was accepted');
    });
    await _check('editing an entry is refused, and it is unchanged', () async {
      try {
        await entries.update(id, {'amount': 999});
      } on AnythinkForbiddenException {
        // Expected.
      }
      final saved = await entries.get(id);
      _expect(saved['amount'] == 0, 'amount is now ${saved['amount']}');
    });
    await _check('deleting an entry is refused, and it remains', () async {
      try {
        await entries.delete(id);
      } on AnythinkForbiddenException {
        // Expected.
      }
      await entries.get(id);
    });
  }
  await refused('reading secrets', 'GET', '/secrets');
  await refused('listing entities', 'GET', '/entities');
  await refused('creating an entity', 'POST', '/entities', {
    'name': 'live_check_probe',
  });
  await refused('listing workflows', 'GET', '/workflows');
  await _check('uploading a file is refused', () async {
    try {
      await client.files.upload(
        bytes: Uint8List.fromList(utf8.encode('hello')),
        filename: 'live-check.txt',
      );
    } on AnythinkForbiddenException {
      return;
    }
    throw StateError('the upload was accepted');
  });

  _section('API address');
  await _check('the shared default address reaches this project', () async {
    final response = await raw(
      'GET',
      'https://api.my.anythink.cloud/org/$projectId/users/me',
    );
    _expect(response.statusCode == 200, 'got ${response.statusCode}');
  });

  _section('Refresh tokens');
  if (usedRefreshToken case final token?) {
    // Run last, because some servers end every session when an old refresh
    // token is reused.
    await _check('an already-used refresh token is rejected', () async {
      final response = await raw('POST', '$base/auth/v1/refresh', {
        'token': token,
      });
      _expect(response.statusCode == 401, 'got ${response.statusCode}');
    });
  }

  await _check('sign out', client.auth.signOut);
  await client.close();
  await _finish(apiUrl, projectId);
}

Future<void> _finish(String apiUrl, int projectId) async {
  final report = StringBuffer()
    ..writeln('# Anythink live check')
    ..writeln()
    ..writeln('- Run: ${DateTime.now().toUtc().toIso8601String()}')
    ..writeln('- Project: $projectId')
    ..writeln('- API URL: $apiUrl')
    ..writeln()
    ..writeln('## Results')
    ..writeln()
    ..writeAll(_results, '\n')
    ..writeln()
    ..writeln()
    ..writeln('## Requests and responses')
    ..writeln()
    ..writeln('Tokens, passwords and signed transactions are removed.')
    ..writeln()
    ..write(_log);
  await File('live_check_report.md').writeAsString('$report');
  stdout.writeln(
    _failures == 0 ? '\nAll good.' : '\n$_failures check(s) did not pass.',
  );
  stdout.writeln('Report written to live_check_report.md');
  exitCode = _failures == 0 ? 0 : 1;
}

void _section(String name) {
  stdout.writeln('\n$name');
  _results.add('\n### $name\n');
}

Future<void> _check(String name, Future<void> Function() body) async {
  _log.writeln('### $name\n');
  try {
    await body();
    stdout.writeln('ok    $name');
    _results.add('- ✅ $name');
  } on Object catch (e) {
    _failures++;
    stdout.writeln('FAIL  $name\n      $e');
    _results.add('- ❌ $name: `${_redact('$e')}`');
  }
}

void _note(String text) {
  stdout.writeln('      $text');
  _log.writeln('Note: $text\n');
}

void _expect(bool condition, String problem) {
  if (!condition) throw StateError(problem);
}

final _secret = RegExp(
  r'"(access_token|refresh_token|token|password|signed_transaction)"\s*:\s*"[^"]*"',
);

String _redact(String text) =>
    text.replaceAllMapped(_secret, (m) => '"${m[1]}":"[removed]"');

/// Records each request and response for the report.
class _Recorder extends http.BaseClient {
  _Recorder(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final sent = request is http.Request
        ? _redact(request.body)
        : '(${request.runtimeType})';
    final response = await _inner.send(request);
    final bytes = await response.stream.toBytes();
    var body = _redact(utf8.decode(bytes, allowMalformed: true));
    if (body.length > 600) body = '${body.substring(0, 600)}…';
    _log
      ..writeln(
        '`${request.method} ${request.url.path}`'
        '${request.url.hasQuery ? '?${request.url.query}' : ''}',
      )
      ..writeln()
      ..writeln('- Sent: `${sent.isEmpty ? '(no body)' : sent}`')
      ..writeln('- Status: ${response.statusCode}')
      ..writeln('- Received: `${body.isEmpty ? '(empty)' : body}`')
      ..writeln();
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      headers: response.headers,
      request: response.request,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}
