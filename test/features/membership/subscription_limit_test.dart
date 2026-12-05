import 'package:billfern/features/membership/domain/feature_access.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/subscription_limit.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

import '../notifications/notification_fixtures.dart' show rsub;

const MembershipState _free = FreeMembership(FreeReason.neverPurchased);
const MembershipState _pro = ProMembership(
  source: MembershipSource.confirmed,
  period: BillingPeriod.yearly,
  expiresAt: null,
  willRenew: true,
);
const MembershipState _unknown = UnknownMembership(UnknownReason.loading);

List<Subscription> _active(int count, {int from = 1}) => [
  for (var i = from; i < from + count; i++)
    rsub(i, anchor: DateTime(2026, 12, 1)),
];

Subscription _paused(int n) =>
    rsub(n, anchor: DateTime(2026, 12, 1), pausedOn: DateTime(2026, 10, 1));

Subscription _ended(int n) =>
    rsub(n, anchor: DateTime(2026, 12, 1)).end(DateTime(2026, 10, 1));

const Set<LimitAction> _counted = {
  LimitAction.add,
  LimitAction.resume,
  LimitAction.reactivate,
};

LimitDecision _check(
  LimitAction action,
  List<Subscription> subscriptions, {
  MembershipState membership = _free,
  bool sampleMode = false,
}) => SubscriptionLimit.check(
  action,
  subscriptions: subscriptions,
  membership: membership,
  sampleMode: sampleMode,
);

void main() {
  test('only active subscriptions count; paused and ended never do', () {
    final subs = [
      ..._active(3),
      _paused(10),
      _paused(11),
      _ended(12),
      _ended(13),
    ];
    expect(subs.where((s) => s.isPaused), hasLength(2));
    expect(subs.where((s) => s.isEnded), hasLength(2));
    expect(SubscriptionLimit.activeCount(subs), 3);
    expect(SubscriptionLimit.activeCount(const []), 0);
  });

  test('four active: add, resume and reactivate are allowed on Free', () {
    for (final action in _counted) {
      final decision = _check(action, _active(4));
      expect(decision.isAllowed, isTrue, reason: '$action');
      expect(decision.activeCount, 4);
    }
  });

  test('five active: add, resume and reactivate need Pro on Free', () {
    final subs = [..._active(5), _paused(6), _ended(7)];
    for (final action in _counted) {
      final decision = _check(action, subs);
      expect(decision.access.reason, RestrictionReason.requiresPro);
      expect(decision.activeCount, 5);
    }
  });

  test('paused and ended records leave room under the limit', () {
    final subs = [..._active(4), for (var i = 10; i < 20; i++) _paused(i)];
    expect(_check(LimitAction.add, subs).isAllowed, isTrue);
  });

  test('edit, pause, delete and incoming records are never restricted, '
      'even far above the limit', () {
    final subs = _active(12);
    for (final action in LimitAction.values.where(
      (a) => !_counted.contains(a),
    )) {
      for (final membership in [_free, _unknown, _pro]) {
        expect(
          _check(action, subs, membership: membership).isAllowed,
          isTrue,
          reason: '$action $membership',
        );
      }
    }
  });

  test('Pro (any source) is unlimited', () {
    final subs = _active(40);
    for (final source in MembershipSource.values) {
      final pro = ProMembership(
        source: source,
        period: BillingPeriod.monthly,
        expiresAt: null,
        willRenew: false,
      );
      for (final action in _counted) {
        expect(_check(action, subs, membership: pro).isAllowed, isTrue);
      }
    }
  });

  test('an unverified membership is reported as unverified at the '
      'limit, and allowed below it', () {
    expect(
      _check(LimitAction.add, _active(5), membership: _unknown).access.reason,
      RestrictionReason.membershipUnverified,
    );
    expect(
      _check(LimitAction.add, _active(2), membership: _unknown).isAllowed,
      isTrue,
    );
  });

  test('after a downgrade every record stays; only new active ones wait', () {
    final subs = _active(8);
    const expired = FreeMembership(FreeReason.expired);
    expect(_check(LimitAction.add, subs, membership: expired).isAllowed, false);
    expect(_check(LimitAction.edit, subs, membership: expired).isAllowed, true);
    expect(
      _check(LimitAction.pause, subs, membership: expired).isAllowed,
      true,
    );
    expect(
      _check(LimitAction.delete, subs, membership: expired).isAllowed,
      true,
    );
    // The policy is pure: the list is untouched.
    expect(subs, _active(8));
    // Pausing four brings the account back under the limit.
    final paused = [...subs.take(4), for (var i = 5; i <= 8; i++) _paused(i)];
    expect(SubscriptionLimit.activeCount(paused), 4);
    expect(
      _check(LimitAction.add, paused, membership: expired).isAllowed,
      true,
    );
  });

  test('sample mode is never limited', () {
    for (final action in _counted) {
      expect(_check(action, _active(9), sampleMode: true).isAllowed, isTrue);
    }
  });

  test('two quick adds evaluated against the latest list can\'t both pass '
      'the fifth slot', () {
    final subs = _active(4);
    // First add, evaluated inside the serialized write.
    expect(_check(LimitAction.add, subs).isAllowed, isTrue);
    final afterFirst = [...subs, ..._active(1, from: 5)];
    // The second add sees the first one.
    expect(_check(LimitAction.add, afterFirst).isAllowed, isFalse);
  });
}
