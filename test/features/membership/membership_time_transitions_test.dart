// M4 regression tests: time passing while the app stays open. Found on the
// Billfern Simulator (Test Store): a "Confirmed by the store" Pro stayed
// confirmed for hours, past its paid period, because nothing re-evaluated
// the membership until a refresh happened to run. A controllable clock and
// fake timers replace real waiting.
import 'dart:async';
import 'dart:ui';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/membership_policy.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/providers/clock_provider.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart' show preferenceOverrides;
import 'fake_purchase_provider.dart';

const String _alexId = '0a000000-0000-4000-8000-00000000000a';
final PurchaseIdentity _alex = PurchaseIdentity.account(_alexId);
const PurchaseIdentity _guest = PurchaseIdentity.anonymous;

final DateTime _start = DateTime.utc(2026, 11, 24, 9);
final DateTime _inAnHour = _start.add(const Duration(hours: 1));
final DateTime _inAMonth = DateTime.utc(2026, 12, 24, 9);

class _Clock {
  DateTime now = _start;
  DateTime call() => now;
}

class _FakeTimer implements Timer {
  _FakeTimer(this.delay, this.callback);

  final Duration delay;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled && !fired;

  @override
  int get tick => fired ? 1 : 0;
}

class _Timers {
  final List<_FakeTimer> all = [];

  Timer create(Duration delay, void Function() callback) {
    final timer = _FakeTimer(delay, callback);
    all.add(timer);
    return timer;
  }

  List<_FakeTimer> get active => [
    for (final timer in all)
      if (timer.isActive) timer,
  ];

  /// The one pending check (there is never more than one).
  _FakeTimer get pending {
    expect(active, hasLength(1), reason: 'exactly one pending check');
    return active.single;
  }
}

class _H {
  _H(this.container, this.purchases, this.clock, this.timers, this.guest);

  final ProviderContainer container;
  final FakePurchaseProvider purchases;
  final _Clock clock;
  final _Timers timers;
  final LocalStore guest;
  final List<MembershipState> seen = [];

  MembershipView get view => container.read(membershipProvider);
  MembershipState get membership => view.membership;
  MembershipController get controller =>
      container.read(membershipProvider.notifier);

  /// Moves the clock to the pending check's time and fires it, as the
  /// real timer would.
  Future<void> elapsePending() async {
    final timer = timers.pending;
    clock.now = clock.now.add(timer.delay);
    timer.fired = true;
    timer.callback();
    await _settle();
  }

  Future<void> signIn(String email) async {
    final auth = container.read(authControllerProvider.notifier);
    await auth.requestCode(email, createAccount: false);
    await auth.verifyCode(email, '123456');
    await _settle();
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

Future<_H> _harness(FakePurchaseProvider purchases) async {
  final clock = _Clock();
  final timers = _Timers();
  final opener = memoryOpener(clock: clock.call);
  final guest = await opener.open(LocalIdentity.guest);
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(clock.call),
      deviceLocaleProvider.overrideWithValue(const Locale('en', 'US')),
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      connectivitySignalProvider.overrideWithValue(FakeConnectivity()),
      purchaseProviderProvider.overrideWithValue(purchases),
      membershipTimerFactoryProvider.overrideWithValue(timers.create),
    ],
  );
  addTearDown(container.dispose);
  final h = _H(container, purchases, clock, timers, guest);
  container.listen(
    membershipProvider,
    (_, next) => h.seen.add(next.membership),
    fireImmediately: true,
  );
  await _settle();
  return h;
}

MembershipSource? _source(MembershipState state) =>
    state is ProMembership ? state.source : null;

void main() {
  group('a confirmation ages while the app stays open', () {
    test(
      'confirmed becomes cached after 15 minutes, without a request',
      () async {
        final purchases = FakePurchaseProvider()
          ..customers[_guest] = activePro(expiresAt: _inAMonth);
        final h = await _harness(purchases);
        expect(_source(h.membership), MembershipSource.confirmed);
        expect(h.timers.pending.delay, MembershipPolicy.freshness);
        final requests = purchases.calls('customerInfo');

        await h.elapsePending();
        expect(_source(h.membership), MembershipSource.cached);
        expect(h.membership.isPro, isTrue);
        expect(purchases.calls('customerInfo'), requests, reason: 'no polling');
      },
    );

    test('a long paid period is reached in 12-hour steps, with no request '
        'before the boundary', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases);
      final requests = purchases.calls('customerInfo');
      await h.elapsePending(); // freshness → cached
      for (var i = 0; i < 3; i++) {
        expect(h.timers.pending.delay, const Duration(hours: 12));
        await h.elapsePending();
        expect(_source(h.membership), MembershipSource.cached);
      }
      expect(purchases.calls('customerInfo'), requests);
    });

    test('at the end of the paid period the provider is asked once; a '
        'renewal confirms again with the new period', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAnHour);
      final h = await _harness(purchases);
      await h.elapsePending(); // freshness → cached
      expect(h.timers.pending.delay, const Duration(minutes: 45));
      final renewedUntil = _inAnHour.add(const Duration(hours: 1));
      purchases.customers[_guest] = activePro(expiresAt: renewedUntil);
      final requests = purchases.calls('customerInfo');

      await h.elapsePending(); // paid period ends → one request
      expect(purchases.calls('customerInfo'), requests + 1);
      final pro = h.membership as ProMembership;
      expect(pro.source, MembershipSource.confirmed);
      expect(pro.expiresAt, renewedUntil);
    });

    test('an expiry seen at the boundary ends Pro', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAnHour);
      final h = await _harness(purchases);
      await h.elapsePending();
      purchases.customers[_guest] = EntitlementSnapshot.inactive(
        InactiveReason.expired,
        expiresAt: _inAnHour,
      );
      await h.elapsePending();
      expect(
        h.membership,
        FreeMembership(FreeReason.expired, endedAt: _inAnHour),
      );
      expect(h.timers.active, isEmpty, reason: 'nothing changes with time');
    });
  });

  group('failures never keep or extend a confirmation', () {
    test('unreachable at the end of the paid period: offline grace, then '
        'verification needed; never confirmed, few requests', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAnHour);
      final h = await _harness(purchases);
      await h.elapsePending(); // cached
      purchases.failCustomerInfo = PurchaseFailure.network;
      final requests = purchases.calls('customerInfo');
      h.seen.clear();

      await h.elapsePending(); // paid period ends, request fails
      final grace = h.membership as ProMembership;
      expect(grace.source, MembershipSource.offlineGrace);
      expect(
        grace.graceEndsAt,
        _inAnHour.add(MembershipPolicy.offlineGrace),
        reason: 'grace is fixed by the stored expiry',
      );

      var steps = 0;
      while (h.membership is ProMembership && steps < 40) {
        await h.elapsePending();
        steps++;
      }
      expect(
        h.membership,
        const UnknownMembership(UnknownReason.verificationNeeded),
      );
      expect(
        h.clock.now,
        _inAnHour.add(MembershipPolicy.offlineGrace),
        reason: 'not a moment longer than the grace',
      );
      expect(
        h.seen.any((s) => _source(s) == MembershipSource.confirmed),
        isFalse,
      );
      expect(
        purchases.calls('customerInfo') - requests,
        lessThanOrEqualTo(2),
        reason:
            'one request at the end of the paid period, one when the '
            'grace ends; no polling in between',
      );
      expect(h.timers.active, isEmpty);
    });

    test(
      'a stale "active" answer at the boundary never extends the grace',
      () async {
        final purchases = FakePurchaseProvider()
          ..observedAt = _start
          ..customers[_guest] = activePro(expiresAt: _inAnHour);
        final h = await _harness(purchases);
        await h.elapsePending(); // cached
        // The provider replays its cached answer (still "active", produced
        // before the paid period ended).
        await h.elapsePending();
        final pro = h.membership as ProMembership;
        expect(pro.source, MembershipSource.offlineGrace);
        expect(pro.graceEndsAt, _inAnHour.add(MembershipPolicy.offlineGrace));
      },
    );

    test('a failed restore after the paid period shows grace, never the old '
        'confirmation', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAnHour);
      final h = await _harness(purchases);
      expect(_source(h.membership), MembershipSource.confirmed);
      // The app stayed open and no timer ran (for example while
      // suspended); the clock is past the paid period.
      h.clock.now = _inAnHour.add(const Duration(hours: 1));
      purchases.failRestore = PurchaseFailure.storeUnavailable;
      expect(
        await h.controller.restore(),
        const PurchaseActivity.failed(PurchaseFailure.storeUnavailable),
      );
      expect(_source(h.membership), MembershipSource.offlineGrace);
    });

    test('a failed purchase after the freshness window shows cached', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth)
        ..failPurchase = PurchaseFailure.storeUnavailable;
      final h = await _harness(purchases);
      h.clock.now = _start.add(const Duration(hours: 2));
      await h.controller.purchase('yearly');
      expect(_source(h.membership), MembershipSource.cached);
    });

    test('a failed restore while the confirmation is fresh keeps it', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth)
        ..failRestore = PurchaseFailure.network;
      final h = await _harness(purchases);
      h.clock.now = _start.add(const Duration(minutes: 5));
      await h.controller.restore();
      expect(_source(h.membership), MembershipSource.confirmed);
    });

    test('a revocation schedules nothing, and an older "active" answer '
        'never brings Pro back', () async {
      final purchases = FakePurchaseProvider()
        ..observedAt = _start
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases);
      purchases.push(
        EntitlementSnapshot.inactive(
          InactiveReason.revoked,
          expiresAt: _inAMonth,
        ),
        observedAt: _start.add(const Duration(minutes: 1)),
      );
      await _settle();
      expect((h.membership as FreeMembership).reason, FreeReason.revoked);
      expect(h.timers.active, isEmpty);

      purchases.push(activePro(expiresAt: _inAMonth), observedAt: _start);
      await _settle();
      expect((h.membership as FreeMembership).reason, FreeReason.revoked);
      expect(h.timers.active, isEmpty);
    });
  });

  group('identity changes', () {
    test('an identity change cancels the pending check; the old timer '
        'never touches the new account', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAnHour);
      final h = await _harness(purchases);
      final guestCheck = h.timers.pending;

      await h.signIn('alex@example.test');
      expect(guestCheck.cancelled, isTrue);
      expect(purchases.identity, _alex);
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));
      expect(h.timers.active, isEmpty);

      // Even if the old callback ran anyway, it belongs to another
      // generation and changes nothing.
      final requests = purchases.calls('customerInfo');
      h.clock.now = _inAnHour;
      guestCheck.callback();
      await _settle();
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));
      expect(purchases.calls('customerInfo'), requests);
      expect(
        h.guest.membership.cache.verification!.snapshot.expiresAt,
        _inAnHour,
        reason: "the guest's record is untouched",
      );
    });

    test('a late answer for the previous identity schedules nothing for '
        'the new one', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth)
        ..holdCustomerInfo = Completer();
      final h = await _harness(purchases);
      final guestAnswer = purchases.holdCustomerInfo!;
      purchases.holdCustomerInfo = null;
      await h.signIn('alex@example.test');
      guestAnswer.complete();
      await _settle();
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));
      expect(h.seen.any((s) => s.isPro), isFalse);
      expect(h.timers.active, isEmpty);
    });

    test(
      'a rebuild cancels the pending check before scheduling its own',
      () async {
        final purchases = FakePurchaseProvider()
          ..customers[_guest] = activePro(expiresAt: _inAMonth);
        final h = await _harness(purchases);
        final check = h.timers.pending;
        h.container.invalidate(membershipProvider);
        h.container.read(membershipProvider);
        await _settle();
        expect(check.cancelled, isTrue);
        expect(h.timers.pending, isNot(same(check)));
      },
    );
  });

  group('policy', () {
    final verified = MembershipCache(
      verification: VerificationRecord(
        snapshot: activePro(expiresAt: _inAnHour),
        verifiedAt: _start,
        observedAt: _start,
      ),
      clockHighWater: _start,
    );

    test('current: confirmed while fresh, then cached, grace, unknown', () {
      MembershipSource? at(Duration d) =>
          _source(MembershipPolicy.current(verified, _start.add(d)));
      expect(at(Duration.zero), MembershipSource.confirmed);
      expect(at(const Duration(minutes: 14)), MembershipSource.confirmed);
      expect(at(const Duration(minutes: 15)), MembershipSource.cached);
      expect(at(const Duration(hours: 1)), MembershipSource.offlineGrace);
      expect(
        MembershipPolicy.current(
          verified,
          _inAnHour.add(MembershipPolicy.offlineGrace),
        ),
        const UnknownMembership(UnknownReason.verificationNeeded),
      );
    });

    test('a confirmation dated in the future (wrong device clock) is not '
        'fresh', () {
      final future = MembershipCache(
        verification: VerificationRecord(
          snapshot: activePro(expiresAt: _inAMonth),
          verifiedAt: _start,
          observedAt: _start.add(const Duration(hours: 3)),
        ),
      );
      expect(
        _source(MembershipPolicy.current(future, _start)),
        MembershipSource.cached,
      );
    });

    test('nextChange walks the boundaries and stops', () {
      expect(
        MembershipPolicy.nextChange(verified, _start),
        _start.add(MembershipPolicy.freshness),
      );
      expect(
        MembershipPolicy.nextChange(
          verified,
          _start.add(MembershipPolicy.freshness),
        ),
        _inAnHour,
      );
      expect(
        MembershipPolicy.nextChange(verified, _inAnHour),
        _inAnHour.add(MembershipPolicy.offlineGrace),
      );
      expect(
        MembershipPolicy.nextChange(
          verified,
          _inAnHour.add(MembershipPolicy.offlineGrace),
        ),
        isNull,
      );
      expect(
        MembershipPolicy.nextChange(MembershipCache.empty, _start),
        isNull,
      );
    });

    test('setting the clock back never moves a boundary later', () {
      final seen = verified.copyWith(clockHighWater: _inAnHour);
      expect(MembershipPolicy.paidPeriodEnded(seen, _start), isTrue);
      expect(
        _source(MembershipPolicy.current(seen, _start)),
        MembershipSource.offlineGrace,
      );
    });
  });
}
