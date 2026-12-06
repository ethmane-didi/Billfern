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
  const LocalProfile({this.displayName, this.updatedAt});

  static const LocalProfile empty = LocalProfile();

  /// The normalized display name (see `DisplayName.check`), or `null`.
  final String? displayName;

  /// When it was last changed on this device (UTC).
  final DateTime? updatedAt;

  ProfileOrigin get origin => ProfileOrigin.thisDevice;

  bool get hasName => displayName != null;

  @override
  bool operator ==(Object other) =>
      other is LocalProfile &&
      other.displayName == displayName &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(displayName, updatedAt);

  @override
  String toString() => 'LocalProfile(hasName: $hasName)';
}
