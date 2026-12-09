import 'package:billfern/features/membership/domain/feature_access.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:flutter_test/flutter_test.dart';

const MembershipState _pro = ProMembership(
  source: MembershipSource.confirmed,
  period: BillingPeriod.monthly,
  expiresAt: null,
  willRenew: true,
);

const List<MembershipState> _proStates = [
  _pro,
  ProMembership(
    source: MembershipSource.cached,
    period: BillingPeriod.yearly,
    expiresAt: null,
    willRenew: false,
  ),
  ProMembership(
    source: MembershipSource.offlineGrace,
    period: BillingPeriod.monthly,
    expiresAt: null,
    willRenew: true,
    billingIssue: BillingIssue.billingRetry,
  ),
];

const List<MembershipState> _freeStates = [
  FreeMembership(FreeReason.neverPurchased),
  FreeMembership(FreeReason.expired),
  FreeMembership(FreeReason.revoked),
  FreeMembership(FreeReason.purchasesUnavailable),
];

const List<MembershipState> _unknownStates = [
  UnknownMembership(UnknownReason.loading),
  UnknownMembership(UnknownReason.neverVerified),
  UnknownMembership(UnknownReason.verificationNeeded),
];

void main() {
  group('the Pro matrix', () {
    test('every Pro feature is allowed for every Pro state (confirmed, '
        'cached, offline grace, cancelled, billing problem)', () {
      for (final state in _proStates) {
        for (final feature in ProFeature.values) {
          expect(
            FeatureAccess.check(feature, state),
            AccessDecision.allowed,
            reason: '$state $feature',
          );
        }
      }
    });

    test('Free states need Pro for every Pro feature', () {
      for (final state in _freeStates) {
        for (final feature in ProFeature.values) {
          final decision = FeatureAccess.check(feature, state);
          expect(decision.isAllowed, isFalse);
          expect(decision.reason, RestrictionReason.requiresPro);
        }
      }
    });

    test('an unverified membership is reported as unverified, not as '
        'Free', () {
      for (final state in _unknownStates) {
        for (final feature in ProFeature.values) {
          expect(
            FeatureAccess.check(feature, state).reason,
            RestrictionReason.membershipUnverified,
          );
        }
      }
    });

    test('sample mode demonstrates every feature for any membership', () {
      for (final state in [..._freeStates, ..._unknownStates]) {
        for (final feature in ProFeature.values) {
          expect(
            FeatureAccess.check(feature, state, sampleMode: true),
            AccessDecision.allowed,
          );
        }
      }
    });

    test('deterministic: the same inputs always give the same answer', () {
      for (final feature in ProFeature.values) {
        final a = FeatureAccess.check(feature, _freeStates.first);
        final b = FeatureAccess.check(feature, _freeStates.first);
        expect(a, b);
        expect(a.hashCode, b.hashCode);
      }
    });
  });

  group('analytics options', () {
    const free = FreeMembership(FreeReason.neverPurchased);

    test('3- and 6-month trends are free; 12 months needs Pro', () {
      expect(FeatureAccess.forTrendPeriod(3), isNull);
      expect(FeatureAccess.forTrendPeriod(6), isNull);
      expect(FeatureAccess.forTrendPeriod(12), ProFeature.twelveMonthTrend);
      expect(
        FeatureAccess.check(ProFeature.twelveMonthTrend, free).reason,
        RestrictionReason.requiresPro,
      );
      expect(
        FeatureAccess.check(
          ProFeature.twelveMonthTrend,
          free,
          sampleMode: true,
        ).isAllowed,
        isTrue,
      );
    });

    test('7- and 30-day upcoming windows are free; 90 days needs Pro', () {
      expect(FeatureAccess.forUpcomingWindow(7), isNull);
      expect(FeatureAccess.forUpcomingWindow(30), isNull);
      expect(FeatureAccess.forUpcomingWindow(90), ProFeature.ninetyDayUpcoming);
      expect(
        FeatureAccess.check(
          ProFeature.ninetyDayUpcoming,
          const UnknownMembership(UnknownReason.loading),
        ).reason,
        RestrictionReason.membershipUnverified,
      );
    });

    test('without the full list only the first suggestion shows', () {
      expect(FeatureAccess.visibleSuggestions(4, full: false), 1);
      expect(FeatureAccess.visibleSuggestions(0, full: false), 0);
      expect(FeatureAccess.visibleSuggestions(1, full: false), 1);
      expect(FeatureAccess.visibleSuggestions(4, full: true), 4);
    });
  });

  test('only Pro states unlock Pro', () {
    for (final state in _proStates) {
      expect(state.isPro, isTrue);
    }
    for (final state in [..._freeStates, ..._unknownStates]) {
      expect(state.isPro, isFalse);
    }
  });
}
