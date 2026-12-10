import 'package:sembast/sembast.dart';

import '../domain/display_name.dart';
import '../domain/local_profile.dart';

/// One identity's personal profile on this device. [profile] is a
/// synchronous snapshot; [save] writes through. For accounts the name is
/// also synced to the account (`ProfileRemote`, M3); this copy stays what
/// the app reads.
abstract interface class ProfileRepository {
  LocalProfile get profile;

  Future<void> save(LocalProfile profile);
}

/// Held in memory only: builds without a local store and tests.
class InMemoryProfileRepository implements ProfileRepository {
  InMemoryProfileRepository([this._profile = LocalProfile.empty]);

  LocalProfile _profile;

  @override
  LocalProfile get profile => _profile;

  @override
  Future<void> save(LocalProfile profile) async => _profile = profile;
}

/// Stored in the identity's own database file (store `profile`), so it
/// shares the identity's isolation, erase and deletion. An unreadable
/// record loads as empty and is left in place until the next save.
class SembastProfileRepository implements ProfileRepository {
  SembastProfileRepository._(this._database, this._profile);

  static final StoreRef<String, Map<String, Object?>> store =
      stringMapStoreFactory.store('profile');
  static const String key = 'local';

  final Database _database;
  LocalProfile _profile;

  static Future<SembastProfileRepository> open(Database database) async {
    final record = await store.record(key).get(database);
    final profile =
        (record == null ? null : LocalProfileCodec.fromMap(record)) ??
        LocalProfile.empty;
    return SembastProfileRepository._(database, profile);
  }

  @override
  LocalProfile get profile => _profile;

  @override
  Future<void> save(LocalProfile profile) async {
    await store.record(key).put(_database, LocalProfileCodec.toMap(profile));
    _profile = profile;
  }
}

/// Versioned map format for [LocalProfile]. Strict: anything malformed
/// (including a name that no longer passes `DisplayName.check`) decodes to
/// `null`.
abstract final class LocalProfileCodec {
  static const int schema = 1;

  static Map<String, Object?> toMap(LocalProfile profile) => {
    'schema': schema,
    'displayName': profile.displayName,
    'updatedAt': profile.updatedAt?.toUtc().toIso8601String(),
    // Optional keys (absent in M2 records, which read as not synced).
    if (profile.pendingSync) 'pendingSync': true,
    if (profile.synced) 'synced': true,
  };

  static LocalProfile? fromMap(Map<String, Object?> map) {
    if (map['schema'] != schema) return null;
    final name = map['displayName'];
    final updatedRaw = map['updatedAt'];
    if (name != null && name is! String) return null;
    if (updatedRaw != null && updatedRaw is! String) return null;
    final pending = map['pendingSync'] ?? false;
    final synced = map['synced'] ?? false;
    if (pending is! bool || synced is! bool) return null;
    final updatedAt = updatedRaw == null
        ? null
        : DateTime.tryParse(updatedRaw as String)?.toUtc();
    if (updatedRaw != null && updatedAt == null) return null;
    if (name is String) {
      final check = DisplayName.check(name);
      if (!check.isValid || check.value != name) return null;
    }
    return LocalProfile(
      displayName: name as String?,
      updatedAt: updatedAt,
      pendingSync: pending,
      synced: synced,
    );
  }
}
