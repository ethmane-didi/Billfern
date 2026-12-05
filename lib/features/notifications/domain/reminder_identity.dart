import '../../../core/utils/fnv_hash.dart';

/// Notification ids and schedule fingerprints (specification section 7).
abstract final class ReminderIdentity {
  /// Version of [fingerprint]'s inputs, carried in payloads as `fpv`.
  static const int fingerprintVersion = 1;

  /// Largest notification id: Android ids are signed 32-bit integers.
  static const int maxId = 0x7FFFFFFF;

  static const String _separator = '\u001f';

  /// The preferred id of [key] for [scopeId]: FNV-1a 32 of
  /// `"<scopeId>|<key>"`, masked to 31 bits, never 0.
  static int baseId(
    String scopeId,
    String key, {
    int Function(String input) hash = FnvHash.hash32,
  }) {
    final id = hash('$scopeId|$key') & maxId;
    return id == 0 ? 1 : id;
  }

  /// Collision-free ids for [keys]. Keys are processed in sorted order and
  /// each takes its [baseId] or, on a collision, the next free value
  /// (wrapping after [maxId] and skipping 0), so no two keys share an id
  /// and the result doesn't depend on the order of [keys]. [hash] is
  /// injectable so tests can force collisions.
  static Map<String, int> assignIds(
    String scopeId,
    Iterable<String> keys, {
    int Function(String input) hash = FnvHash.hash32,
  }) {
    final sorted = keys.toSet().toList()..sort();
    final used = <int>{};
    final ids = <String, int>{};
    for (final key in sorted) {
      var id = baseId(scopeId, key, hash: hash);
      while (!used.add(id)) {
        id = id == maxId ? 1 : id + 1;
      }
      ids[key] = id;
    }
    return ids;
  }

  /// The schedule fingerprint (version [fingerprintVersion]): FNV-1a 64 over
  /// everything that defines what the user receives and when, because the
  /// OS pending list doesn't return the scheduled time.
  static String fingerprint({
    required String key,
    required DateTime fireAt,
    required String zoneId,
    required String title,
    required String body,
    required String channelId,
    required bool hideDetails,
    required String locale,
  }) => FnvHash.hex64(
    [
      'fpv$fingerprintVersion',
      key,
      fireAt.toUtc().toIso8601String(),
      zoneId,
      title,
      body,
      channelId,
      hideDetails ? 'hidden' : 'shown',
      locale,
    ].join(_separator),
  );
}
