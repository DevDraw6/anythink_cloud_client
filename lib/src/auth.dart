import 'session.dart';
import 'transport.dart';

/// Creates the auth API. Internal.
AnythinkAuth createAuth(Transport transport) => AnythinkAuth._(transport);

/// What just happened to the session.
enum AuthEvent {
  /// A saved session was loaded when the app started.
  restored,

  /// The user signed in.
  signedIn,

  /// The tokens were replaced. The user is the same.
  refreshed,

  /// The user signed out.
  signedOut,

  /// The server rejected the refresh token, so the user must sign in again.
  expired,
}

/// Providers with a native sign-in endpoint.
enum NativeProvider {
  /// Sign in with Apple.
  apple,

  /// Google sign-in.
  google,

  /// LinkedIn OpenID Connect.
  linkedin,
}

/// The signed-in user's own account.
final class AnythinkUser {
  /// Creates a user.
  const AnythinkUser({
    required this.id,
    required this.gid,
    required this.email,
    this.firstName = '',
    this.lastName = '',
    this.roleName,
  });

  /// Reads a `/users/me` response.
  factory AnythinkUser.fromJson(Map<String, Object?> json) => AnythinkUser(
    id: (json['id']! as num).toInt(),
    gid: json['gid']! as String,
    email: json['email']! as String,
    firstName: json['first_name'] as String? ?? '',
    lastName: json['last_name'] as String? ?? '',
    roleName: json['role_name'] as String?,
  );

  /// Numeric id, unique within the project.
  final int id;

  /// Account GUID. Pass this as the App Store `appAccountToken`.
  final String gid;

  /// Email address.
  final String email;

  /// First name.
  final String firstName;

  /// Last name.
  final String lastName;

  /// Name of the user's role in the project.
  final String? roleName;
}

/// Sign-up, sign-in and account methods.
final class AnythinkAuth {
  AnythinkAuth._(this._transport);

  final Transport _transport;

  /// Whether there is a session on this device.
  ///
  /// This stays true offline, and when the access token has expired but can
  /// still be refreshed.
  bool get isSignedIn => _transport.session != null;

  /// The current session, for calling endpoints this package does not cover.
  AnythinkSession? get session => _transport.session;

  /// Session changes, from now on.
  Stream<AuthEvent> get events => _transport.changes.stream.map(
    (change) => switch (change) {
      SessionChange.restored => AuthEvent.restored,
      SessionChange.signedIn => AuthEvent.signedIn,
      SessionChange.refreshed => AuthEvent.refreshed,
      SessionChange.signedOut => AuthEvent.signedOut,
      SessionChange.expired => AuthEvent.expired,
    },
  );

  /// Creates an account. This does not sign the user in, and the project may
  /// ask them to confirm their email first.
  Future<void> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    String? referralCode,
  }) => _post('/auth/v1/register', {
    'first_name': firstName,
    'last_name': lastName,
    'email': email,
    'password': password,
    'referral_code': ?referralCode,
  });

  /// Confirms an email address with the [token] from the confirmation email.
  Future<void> confirmEmail({required String email, required String token}) =>
      _post('/auth/v1/confirm-email', {'email': email, 'token': token});

  /// Sends the confirmation email again. Succeeds even for unknown addresses.
  Future<void> resendConfirmation(String email) =>
      _post('/auth/v1/resend-confirm-email', null, {'email': email});

  /// Signs in with an email address and password.
  Future<void> signIn({required String email, required String password}) =>
      _startSession('/auth/v1/token', {'email': email, 'password': password});

  /// Signs in with the token from a native Apple, Google or LinkedIn sign-in.
  ///
  /// [userIdentifier] must equal the token's `sub` claim. Apple only gives the
  /// user's name the first time, so pass it on when you get it.
  Future<void> signInWithIdToken({
    required NativeProvider provider,
    required String identityToken,
    required String userIdentifier,
    String? givenName,
    String? familyName,
  }) => _startSession('/auth/v1/native/${provider.name}', {
    'identity_token': identityToken,
    'user_identifier': userIdentifier,
    'given_name': ?givenName,
    'family_name': ?familyName,
  });

  /// Refreshes the tokens now. Requests already do this when it is needed.
  Future<void> refresh() async => _transport.refresh();

  /// Signs out on this device, then revokes the refresh token.
  ///
  /// This works offline. The server call is best effort, so a token that could
  /// not be revoked stays valid on the server until it expires.
  Future<void> signOut() async {
    final token = _transport.session?.refreshToken;
    await _transport.endSession(SessionChange.signedOut);
    if (token == null) return;
    try {
      await _post('/auth/v1/logout', {'token': token});
    } on Exception {
      // Already signed out on this device.
    }
  }

  /// Emails a password reset code. Succeeds even for unknown addresses.
  Future<void> sendPasswordReset(String email) =>
      _post('/auth/v1/send-password-reset', null, {'email': email});

  /// Sets a new password with the [token] from the reset email.
  Future<void> confirmPasswordReset({
    required String email,
    required String token,
    required String password,
  }) => _post('/auth/v1/confirm-password-reset', {
    'email': email,
    'token': token,
    'password': password,
  });

  /// Changes the signed-in user's password.
  Future<void> changePassword({
    required String current,
    required String next,
  }) => _transport.request(
    'PUT',
    '/users/me/password',
    body: {'current_password': current, 'new_password': next},
  );

  /// Loads the signed-in user.
  Future<AnythinkUser> me() async => AnythinkUser.fromJson(
    jsonObject(await _transport.request('GET', '/users/me')),
  );

  Future<void> _startSession(String path, Map<String, Object?> body) async {
    final response = await _transport.request(
      'POST',
      path,
      body: body,
      authenticated: false,
    );
    await _transport.startSession(
      AnythinkSession.fromTokenResponse(
        jsonObject(response),
        now: _transport.clock(),
      ),
    );
  }

  Future<void> _post(
    String path,
    Object? body, [
    Map<String, String> query = const {},
  ]) => _transport.request(
    'POST',
    path,
    body: body,
    query: query,
    authenticated: false,
  );
}
