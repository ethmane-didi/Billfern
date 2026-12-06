import 'package:flutter/foundation.dart';

import 'display_name.dart';

/// How the active identity uses Billfern.
enum ProfileAccountKind {
  /// No account; accounts are available in this build.
  guest,

  /// No account; this build has no cloud accounts (local-only).
  localOnly,

  /// Signed in to a Billfern account.
  account,
}

/// What the app shows about the person using it (dashboard greeting and
/// avatar, the Settings profile card, the profile screen). Derived only
/// from the active identity's own profile and account; never from an
/// email address.
@immutable
class UserProfile {
  const UserProfile({required this.kind, this.displayName, this.email});

  final ProfileAccountKind kind;

  /// The display name saved for this identity, if any.
  final String? displayName;

  /// The signed-in account's email (shown only on the profile screen;
  /// never used as a name).
  final String? email;

  bool get isSignedIn => kind == ProfileAccountKind.account;

  /// Up to two initials from the display name; `null` without a name (a
  /// neutral avatar is shown instead).
  String? get initials => DisplayName.initials(displayName);

  /// The first word of the display name for greetings, or `null`.
  String? get greetingName => DisplayName.greetingName(displayName);

  @override
  bool operator ==(Object other) =>
      other is UserProfile &&
      other.kind == kind &&
      other.displayName == displayName &&
      other.email == email;

  @override
  int get hashCode => Object.hash(kind, displayName, email);
}
