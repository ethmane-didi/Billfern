import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart' as supa;

/// Why the account's profile couldn't be read or written.
enum ProfileRemoteFailure {
  /// No connection (or the request timed out). Retried automatically.
  offline,

  /// The backend's session is for a different account (or none): the
  /// answer is never applied to this identity.
  identityMismatch,

  /// Anything else (rejected, server error). Retried later.
  unknown,
}

class ProfileRemoteException implements Exception {
  const ProfileRemoteException(this.failure);

  final ProfileRemoteFailure failure;

  @override
  String toString() => 'ProfileRemoteException(${failure.name})';
}

/// The signed-in account's display name in the backend (Phase 8 M3).
///
/// Stored in the account's **user metadata** (`display_name`), as approved
/// in section 6.3; no table or migration. User metadata is editable by the
/// user, so it is used for display only, never for authorization,
/// entitlements or purchases, and it is never sent to the purchase
/// provider.
abstract interface class ProfileRemote {
  /// The name stored for [userId] (`null`: none). Throws
  /// [ProfileRemoteException].
  Future<String?> fetch(String userId);

  /// Stores [name] (`null` removes it) for [userId] and returns what the
  /// backend now holds. Throws [ProfileRemoteException].
  Future<String?> push(String userId, String? name);
}

/// Supabase Auth user metadata.
class SupabaseProfileRemote implements ProfileRemote {
  SupabaseProfileRemote(this._client);

  final supa.SupabaseClient _client;

  static const String key = 'display_name';

  @override
  Future<String?> fetch(String userId) => _guard(() async {
    _checkSession(userId);
    // A fresh read from the server, not the session's cached copy.
    final response = await _client.auth.getUser();
    return _nameOf(response.user, userId);
  });

  @override
  Future<String?> push(String userId, String? name) => _guard(() async {
    _checkSession(userId);
    final response = await _client.auth.updateUser(
      supa.UserAttributes(data: {key: name}),
    );
    return _nameOf(response.user, userId);
  });

  void _checkSession(String userId) {
    if (_client.auth.currentUser?.id.toLowerCase() != userId.toLowerCase()) {
      throw const ProfileRemoteException(ProfileRemoteFailure.identityMismatch);
    }
  }

  static String? _nameOf(supa.User? user, String userId) {
    if (user == null || user.id.toLowerCase() != userId.toLowerCase()) {
      throw const ProfileRemoteException(ProfileRemoteFailure.identityMismatch);
    }
    final value = user.userMetadata?[key];
    return value is String ? value : null;
  }

  Future<T> _guard<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on ProfileRemoteException {
      rethrow;
    } on SocketException {
      throw const ProfileRemoteException(ProfileRemoteFailure.offline);
    } on TimeoutException {
      throw const ProfileRemoteException(ProfileRemoteFailure.offline);
    } on supa.AuthRetryableFetchException {
      throw const ProfileRemoteException(ProfileRemoteFailure.offline);
    } on Object {
      // Never keep or show server messages.
      throw const ProfileRemoteException(ProfileRemoteFailure.unknown);
    }
  }
}
