import '../../sync/presentation/sync_wording.dart';
import '../domain/display_name.dart';
import '../domain/user_profile.dart';
import 'providers/profile_providers.dart';

/// Every word the profile screens and the Settings profile card show.
/// A name is only described as synced once the account confirmed it
/// (M3); guests and local-only builds keep it on this device.
abstract final class ProfileCopy {
  static const String title = 'Profile';
  static const String settingsTitle = 'Personal profile';
  static const String noName = 'Add your name';
  static const String nameLabel = 'Display name';
  static const String nameHelp =
      'Optional. Used in your greeting and avatar. Leave it empty to stay '
      'anonymous.';
  static const String save = 'Save';
  static const String cancel = 'Cancel';
  static const String removeName = 'Remove name';
  static const String emailLabel = 'Email';
  static const String emailNote =
      "Your sign-in email. It can't be changed in Billfern yet.";
  static const String hiddenEmailNote =
      'Apple hides your real address and gave Billfern this one instead.';
  static const String emailChangeNote =
      'Your sign-in email. Changing it needs a code sent to both addresses.';
  static const String changeEmail = 'Change email';

  static String kind(ProfileAccountKind kind) => switch (kind) {
    ProfileAccountKind.guest => 'Guest · no account',
    ProfileAccountKind.localOnly => 'On this device',
    ProfileAccountKind.account => 'Signed in',
  };

  /// The Settings card's second line.
  static String settingsSummary(UserProfile profile) => kind(profile.kind);

  /// Where the name lives. Never claims a remote copy.
  static String storageNote(
    ProfileAccountKind kind, [
    ProfileSyncStatus sync = ProfileSyncStatus.localOnly,
  ]) => switch ((kind, sync)) {
    (ProfileAccountKind.account, ProfileSyncStatus.localOnly) =>
      "Saved on this device only. Your name isn't synced to your account "
          "in this version, so other devices won't show it.",
    (ProfileAccountKind.account, ProfileSyncStatus.pending) =>
      '${SyncWording.savedOnDevice} · ${SyncWording.waitingToSync}. '
          "It's added to your account when you're online.",
    (ProfileAccountKind.account, ProfileSyncStatus.syncing) =>
      '${SyncWording.savedOnDevice} · ${SyncWording.syncing}',
    (ProfileAccountKind.account, ProfileSyncStatus.synced) =>
      '${SyncWording.synced} · saved to your account and this device.',
    (ProfileAccountKind.account, ProfileSyncStatus.failed) =>
      '${SyncWording.savedOnDevice} · ${SyncWording.syncFailed}. '
          "We'll try again automatically.",
    _ => '${SyncWording.savedOnDevice} only.',
  };

  static String counter(int length) => '$length/${DisplayName.maxLength}';

  static String? error(DisplayNameError? error) => switch (error) {
    DisplayNameError.tooLong =>
      'Use ${DisplayName.maxLength} characters or fewer.',
    DisplayNameError.invalidCharacters =>
      'Use a single line without special control characters.',
    null => null,
  };

  static const String saved = 'Name saved on this device.';
  static const String removed = 'Name removed.';
  static const String saveFailed = "Couldn't save your name. Try again.";
  static const String staleSave =
      "That change wasn't saved because the account on this device "
      'changed.';
  static const String identityChanged =
      'Your profile was reloaded because the account or data on this '
      'device changed.';

  static const String discardTitle = 'Discard changes?';
  static const String discardMessage = "Your name change hasn't been saved.";
  static const String discard = 'Discard';
  static const String keepEditing = 'Keep editing';

  static const String removeTitle = 'Remove your name?';
  static const String removeMessage =
      'Billfern will greet you without a name and show a neutral avatar.';

  static const String guestTitle = 'No account needed';
  static const String guestMessage =
      'Your profile and subscriptions stay on this device. An account is '
      'optional: you can keep using Billfern as you are.';
  static const String signIn = 'Sign in or create an account';
  static const String localOnlyMessage =
      'Accounts aren\'t available in this version. Your profile and '
      'subscriptions stay on this device.';
}
