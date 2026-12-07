import 'package:billfern/features/membership/data/membership_cache_repository.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/membership_policy.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

import '../../helpers/fake_cloud.dart';
import 'fake_purchase_provider.dart';

const String _alex = '0a000000-0000-4000-8000-00000000000a';
const String _blair = '0b000000-0000-4000-8000-00000000000b';

final MembershipCache _proCache = MembershipCache(
  verification: VerificationRecord(
    snapshot: activePro(
      period: BillingPeriod.yearly,
      expiresAt: DateTime.utc(2027, 11, 24),
      willRenew: false,
      billingIssue: BillingIssue.storeGracePeriod,
      store: PurchaseStore.playStore,
    ),
    verifiedAt: DateTime.utc(2026, 11, 24, 9),
  ),
  clockHighWater: DateTime.utc(2026, 11, 24, 10),
);

void main() {
  group('codec', () {
    test('round-trips every shape', () {
      final shapes = [
        MembershipCache.empty,
        MembershipCache(clockHighWater: DateTime.utc(2026)),
        _proCache,
        for (final reason in InactiveReason.values)
          MembershipCache(
            verification: VerificationRecord(
              snapshot: EntitlementSnapshot.inactive(
                reason,
                expiresAt: DateTime.utc(2026, 10, 1),
              ),
              verifiedAt: DateTime.utc(2026, 11, 1),
            ),
          ),
        MembershipCache(
          verification: VerificationRecord(
            snapshot: const EntitlementSnapshot.active(
              period: null,
              expiresAt: null,
              willRenew: true,
            ),
            verifiedAt: DateTime.utc(2026, 11, 1),
          ),
        ),
        MembershipCache(
          verification: VerificationRecord(
            snapshot: activePro(expiresAt: DateTime.utc(2027, 1, 1)),
            verifiedAt: DateTime.utc(2026, 11, 24, 9),
            observedAt: DateTime.utc(2026, 11, 22, 7),
          ),
        ),
      ];
      for (final cache in shapes) {
        expect(
          MembershipCacheCodec.fromMap(MembershipCacheCodec.toMap(cache)),
          cache,
        );
      }
    });

    test('the answer time is optional (M3 records) and strict', () {
      final map = MembershipCacheCodec.toMap(_proCache);
      final verification = (map['verification']! as Map<String, Object?>);
      expect(verification.containsKey('observedAt'), isFalse);
      expect(MembershipCacheCodec.fromMap(map), _proCache);
      final bad = {
        ...map,
        'verification': {...verification, 'observedAt': 'yesterday'},
      };
      expect(MembershipCacheCodec.fromMap(bad), isNull);
    });

    test('anything malformed decodes to null (never Pro)', () {
      final good = MembershipCacheCodec.toMap(_proCache);
      Map<String, Object?> withVerification(String key, Object? value) => {
        ...good,
        'verification': {
          ...(good['verification']! as Map<String, Object?>),
          key: value,
        },
      };
      final bad = <Map<String, Object?>>[
        {...good, 'schema': 2},
        {...good, 'schema': null},
        {...good, 'highWater': 42},
        {...good, 'highWater': 'yesterday'},
        {...good, 'verification': 'pro'},
        withVerification('active', 'yes'),
        withVerification('verifiedAt', null),
        withVerification('expiresAt', 'soon'),
        withVerification('period', 'weekly'),
        withVerification('store', 'web'),
        withVerification('willRenew', null),
        withVerification('billingIssue', 'x'),
        {
          ...good,
          'verification': {
            'active': false,
            'verifiedAt': '2026-11-01T00:00:00.000Z',
            'inactiveReason': 'paused',
          },
        },
      ];
      for (final map in bad) {
        expect(MembershipCacheCodec.fromMap(map), isNull, reason: '$map');
      }
    });

    test('times are stored in UTC', () {
      final map = MembershipCacheCodec.toMap(
        MembershipCache(clockHighWater: DateTime.utc(2026, 11, 24, 9)),
      );
      expect(map['highWater'], '2026-11-24T09:00:00.000Z');
    });
  });

  group('sembast', () {
    test('persists across reopening', () async {
      final factory = newDatabaseFactoryMemory();
      final db = await factory.openDatabase('m.db');
      final repo = await SembastMembershipCacheRepository.open(db);
      expect(repo.cache, MembershipCache.empty);
      await repo.save(_proCache);
      expect(repo.cache, _proCache);
      await db.close();

      final reopened = await SembastMembershipCacheRepository.open(
        await factory.openDatabase('m.db'),
      );
      expect(reopened.cache, _proCache);
    });

    test('an unreadable record loads as empty and is left in place until '
        'the next save', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('m.db');
      final record = SembastMembershipCacheRepository.store.record(
        SembastMembershipCacheRepository.key,
      );
      await record.put(db, {'schema': 99, 'pro': true});
      final repo = await SembastMembershipCacheRepository.open(db);
      expect(repo.cache, MembershipCache.empty);
      expect(await record.get(db), {'schema': 99, 'pro': true});
      await repo.save(_proCache);
      expect(MembershipCacheCodec.fromMap((await record.get(db))!), _proCache);
    });

    test('each identity has its own cache in its own file; erasing one '
        'never touches another', () async {
      final opener = memoryOpener();
      final guest = await opener.open(LocalIdentity.guest);
      final alex = await opener.open(LocalIdentity.account(_alex));
      final blair = await opener.open(LocalIdentity.account(_blair));
      await alex.membership.save(_proCache);
      expect(guest.membership.cache, MembershipCache.empty);
      expect(blair.membership.cache, MembershipCache.empty);

      await alex.close();
      final alexAgain = await opener.open(LocalIdentity.account(_alex));
      expect(alexAgain.membership.cache, _proCache);

      await alexAgain.close();
      await opener.destroy(LocalIdentity.account(_alex));
      final recreated = await opener.open(LocalIdentity.account(_alex));
      expect(recreated.membership.cache, MembershipCache.empty);
      expect(blair.membership.cache, MembershipCache.empty);
    });

    test('in memory: starts empty and keeps what is saved', () async {
      final repo = InMemoryMembershipCacheRepository();
      expect(repo.cache, MembershipCache.empty);
      await repo.save(_proCache);
      expect(repo.cache, _proCache);
    });
  });
}
