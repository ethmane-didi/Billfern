import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import '../domain/auth_models.dart';
import 'supabase_auth_repository.dart';

/// Where a verified email change stands after a code was accepted.
sealed class EmailChangeStep {
  const EmailChangeStep();
}

/// Accepted; the code sent to the other address is still needed (Supabase
/// "Secure email change": both addresses confirm).
final class EmailChangeAwaitingOther extends EmailChangeStep {
  const EmailChangeAwaitingOther();
}

/// Supabase confirmed the change: [user] carries the new email.
final class EmailChangeCompleted extends EmailChangeStep {
  const EmailChangeCompleted(this.user);

  final AccountUser user;
}

/// Changes the signed-in account's email through Supabase's verified flow
/// (Phase 8 specification 6.5). Passwordless: every step is an emailed
/// one-time code. The account's email changes only when Supabase says so.
///
/// Every method takes the account the caller expects and throws
/// [AuthFailure] with [AuthFailureKind.sessionExpired] when the backend's
/// session belongs to someone else (or no one), so a step started for one
/// account never completes for another.
abstract interface class EmailChangeGateway {
  /// Asks Supabase to send codes for changing [userId]'s email to
  /// [newEmail].
  Future<void> request(String userId, String newEmail);

  /// Checks [code], which was sent to [address] (the current or the new
  /// email).
  Future<EmailChangeStep> verify(
    String userId, {
    required String address,
    required String code,
    required String newEmail,
  });

  /// Sends the codes again (subject to Supabase's rate limits).
  Future<void> resend(String userId, String newEmail);
}

/// Supabase Auth: `updateUser(email:)`, `verifyOTP(type: emailChange)` and
/// `resend(type: emailChange)`. Needs the hosted "Change email address"
/// template to contain `{{ .Token }}` (codes, not links); see section 6.5.
class SupabaseEmailChangeGateway implements EmailChangeGateway {
  SupabaseEmailChangeGateway(this._client);

  final supa.SupabaseClient _client;

  void _checkSession(String userId) {
    if (_client.auth.currentUser?.id.toLowerCase() != userId.toLowerCase()) {
      throw const AuthFailure(AuthFailureKind.sessionExpired);
    }
  }

  @override
  Future<void> request(String userId, String newEmail) => _guard(() async {
    _checkSession(userId);
    await _client.auth.updateUser(supa.UserAttributes(email: newEmail.trim()));
  });

  @override
  Future<EmailChangeStep> verify(
    String userId, {
    required String address,
    required String code,
    required String newEmail,
  }) => _guard(() async {
    _checkSession(userId);
    final response = await _client.auth.verifyOTP(
      email: address.trim(),
      token: code.trim(),
      type: supa.OtpType.emailChange,
    );
    final user = response.session?.user ?? response.user;
    if (response.session == null || user == null) {
      return const EmailChangeAwaitingOther();
    }
    if (user.id.toLowerCase() != userId.toLowerCase()) {
      throw const AuthFailure(AuthFailureKind.sessionExpired);
    }
    final email = user.email ?? '';
    if (email.toLowerCase() != newEmail.trim().toLowerCase()) {
      // A session without the new email: the change isn't complete.
      return const EmailChangeAwaitingOther();
    }
    return EmailChangeCompleted(AccountUser(id: user.id, email: email));
  });

  @override
  Future<void> resend(String userId, String newEmail) => _guard(() async {
    _checkSession(userId);
    await _client.auth.resend(
      type: supa.OtpType.emailChange,
      email: newEmail.trim(),
    );
  });

  Future<T> _guard<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on AuthFailure {
      rethrow;
    } on supa.AuthSessionMissingException {
      throw const AuthFailure(AuthFailureKind.sessionExpired);
    } on supa.AuthException catch (error) {
      throw AuthFailure(classify(error.code, error.statusCode));
    } on SocketException {
      throw const AuthFailure(AuthFailureKind.offline);
    } on TimeoutException {
      throw const AuthFailure(AuthFailureKind.offline);
    }
  }

  /// Email-change error codes; everything else as for sign-in.
  static AuthFailureKind classify(String? code, String? statusCode) =>
      switch (code) {
        'email_exists' || 'user_already_exists' => AuthFailureKind.emailInUse,
        'session_not_found' ||
        'session_expired' ||
        'refresh_token_not_found' => AuthFailureKind.sessionExpired,
        _ => SupabaseAuthRepository.classify(code, statusCode),
      };
}
