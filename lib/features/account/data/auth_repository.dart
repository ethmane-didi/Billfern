import 'dart:async';

import '../domain/auth_models.dart';

/// An authentication change reported by the backend.
class AuthChange {
  const AuthChange(this.user, {this.sessionExpired = false});

  final AccountUser? user;

  /// The session ended without the user signing out.
  final bool sessionExpired;
}

/// Optional accounts: Sign in with Apple, and email codes for development.
///
/// Billfern uses **email one-time codes** (OTP): the user types the
/// numeric code from the email (6–10 digits; Supabase currently sends 8),
/// which verifies the address. The code is passed on unchanged as a string. No deep links or
/// redirect URLs are needed.
abstract interface class AuthRepository {
  /// Whether a backend is configured. When `false`, every method throws
  /// [AuthFailure] with [AuthFailureKind.notConfigured].
  bool get isConfigured;

  /// The restored or current session's user, if any.
  AccountUser? get currentUser;

  /// Sign-in, sign-out and session-expiry events.
  Stream<AuthChange> get changes;

  /// Emails a one-time code. [createAccount] allows creating a new account
  /// for an unknown email; otherwise only existing accounts can sign in.
  Future<void> requestEmailCode(String email, {required bool createAccount});

  /// Verifies the code and starts a session.
  Future<AccountUser> verifyEmailCode(String email, String code);

  /// Whether this build and device offer Sign in with Apple.
  bool get supportsAppleSignIn;

  /// Signs in (or creates an account) with Apple. `null` when the person
  /// closes Apple's sheet.
  Future<AppleSignIn?> signInWithApple();

  /// Whether the signed-in person removed Billfern from their Apple Account.
  /// `false` when that can't be checked.
  Future<bool> isAppleAccessRevoked();

  /// Ends the session on this device.
  Future<void> signOut();

  /// Permanently deletes the account through the trusted server function.
  ///
  /// An Apple account first asks Apple to confirm, so the server can revoke
  /// Billfern's access. If that fails, nothing is deleted and this throws
  /// [AuthFailureKind.appleNotConfirmed]; pass [confirmWithApple] `false` to
  /// delete anyway (the person then removes the access in their settings).
  Future<void> deleteAccount({bool confirmWithApple = true});
}

/// Used when no backend is configured: Billfern stays local-only.
class LocalOnlyAuthRepository implements AuthRepository {
  const LocalOnlyAuthRepository();

  static const _failure = AuthFailure(AuthFailureKind.notConfigured);

  @override
  bool get isConfigured => false;

  @override
  AccountUser? get currentUser => null;

  @override
  Stream<AuthChange> get changes => const Stream.empty();

  @override
  Future<void> requestEmailCode(String email, {required bool createAccount}) =>
      Future.error(_failure);

  @override
  Future<AccountUser> verifyEmailCode(String email, String code) =>
      Future.error(_failure);

  @override
  bool get supportsAppleSignIn => false;

  @override
  Future<AppleSignIn?> signInWithApple() => Future.error(_failure);

  @override
  Future<bool> isAppleAccessRevoked() async => false;

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount({bool confirmWithApple = true}) =>
      Future.error(_failure);
}
