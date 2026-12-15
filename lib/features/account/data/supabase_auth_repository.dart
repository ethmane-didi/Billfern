import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart' show generateNonce;
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import '../domain/auth_models.dart';
import 'apple_credentials.dart';
import 'auth_repository.dart';

/// Supabase Auth: Sign in with Apple and email one-time codes.
///
/// Sessions are persisted by [SecureSessionStorage] (iOS Keychain / Android
/// Keystore), never in plain preferences. Tokens, emails and server
/// messages are never logged.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client, {this._apple}) {
    _subscription = _client.auth.onAuthStateChange.listen(
      _onAuthState,
      onError: (_) {},
    );
  }

  final supa.SupabaseClient _client;

  /// `null` where Apple's native sign-in isn't available.
  final AppleCredentials? _apple;
  final _changes = StreamController<AuthChange>.broadcast();
  StreamSubscription<supa.AuthState>? _subscription;
  bool _signingOut = false;

  /// Edge Function that deletes the caller's account.
  static const String deleteAccountFunction = 'delete-account';
  static const String deleteConfirmation = 'DELETE MY ACCOUNT';

  @override
  bool get isConfigured => true;

  @override
  AccountUser? get currentUser => _toUser(_client.auth.currentUser);

  @override
  Stream<AuthChange> get changes => _changes.stream;

  void _onAuthState(supa.AuthState state) {
    switch (state.event) {
      case supa.AuthChangeEvent.signedIn:
      case supa.AuthChangeEvent.tokenRefreshed:
      case supa.AuthChangeEvent.userUpdated:
        final user = _toUser(state.session?.user);
        if (user != null) _changes.add(AuthChange(user));
      case supa.AuthChangeEvent.signedOut:
        _changes.add(AuthChange(null, sessionExpired: !_signingOut));
      default:
        break;
    }
  }

  static AccountUser? _toUser(supa.User? user) {
    if (user == null) return null;
    return AccountUser(
      id: user.id,
      email: user.email ?? '',
      usesApple: _appleIdOf(user) != null,
    );
  }

  /// Apple's stable identifier for this person, if they sign in with Apple.
  static String? _appleIdOf(supa.User? user) {
    for (final identity in user?.identities ?? const <supa.UserIdentity>[]) {
      if (identity.provider == 'apple') {
        return identity.identityData?['sub'] as String?;
      }
    }
    return null;
  }

  @override
  Future<void> requestEmailCode(
    String email, {
    required bool createAccount,
  }) async {
    if (!isPlausibleEmail(email)) {
      throw const AuthFailure(AuthFailureKind.invalidEmail);
    }
    await _guard(
      () => _client.auth.signInWithOtp(
        email: email.trim(),
        shouldCreateUser: createAccount,
      ),
    );
  }

  @override
  Future<AccountUser> verifyEmailCode(String email, String code) async {
    if (!isPlausibleCode(code)) {
      throw const AuthFailure(AuthFailureKind.invalidCode);
    }
    final response = await _guard(
      () => _client.auth.verifyOTP(
        email: email.trim(),
        token: code.trim(),
        type: supa.OtpType.email,
      ),
    );
    final user = _toUser(response.user ?? response.session?.user);
    if (user == null) throw const AuthFailure(AuthFailureKind.invalidCode);
    return user;
  }

  @override
  bool get supportsAppleSignIn => _apple != null;

  @override
  Future<AppleSignIn?> signInWithApple() async {
    final apple = _apple;
    if (apple == null) throw const AuthFailure(AuthFailureKind.notConfigured);

    // Apple signs the hash into its token and Supabase compares it with the
    // raw value, so a stolen token can't be replayed.
    final nonce = generateNonce();
    final hashedNonce = _sha256(nonce);
    final credential = await apple.request(hashedNonce: hashedNonce);
    if (credential == null) return null;
    final token = credential.identityToken;
    if (token == null || _nonceIn(token) != hashedNonce) {
      throw const AuthFailure(AuthFailureKind.appleFailed);
    }

    final response = await _guardApple(
      () => _client.auth.signInWithIdToken(
        provider: supa.OAuthProvider.apple,
        idToken: token,
        nonce: nonce,
      ),
    );
    final user = _toUser(response.user);
    if (user == null) throw const AuthFailure(AuthFailureKind.appleFailed);
    final hasName = response.user?.userMetadata?['display_name'] != null;
    return AppleSignIn(user, newName: hasName ? null : credential.name);
  }

  static String _sha256(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  /// The nonce in Apple's token, or `null` if the token is malformed. Only a
  /// first check: Supabase verifies the signature, audience and nonce.
  static String? _nonceIn(String token) {
    try {
      final payload = base64Url.normalize(token.split('.')[1]);
      final claims = jsonDecode(utf8.decode(base64Url.decode(payload)));
      return (claims as Map<String, Object?>)['nonce'] as String?;
    } on Object {
      return null;
    }
  }

  /// Email-code wording doesn't fit Apple: anything unexpected becomes
  /// [AuthFailureKind.appleFailed].
  Future<T> _guardApple<T>(Future<T> Function() request) async {
    try {
      return await _guard(request);
    } on AuthFailure catch (failure) {
      throw switch (failure.kind) {
        AuthFailureKind.offline ||
        AuthFailureKind.rateLimited ||
        AuthFailureKind.signupsDisabled => failure,
        _ => const AuthFailure(AuthFailureKind.appleFailed),
      };
    }
  }

  @override
  Future<bool> isAppleAccessRevoked() async {
    final appleId = _appleIdOf(_client.auth.currentUser);
    if (appleId == null) return false;
    try {
      return await _apple?.isRevoked(appleId) ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> signOut() async {
    _signingOut = true;
    try {
      // Local scope: ends this device's session even when offline.
      await _client.auth.signOut(scope: supa.SignOutScope.local);
    } on Object {
      // The local session is removed regardless of network errors.
    } finally {
      _signingOut = false;
    }
  }

  @override
  Future<void> deleteAccount({bool confirmWithApple = true}) async {
    final usesApple = currentUser?.usesApple ?? false;
    final appleCode = usesApple && confirmWithApple
        ? await _appleAuthorizationCode()
        : null;
    final response = await _guard(
      () => _client.functions.invoke(
        deleteAccountFunction,
        body: {'confirm': deleteConfirmation, 'appleCode': ?appleCode},
      ),
    );
    if (response.status != 200) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    await signOut();
  }

  /// A fresh code from Apple. The server checks it belongs to this account.
  Future<String> _appleAuthorizationCode() async {
    const notConfirmed = AuthFailure(AuthFailureKind.appleNotConfirmed);
    try {
      final credential = await _apple?.request(
        hashedNonce: _sha256(generateNonce()),
      );
      return credential?.authorizationCode ?? (throw notConfirmed);
    } on AuthFailure {
      throw notConfirmed;
    }
  }

  Future<T> _guard<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on AuthFailure {
      rethrow;
    } on supa.AuthException catch (error) {
      throw AuthFailure(classify(error.code, error.statusCode));
    } on supa.FunctionException catch (error) {
      // 409: Apple didn't confirm; the server deleted nothing.
      throw AuthFailure(
        error.status == 409
            ? AuthFailureKind.appleNotConfirmed
            : AuthFailureKind.unknown,
      );
    } on SocketException {
      throw const AuthFailure(AuthFailureKind.offline);
    } on TimeoutException {
      throw const AuthFailure(AuthFailureKind.offline);
    }
  }

  /// Maps Supabase Auth error codes to user-facing failures.
  static AuthFailureKind classify(String? code, String? statusCode) {
    switch (code) {
      case 'otp_expired':
      case 'invalid_credentials':
      case 'bad_jwt':
        return AuthFailureKind.invalidCode;
      case 'over_email_send_rate_limit':
      case 'over_request_rate_limit':
        return AuthFailureKind.rateLimited;
      case 'otp_disabled':
      case 'user_not_found':
        return AuthFailureKind.accountNotFound;
      case 'signup_disabled':
        return AuthFailureKind.signupsDisabled;
      case 'email_address_invalid':
      case 'validation_failed':
        return AuthFailureKind.invalidEmail;
    }
    if (statusCode == '429') return AuthFailureKind.rateLimited;
    if (statusCode == null) return AuthFailureKind.offline;
    return AuthFailureKind.unknown;
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _changes.close();
  }
}

/// Persists the Supabase session in the platform's secure storage.
class SecureSessionStorage extends supa.LocalStorage {
  const SecureSessionStorage({this.storage = const FlutterSecureStorage()});

  final FlutterSecureStorage storage;

  static const String key = 'billfern_supabase_session';

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() => storage.containsKey(key: key);

  @override
  Future<String?> accessToken() => storage.read(key: key);

  @override
  Future<void> persistSession(String persistSessionString) =>
      storage.write(key: key, value: persistSessionString);

  @override
  Future<void> removePersistedSession() => storage.delete(key: key);
}
