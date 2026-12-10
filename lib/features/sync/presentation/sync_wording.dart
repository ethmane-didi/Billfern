import '../../../core/utils/plural.dart';

/// The one vocabulary for where data is and whether the cloud has it
/// (A1.4). Every screen that reports saving or syncing uses these terms,
/// and nothing says "synced" or "saved to your account" without the
/// server's confirmation.
abstract final class SyncWording {
  /// Stored locally; no account, or nothing to send.
  static const String savedOnDevice = 'Saved on this device';

  /// Stored locally and queued for the account.
  static const String waitingToSync = 'Waiting to sync';

  /// Being sent now.
  static const String syncing = 'Syncing…';

  /// The server confirmed it.
  static const String synced = 'Synced';

  /// The last attempt failed; it is retried automatically.
  static const String syncFailed = 'Sync failed';

  static String changesWaiting(int count) =>
      '${Plural.count(count, 'change')} waiting to sync';
}
