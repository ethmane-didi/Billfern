import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/membership_policy.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_purchase_provider.dart';

final DateTime _verified = DateTime.utc(2026, 12, 1, 12);
final DateTime _expires = DateTime.utc(2026, 12, 10, 12);

MembershipCache _cache(EntitlementSnapshot snapshot, {DateTime? highWater}) =>
    MembershipCache(
      verification: VerificationRecord(
        snapshot: snapshot,
        verifiedAt: _verified,
      ),
      clockHighWater: highWater,
    );

void main() {
  group('confirmed', () {
    test('monthly and yearly, renewing or cancelled', () {
      for (final period in BillingPeriod.values) {
        final pro = MembershipPolicy.confirmed(
          activePro(period: period, expiresAt: _expires),
        );
        expect(pro, isA<ProMembership>());
        pro as ProMembership;
        expect(pro.source, MembershipSource.confirmed);
        expect(pro.period, period);
        expect(pro.isCancelled, isFalse);
      }
      final cancelled = MembershipPolicy.confirmed(
        activePro(expiresAt: _expires, willRenew: false),
      );
      expect(cancelled.isPro, isTrue, reason: 'paid until it ends');
      expect((cancelled as ProMembership).isCancelled, isTrue);
    });

    test('store billing problems keep Pro and are reported', () {
      for (final issue in [
        BillingIssue.storeGracePeriod,
        BillingIssue.billingRetry,
      ]) {
        final pro = MembershipPolicy.confirmed(
          activePro(expiresAt: _expires, billingIssue: issue),
        );
        expect((pro as ProMembership).billingIssue, issue);
      }
    });

    test('inactive entitlements are Free with their reason', () {
      expect(
        MembershipPolicy.confirmed(EntitlementSnapshot.none),
        const FreeMembership(FreeReason.neverPurchased),
      );
      expect(
        MembershipPolicy.confirmed(
          EntitlementSnapshot.inactive(
            InactiveReason.expired,
            expiresAt: _expires,
          ),
        ),
        FreeMembership(FreeReason.expired, endedAt: _expires),
      );
      expect(
        MembershipPolicy.confirmed(
          const EntitlementSnapshot.inactive(InactiveReason.revoked),
        ),
        const FreeMembership(FreeReason.revoked),
      );
    });
  });

  group('offline (fromCache)', () {
    test('nothing verified is unknown, never Pro', () {
      expect(
        MembershipPolicy.fromCache(MembershipCache.empty, _verified),
        const UnknownMembership(UnknownReason.neverVerified),
      );
    });

    test('inside the paid period it is cached Pro', () {
      final state = MembershipPolicy.fromCache(
        _cache(activePro(expiresAt: _expires)),
        _expires.subtract(const Duration(microseconds: 1)),
      );
      expect((state as ProMembership).source, MembershipSource.cached);
    });

    test('seven days of offline grace after the paid period, then '
        'verification needed', () {
      final cache = _cache(activePro(expiresAt: _expires));
      final atExpiry = MembershipPolicy.fromCache(cache, _expires);
      expect((atExpiry as ProMembership).source, MembershipSource.offlineGrace);
      expect(atExpiry.graceEndsAt, _expires.add(const Duration(days: 7)));
      final lastMoment = MembershipPolicy.fromCache(
        cache,
        _expires.add(const Duration(days: 7) - const Duration(microseconds: 1)),
      );
      expect(lastMoment.isPro, isTrue);
      expect(
        MembershipPolicy.fromCache(
          cache,
          _expires.add(const Duration(days: 7)),
        ),
        const UnknownMembership(UnknownReason.verificationNeeded),
      );
    });

    test('the grace never overrides a known inactive state', () {
      for (final reason in InactiveReason.values) {
        final state = MembershipPolicy.fromCache(
          _cache(EntitlementSnapshot.inactive(reason, expiresAt: _expires)),
          _expires.add(const Duration(days: 1)),
        );
        expect(state, isA<FreeMembership>(), reason: '$reason');
      }
    });

    test('restarting the app never restarts the grace (fixed end)', () {
      final cache = _cache(activePro(expiresAt: _expires));
      final day3 = _expires.add(const Duration(days: 3));
      final first = MembershipPolicy.fromCache(cache, day3) as ProMembership;
      // A "restart" re-reads the same stored cache later.
      final later = MembershipPolicy.fromCache(
        cache,
        day3.add(const Duration(days: 2)),
      ) as ProMembership;
      expect(later.graceEndsAt, first.graceEndsAt);
    });

    test('an active entitlement without an expiry is due from its '
        'verification (never lifetime)', () {
      final cache = _cache(
        const EntitlementSnapshot.active(
          period: BillingPeriod.monthly,
          expiresAt: null,
          willRenew: true,
        ),
      );
      final state = MembershipPolicy.fromCache(
        cache,
        _verified.add(const Duration(days: 1)),
      );
      expect((state as ProMembership).source, MembershipSource.offlineGrace);
      expect(
        MembershipPolicy.fromCache(
          cache,
          _verified.add(const Duration(days: 8)),
        ),
        isA<UnknownMembership>(),
      );
    });
  });

  group('device clock anomalies', () {
    test('setting the clock back can\'t extend Pro', () {
      final seen = _expires.add(const Duration(days: 10));
      final cache = _cache(activePro(expiresAt: _expires), highWater: seen);
      // The clock is set back to inside the paid period.
      final state = MembershipPolicy.fromCache(
        cache,
        _expires.subtract(const Duration(days: 1)),
      );
      expect(state, const UnknownMembership(UnknownReason.verificationNeeded));
      expect(
        MembershipPolicy.effectiveNow(cache, DateTime.utc(2026, 1, 1)),
        seen,
      );
    });

    test('a clock before the last verification uses the verification '
        'time', () {
      final cache = _cache(activePro(expiresAt: _expires));
      expect(
        MembershipPolicy.effectiveNow(cache, DateTime.utc(2020)),
        _verified,
      );
    });

    test('the high-water mark only moves forward without server time, and '
        'server time resets it', () {
      final far = DateTime.utc(2030);
      final cache = MembershipCache(clockHighWater: far);
      final device = MembershipPolicy.afterVerification(
        cache,
        activePro(expiresAt: _expires),
        deviceNow: _verified,
      );
      expect(device.clockHighWater, far);
      final server = MembershipPolicy.afterVerification(
        cache,
        activePro(expiresAt: _expires),
        deviceNow: far,
        serverTime: _verified,
      );
      expect(server.clockHighWater, _verified);
      expect(server.verification!.verifiedAt, _verified);
    });
  });
}
