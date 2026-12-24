import 'package:anythink_cloud_client/anythink_cloud_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the session in the Keychain on iOS and encrypted storage on Android.
class SecureSessionStore implements SessionStore {
  const SecureSessionStore();

  static const _storage = FlutterSecureStorage();
  static const _key = 'anythink_session';

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}
