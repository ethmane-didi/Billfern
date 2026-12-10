import 'package:sembast/sembast.dart';

import '../domain/membership.dart';
import '../domain/membership_policy.dart';

/// One identity's stored membership verification. Like the other local
/// repositories, [cache] is a synchronous snapshot and [save] writes
/// through. Device-local, never synced.
abstract interface class MembershipCacheRepository {
  MembershipCache get cache;

  Future<void> save(MembershipCache cache);
}

/// Held in memory only: sample sessions, local-only tests, builds without a
/// local store.
class InMemoryMembershipCacheRepository implements MembershipCacheRepository {
  InMemoryMembershipCacheRepository([this._cache = MembershipCache.empty]);

  MembershipCache _cache;

  @override
  MembershipCache get cache => _cache;

  @override
  Future<void> save(MembershipCache cache) async => _cache = cache;
}

/// Stored in the identity's own database file (store `membership_state`),
/// so isolation, erase and account deletion follow the Phase 5 rules. An
/// unreadable record loads as empty (never Pro) and is left in place until
/// the next successful save replaces it.
class SembastMembershipCacheRepository implements MembershipCacheRepository {
  SembastMembershipCacheRepository._(this._database, this._cache);

  static final StoreRef<String, Map<String, Object?>> store =
      stringMapStoreFactory.store('membership_state');
  static const String key = 'cache';

  final Database _database;
  MembershipCache _cache;

  static Future<SembastMembershipCacheRepository> open(
    Database database,
  ) async {
    final record = await store.record(key).get(database);
    final cache =
        (record == null ? null : MembershipCacheCodec.fromMap(record)) ??
        MembershipCache.empty;
    return SembastMembershipCacheRepository._(database, cache);
  }

  @override
  MembershipCache get cache => _cache;

  @override
  Future<void> save(MembershipCache cache) async {
    await store.record(key).put(_database, MembershipCacheCodec.toMap(cache));
    _cache = cache;
  }
}

/// Versioned map format for [MembershipCache]. Strict: anything malformed
/// decodes to `null`.
abstract final class MembershipCacheCodec {
  static const int schema = 1;

  static Map<String, Object?> toMap(MembershipCache cache) {
    final verification = cache.verification;
    return {
      'schema': schema,
      'highWater': cache.clockHighWater?.toUtc().toIso8601String(),
      if (verification != null)
        'verification': {
          'verifiedAt': verification.verifiedAt.toUtc().toIso8601String(),
          if (verification.observedAt case final observed?)
            'observedAt': observed.toUtc().toIso8601String(),
          'active': verification.snapshot.isActive,
          'inactiveReason': verification.snapshot.inactiveReason?.name,
          'period': verification.snapshot.period?.name,
          'store': verification.snapshot.store.name,
          'expiresAt': verification.snapshot.expiresAt
              ?.toUtc()
              .toIso8601String(),
          'willRenew': verification.snapshot.willRenew,
          'billingIssue': verification.snapshot.billingIssue.name,
          if (verification.snapshot.isSandbox) 'sandbox': true,
        },
    };
  }

  static MembershipCache? fromMap(Map<String, Object?> map) {
    if (map['schema'] != schema) return null;
    final highWaterRaw = map['highWater'];
    if (highWaterRaw != null && highWaterRaw is! String) return null;
    final highWater = highWaterRaw == null
        ? null
        : DateTime.tryParse(highWaterRaw as String)?.toUtc();
    if (highWaterRaw != null && highWater == null) return null;
    final raw = map['verification'];
    if (raw == null) return MembershipCache(clockHighWater: highWater);
    if (raw is! Map) return null;
    final verification = _verification(raw.cast<String, Object?>());
    if (verification == null) return null;
    return MembershipCache(
      verification: verification,
      clockHighWater: highWater,
    );
  }

  static VerificationRecord? _verification(Map<String, Object?> map) {
    final verifiedAt = _date(map['verifiedAt']);
    final active = map['active'];
    if (verifiedAt == null || active is! bool) return null;
    final observedRaw = map['observedAt'];
    final observedAt = _date(observedRaw);
    if (observedRaw != null && observedAt == null) return null;
    final expiresRaw = map['expiresAt'];
    final expiresAt = _date(expiresRaw);
    if (expiresRaw != null && expiresAt == null) return null;
    final EntitlementSnapshot snapshot;
    if (active) {
      final period = _enum(BillingPeriod.values, map['period']);
      final store = _enum(PurchaseStore.values, map['store']);
      final issue = _enum(BillingIssue.values, map['billingIssue']);
      final willRenew = map['willRenew'];
      final sandbox = map['sandbox'] ?? false;
      if (store == null || issue == null || willRenew is! bool) return null;
      if (sandbox is! bool) return null;
      if (map['period'] != null && period == null) return null;
      snapshot = EntitlementSnapshot.active(
        period: period,
        store: store,
        expiresAt: expiresAt,
        willRenew: willRenew,
        billingIssue: issue,
        isSandbox: sandbox,
      );
    } else {
      final reason = _enum(InactiveReason.values, map['inactiveReason']);
      if (reason == null) return null;
      snapshot = EntitlementSnapshot.inactive(reason, expiresAt: expiresAt);
    }
    return VerificationRecord(
      snapshot: snapshot,
      verifiedAt: verifiedAt,
      observedAt: observedAt,
    );
  }

  static DateTime? _date(Object? raw) =>
      raw is String ? DateTime.tryParse(raw)?.toUtc() : null;

  static T? _enum<T extends Enum>(List<T> values, Object? raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}
