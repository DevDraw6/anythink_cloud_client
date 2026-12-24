import 'dart:convert';

import 'package:http/http.dart' as http;

/// Base class for every error this package throws.
///
/// It is sealed, so a `switch` can cover every case.
sealed class AnythinkException implements Exception {
  /// Creates an exception with a readable [message].
  const AnythinkException(this.message);

  /// What went wrong, in the server's words where it gave any.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The request never got a response: no connection, DNS failure or timeout.
///
/// The user is still signed in. It is safe to try again for reads. For writes,
/// the server may have acted on the request before the connection dropped.
final class AnythinkNetworkException extends AnythinkException {
  /// Creates a network exception, keeping the original [cause].
  const AnythinkNetworkException(super.message, {this.cause});

  /// The underlying error, such as a `ClientException` or `TimeoutException`.
  final Object? cause;
}

/// The server answered with an error status that has no class of its own.
final class AnythinkApiException extends AnythinkException {
  /// Creates an API exception.
  const AnythinkApiException(
    super.message, {
    required this.statusCode,
    this.traceId,
    this.errors = const {},
  });

  /// HTTP status code.
  final int statusCode;

  /// Anythink's trace id, when sent. Quote it when contacting support.
  final String? traceId;

  /// Validation messages by field name. Empty when there are none.
  final Map<String, List<String>> errors;
}

/// `401`: the credentials were wrong, or the session is over.
final class AnythinkUnauthorizedException extends AnythinkException {
  /// Creates an unauthorized exception.
  const AnythinkUnauthorizedException(super.message);

  /// Whether sign-in failed because the email address is not confirmed yet.
  bool get isEmailNotConfirmed =>
      message.toLowerCase().contains('not confirmed');
}

/// `403`: the user's role lacks a permission, or storage is over quota.
final class AnythinkForbiddenException extends AnythinkException {
  /// Creates a forbidden exception.
  const AnythinkForbiddenException(super.message);
}

/// `404`: no such record, or row-level security hides it from this user.
final class AnythinkNotFoundException extends AnythinkException {
  /// Creates a not-found exception.
  const AnythinkNotFoundException(super.message);
}

/// `429`: still rate limited after the automatic retries.
final class AnythinkRateLimitException extends AnythinkException {
  /// Creates a rate-limit exception.
  const AnythinkRateLimitException(super.message, {this.retryAfter});

  /// How long the server asked callers to wait.
  final Duration? retryAfter;
}

/// Reads the wait time from a `429` response.
Duration? retryAfterOf(http.Response response) {
  final body = _tryJson(response.body);
  final value =
      (body is Map ? body['retry_after'] : null) ??
      response.headers['retry-after'];
  final seconds = value is num ? value : num.tryParse('$value');
  return seconds == null
      ? null
      : Duration(milliseconds: (seconds * 1000).ceil());
}

/// Maps an error [response] to a typed exception.
///
/// Anythink sends plain text, problem JSON or an empty body depending on the
/// endpoint, so all three are handled.
AnythinkException exceptionFromResponse(http.Response response) {
  final status = response.statusCode;
  final body = _tryJson(response.body);
  var message = '';
  String? traceId;
  final errors = <String, List<String>>{};

  if (body is Map<String, Object?>) {
    message =
        '${body['message'] ?? body['detail'] ?? body['title'] ?? body['error'] ?? ''}';
    traceId = body['traceId'] as String?;
    if (body['errors'] case final Map<String, Object?> fields) {
      for (final MapEntry(:key, :value) in fields.entries) {
        errors[key] = value is List
            ? [for (final v in value) '$v']
            : ['$value'];
      }
    }
  } else if (body is String) {
    message = body;
  } else {
    message = response.body.trim();
  }
  if (message.isEmpty) message = 'Request failed with status $status';

  return switch (status) {
    401 => AnythinkUnauthorizedException(message),
    403 => AnythinkForbiddenException(message),
    404 => AnythinkNotFoundException(message),
    429 => AnythinkRateLimitException(
      message,
      retryAfter: retryAfterOf(response),
    ),
    _ => AnythinkApiException(
      message,
      statusCode: status,
      traceId: traceId,
      errors: errors,
    ),
  };
}

Object? _tryJson(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}
