import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../domain/auth_models.dart';

/// What Apple returns after the person approves. The token and the code are
/// used once, right away: never store or log them.
class AppleCredential {
  const AppleCredential({
    required this.identityToken,
    required this.authorizationCode,
    this.name,
  });

  /// Proves who signed in (a signed JWT). `null` when Apple sent none.
  final String? identityToken;

  /// Single-use code the server needs to revoke Billfern's access.
  final String authorizationCode;

  /// Only sent the first time someone uses Billfern with Apple.
  final String? name;
}

/// Apple's native sign-in, replaceable in tests.
abstract interface class AppleCredentials {
  /// Shows Apple's sheet. `null` when the person closes it; any other
  /// problem is [AuthFailureKind.appleFailed].
  Future<AppleCredential?> request({required String hashedNonce});

  /// Whether the person removed Billfern from their Apple Account.
  Future<bool> isRevoked(String appleUserId);
}

/// The iOS implementation (AuthenticationServices).
class NativeAppleCredentials implements AppleCredentials {
  const NativeAppleCredentials();

  @override
  Future<AppleCredential?> request({required String hashedNonce}) async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );
      final name = [
        credential.givenName,
        credential.familyName,
      ].nonNulls.join(' ').trim();
      return AppleCredential(
        identityToken: credential.identityToken,
        authorizationCode: credential.authorizationCode,
        name: name.isEmpty ? null : name,
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) return null;
      throw const AuthFailure(AuthFailureKind.appleFailed);
    } on Object {
      throw const AuthFailure(AuthFailureKind.appleFailed);
    }
  }

  @override
  Future<bool> isRevoked(String appleUserId) async =>
      await SignInWithApple.getCredentialState(appleUserId) ==
      CredentialState.revoked;
}
