import 'dart:convert';

/// The token pair for a signed-in user.
final class AnythinkSession {
  /// Creates a session.
  const AnythinkSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  /// Reads a token response. [now] is used to work out [expiresAt].
  factory AnythinkSession.fromTokenResponse(
    Map<String, Object?> json, {
    required DateTime now,
  }) => AnythinkSession(
    accessToken: json['access_token']! as String,
    refreshToken: json['refresh_token']! as String,
    expiresAt: now.toUtc().add(
      Duration(seconds: (json['expires_in']! as num).toInt()),
    ),
  );

  /// Reads a session written by [encode].
  factory AnythinkSession.decode(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    return AnythinkSession(
      accessToken: json['access_token']! as String,
      refreshToken: json['refresh_token']! as String,
      expiresAt: DateTime.parse(json['expires_at']! as String),
    );
  }

  /// Sent as the bearer token. Anythink documents a 30 minute lifetime.
  final String accessToken;

  /// Single use: every refresh returns a new one and revokes this one.
  final String refreshToken;

  /// When [accessToken] expires, in UTC, by this device's clock.
  final DateTime expiresAt;

  /// Text to store. Read it back with [AnythinkSession.decode].
  String encode() => jsonEncode({
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.toIso8601String(),
  });

  /// Leaves the tokens out, so a session is safe to log.
  @override
  String toString() => 'AnythinkSession(expiresAt: $expiresAt)';
}

/// Where the session is kept between app launches.
///
/// Back this with the Keychain or encrypted storage in a real app. The README
/// has an adapter for `flutter_secure_storage`.
abstract interface class SessionStore {
  /// Returns the saved session text, or null.
  Future<String?> read();

  /// Saves [value], replacing what was there.
  Future<void> write(String value);

  /// Removes the saved session.
  Future<void> delete();
}

/// Keeps the session in memory only, so users sign in again after a restart.
final class MemorySessionStore implements SessionStore {
  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async => _value = value;

  @override
  Future<void> delete() async => _value = null;
}
