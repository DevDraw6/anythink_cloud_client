import 'transport.dart';

/// Creates the push API. Internal.
AnythinkPush createPush(Transport transport) => AnythinkPush._(transport);

/// Registers devices for push and reports taps on notification buttons.
final class AnythinkPush {
  AnythinkPush._(this._transport);

  final Transport _transport;

  /// Registers this device's FCM token for the signed-in user.
  ///
  /// Call it after sign-in and whenever the token changes.
  Future<void> registerDevice({
    required String fcmToken,
    required String platform,
    String? appVersion,
  }) => _transport.request(
    'POST',
    '/push/devices',
    body: {
      'provider': 'fcm',
      'token': fcmToken,
      'metadata': {'platform': platform, 'app_version': ?appVersion},
    },
  );

  /// Reports that the user tapped a notification button.
  ///
  /// [notificationId] is `data['notification_id']` from the push. It is the
  /// credential, so this works from a background handler with no session.
  Future<void> reportAction({
    required String notificationId,
    required String category,
    required String actionId,
    required DateTime receivedAt,
    required DateTime respondedAt,
    Map<String, String>? data,
  }) => _transport.request(
    'POST',
    '/push/action-events',
    authenticated: false,
    body: {
      'notification_id': notificationId,
      'category': category,
      'action_id': actionId,
      'received_at': receivedAt.toUtc().toIso8601String(),
      'responded_at': respondedAt.toUtc().toIso8601String(),
      'data': ?data,
    },
  );
}
