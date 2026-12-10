import 'package:flutter/foundation.dart';

/// Where the profile shown on this device comes from.
enum ProfileOrigin {
  /// Saved on this device only (every profile until M3 adds account sync).
  thisDevice,
}

/// The identity's personal profile as stored on this device: an optional
/// display name. Never used for authorization, entitlements, purchases or
/// notifications.
@immutable
class LocalProfile {
  const LocalProfile({
    this.displayName,
    this.updatedAt,
    this.pendingSync = false,
    this.synced = false,
  });

  static const LocalProfile empty = LocalProfile();

  /// The normalized display name (see `DisplayName.check`), or `null`.
  final String? displayName;

  /// When it was last changed on this device (UTC).
  final DateTime? updatedAt;

  /// Accounts only: a change made on this device that the account doesn't
  /// have yet. It is sent on the next sync and wins over the account's
  /// value (the latest deliberate edit on this device).
  final bool pendingSync;

  /// Accounts only: this record has been reconciled with the account at
  /// least once (a name saved before sync existed is uploaded first rather
  /// than replaced by an empty account value).
  final bool synced;

  LocalProfile copyWith({bool? pendingSync, bool? synced}) => LocalProfile(
    displayName: displayName,
    updatedAt: updatedAt,
    pendingSync: pendingSync ?? this.pendingSync,
    synced: synced ?? this.synced,
  );

  ProfileOrigin get origin => ProfileOrigin.thisDevice;

  bool get hasName => displayName != null;

  @override
  bool operator ==(Object other) =>
      other is LocalProfile &&
      other.displayName == displayName &&
      other.updatedAt == updatedAt &&
      other.pendingSync == pendingSync &&
      other.synced == synced;

  @override
  int get hashCode => Object.hash(displayName, updatedAt, pendingSync, synced);

  @override
  String toString() => 'LocalProfile(hasName: $hasName)';
}
