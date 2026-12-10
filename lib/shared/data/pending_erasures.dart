import 'app_preference_store.dart';
import 'local_store.dart';

/// Account databases that must still be erased from this device.
///
/// Recorded when an account was deleted on the server but its local file
/// couldn't be removed. The file is never opened again (nobody can sign in
/// to a deleted account, and guests only open the guest file), and `main`
/// retries the erasure on every launch until it succeeds.
///
/// Device-level, in the small settings store: it holds only the account
/// ids that name the files, never any of their data.
class PendingErasures {
  const PendingErasures(this._store);

  final AppPreferenceStore _store;

  static const String key = 'pending_local_erasures';

  List<LocalIdentity> get identities {
    final raw = _store.read(key);
    if (raw == null || raw.isEmpty) return const [];
    final identities = <LocalIdentity>[];
    for (final id in raw.split(',')) {
      try {
        identities.add(LocalIdentity.account(id));
      } on ArgumentError {
        // A malformed entry names no file; it is dropped on the next write.
      }
    }
    return identities;
  }

  Future<void> add(LocalIdentity identity) => _save({...identities, identity});

  /// Erases every recorded database except [keep] (the identity about to
  /// be opened), forgetting the ones that are gone. Never throws.
  Future<void> retry(LocalStoreOpener opener, {LocalIdentity? keep}) async {
    final remaining = <LocalIdentity>{};
    for (final identity in identities) {
      if (identity == keep) {
        remaining.add(identity);
        continue;
      }
      try {
        await opener.destroy(identity);
      } on Object {
        remaining.add(identity);
      }
    }
    try {
      await _save(remaining);
    } on Object {
      // Retried on the next launch.
    }
  }

  Future<void> _save(Set<LocalIdentity> identities) => identities.isEmpty
      ? _store.remove(key)
      : _store.write(key, [for (final i in identities) i.userId].join(','));
}
