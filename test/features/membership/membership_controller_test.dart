import 'dart:async';
import 'dart:ui';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/feature_access.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/membership_policy.dart';
import 'package:billfern/features/membership/domain/subscription_limit.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/membership/presentation/providers/pro_access_providers.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/providers/clock_provider.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart' show preferenceOverrides;
import '../notifications/notification_fixtures.dart' show rsub;
import 'fake_purchase_provider.dart';

const String _alexId = '0a000000-0000-4000-8000-00000000000a';
const String _blairId = '0b000000-0000-4000-8000-00000000000b';
final PurchaseIdentity _alex = PurchaseIdentity.account(_alexId);
final PurchaseIdentity _blair = PurchaseIdentity.account(_blairId);
const PurchaseIdentity _guest = PurchaseIdentity.anonymous;

final DateTime _start = DateTime.utc(2026, 11, 24, 9);
final DateTime _inAMonth = DateTime.utc(2026, 12, 24, 9);

class _Clock {
  DateTime now = _start;
  DateTime call() => now;
}

class _H {
  _H(this.container, this.purchases, this.connectivity, this.guest, this.clock);

  final ProviderContainer container;
  final FakePurchaseProvider? purchases;
  final FakeConnectivity connectivity;
  final LocalStore guest;
  final _Clock clock;
  final List<MembershipState> seen = [];

  MembershipView get view => container.read(membershipProvider);
  MembershipState get membership => view.membership;
  MembershipController get controller =>
      container.read(membershipProvider.notifier);
  LocalStore get store => container.read(activeLocalStoreProvider)!;
  AuthController get auth => container.read(authControllerProvider.notifier);

  Future<void> signIn(String email) async {
    await auth.requestCode(email, createAccount: false);
    await auth.verifyCode(email, '123456');
    await settle();
  }
}

Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

Future<_H> _harness({
  FakePurchaseProvider? purchases,
  DataMode mode = DataMode.personal,
  MembershipCache? guestCache,
  List<Subscription> guestSubscriptions = const [],
  bool settleFirst = true,
}) async {
  final clock = _Clock();
  final opener = memoryOpener(clock: clock.call);
  final guest = await opener.open(LocalIdentity.guest);
  if (guestCache != null) await guest.membership.save(guestCache);
  for (final s in guestSubscriptions) {
    await guest.subscriptions.save(s);
  }
  final connectivity = FakeConnectivity();
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(clock.call),
      deviceLocaleProvider.overrideWithValue(const Locale('en', 'US')),
      ...preferenceOverrides(mode: mode),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      connectivitySignalProvider.overrideWithValue(connectivity),
      if (purchases != null)
        purchaseProviderProvider.overrideWithValue(purchases),
    ],
  );
  addTearDown(container.dispose);
  final h = _H(container, purchases, connectivity, guest, clock);
  container.listen(
    membershipProvider,
    (_, next) => h.seen.add(next.membership),
    fireImmediately: true,
  );
  if (settleFirst) await settle();
  return h;
}

MembershipCache _verified(EntitlementSnapshot snapshot, DateTime at) =>
    MembershipCache(
      verification: VerificationRecord(snapshot: snapshot, verifiedAt: at),
      clockHighWater: at,
    );

void main() {
  group('the production default', () {
    test('without a purchase provider nobody is ever Pro and nothing can '
        'be bought', () async {
      final h = await _harness(
        guestCache: _verified(activePro(expiresAt: _inAMonth), _start),
      );
      expect(
        h.membership,
        const FreeMembership(FreeReason.purchasesUnavailable),
      );
      expect(h.view.purchasesAvailable, isFalse);
      expect(h.seen.any((s) => s.isPro), isFalse);
      expect(
        await h.controller.purchase('monthly'),
        const PurchaseActivity.failed(PurchaseFailure.purchasesUnavailable),
      );
      expect(
        await h.controller.restore(),
        const PurchaseActivity.failed(PurchaseFailure.purchasesUnavailable),
      );
      expect(await h.controller.loadOffers(), isA<OffersUnavailable>());
      await h.controller.refresh();
      expect(h.membership.isPro, isFalse);
      for (final feature in ProFeature.values) {
        expect(
          h.container.read(proFeatureAccessProvider(feature)).reason,
          RestrictionReason.requiresPro,
        );
      }
      expect(h.connectivity.hasListener, isFalse);
    });

    test('UnavailablePurchaseProvider never answers with a membership', () {
      const provider = UnavailablePurchaseProvider();
      expect(provider.isAvailable, isFalse);
      expect(
        provider.customerInfo(),
        throwsA(isA<PurchaseProviderException>()),
      );
      expect(
        provider.purchase('yearly'),
        throwsA(isA<PurchaseProviderException>()),
      );
      expect(provider.restore(), throwsA(isA<PurchaseProviderException>()));
    });

    test('the development override is off by default and parses only '
        'known values', () {
      expect(MembershipDebugOverride.fromEnvironment(), isNull);
      expect(MembershipDebugOverride.parse(''), isNull);
      expect(MembershipDebugOverride.parse('PRO'), isNull);
      expect(MembershipDebugOverride.parse('lifetime'), isNull);
      expect(MembershipDebugOverride.parse('pro')!.isPro, isTrue);
      expect(MembershipDebugOverride.parse('free')!.isPro, isFalse);
      expect(
        MembershipDebugOverride.parse('expired'),
        const FreeMembership(FreeReason.expired),
      );
      expect(
        MembershipDebugOverride.parse('unknown'),
        isA<UnknownMembership>(),
      );
    });

    test('purchase identities never expose the account id', () {
      expect(_alex.toString(), isNot(contains(_alexId)));
      expect(_alex.userId, _alexId);
      expect(_guest.isAnonymous, isTrue);
      expect(
        () => PurchaseIdentity.account('alex@example.test'),
        throwsArgumentError,
      );
    });
  });

  group('initialization', () {
    test('a guest is verified with the anonymous identity and the answer '
        'is stored in the guest file', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      expect(purchases.identity, _guest);
      expect(purchases.log.take(2), ['initialize', 'identify']);
      final pro = h.membership as ProMembership;
      expect(pro.source, MembershipSource.confirmed);
      expect(h.view.verification, VerificationStatus.idle);
      expect(h.guest.membership.cache.verification!.snapshot.isActive, true);
    });

    test('never verified and the provider is unreachable: unknown, never '
        'Pro', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth)
        ..failCustomerInfo = PurchaseFailure.network;
      final h = await _harness(purchases: purchases);
      expect(
        h.membership,
        const UnknownMembership(UnknownReason.neverVerified),
      );
      expect(h.view.verification, VerificationStatus.failed);
      expect(h.view.lastFailure, PurchaseFailure.network);
      expect(h.seen.any((s) => s.isPro), isFalse);
    });

    test('initialization and identification failures fall back to the '
        'stored verification', () async {
      for (final fail in ['initialize', 'identify']) {
        final purchases = FakePurchaseProvider()
          ..failInitialize = fail == 'initialize'
              ? PurchaseFailure.storeUnavailable
              : null
          ..failIdentify = fail == 'identify' ? PurchaseFailure.network : null;
        final h = await _harness(
          purchases: purchases,
          guestCache: _verified(activePro(expiresAt: _inAMonth), _start),
        );
        expect(
          (h.membership as ProMembership).source,
          MembershipSource.cached,
          reason: fail,
        );
        expect(h.view.verification, VerificationStatus.failed);
        expect(purchases.calls('customerInfo'), 0);
      }
    });

    test('before the provider answers, the identity\'s own cache is shown '
        '(loading when there is none)', () async {
      final empty = FakePurchaseProvider()..holdCustomerInfo = Completer();
      final h1 = await _harness(purchases: empty);
      expect(h1.membership, const UnknownMembership(UnknownReason.loading));
      expect(h1.view.verification, VerificationStatus.refreshing);
      empty.holdCustomerInfo!.complete();
      await settle();
      expect(h1.membership, const FreeMembership(FreeReason.neverPurchased));

      final held = FakePurchaseProvider()..holdCustomerInfo = Completer();
      final h2 = await _harness(
        purchases: held,
        guestCache: _verified(activePro(expiresAt: _inAMonth), _start),
      );
      expect((h2.membership as ProMembership).source, MembershipSource.cached);
      held.holdCustomerInfo!.complete();
      await settle();
    });

    test('an unexpected error is reported as unknown, never thrown', () async {
      final purchases = _ThrowingProvider();
      final h = await _harness(purchases: purchases);
      expect(
        h.membership,
        const UnknownMembership(UnknownReason.neverVerified),
      );
      expect(h.view.lastFailure, PurchaseFailure.unknown);
    });
  });

  group('offline start-up', () {
    Future<_H> offline(MembershipCache cache, {DateTime? now}) async {
      final purchases = FakePurchaseProvider()
        ..failCustomerInfo = PurchaseFailure.network;
      final h = await _harness(
        purchases: purchases,
        guestCache: cache,
        settleFirst: false,
      );
      if (now != null) h.clock.now = now;
      h.container.invalidate(membershipProvider);
      await settle();
      return h;
    }

    test('cached Pro inside the paid period', () async {
      final h = await offline(
        _verified(activePro(expiresAt: _inAMonth), _start),
        now: _start.add(const Duration(days: 10)),
      );
      expect((h.membership as ProMembership).source, MembershipSource.cached);
    });

    test('offline grace for seven days after the paid period, then '
        'verification needed; records untouched', () async {
      final sub = rsub(1, anchor: DateTime(2026, 12, 1));
      final purchases = FakePurchaseProvider()
        ..failCustomerInfo = PurchaseFailure.network;
      final h = await _harness(
        purchases: purchases,
        guestCache: _verified(activePro(expiresAt: _inAMonth), _start),
        guestSubscriptions: [sub],
      );
      h.clock.now = _inAMonth.add(const Duration(days: 2));
      await h.controller.refresh();
      await settle();
      final grace = h.membership as ProMembership;
      expect(grace.source, MembershipSource.offlineGrace);
      expect(grace.graceEndsAt, _inAMonth.add(const Duration(days: 7)));

      h.clock.now = _inAMonth.add(const Duration(days: 7));
      await h.controller.refresh();
      await settle();
      expect(
        h.membership,
        const UnknownMembership(UnknownReason.verificationNeeded),
      );
      expect(h.guest.subscriptions.fetchAll(), [sub]);
      expect(h.guest.subscriptions.fetchEnded(), isEmpty);
      expect(
        h.container.read(proFeatureAccessProvider(ProFeature.budget)).reason,
        RestrictionReason.membershipUnverified,
      );
    });

    test('a restart never restarts the grace, and setting the clock back '
        'never extends it', () async {
      final purchases = FakePurchaseProvider()
        ..failCustomerInfo = PurchaseFailure.network;
      final h = await _harness(
        purchases: purchases,
        guestCache: _verified(activePro(expiresAt: _inAMonth), _start),
      );
      h.clock.now = _inAMonth.add(const Duration(days: 8));
      await h.controller.refresh();
      await settle();
      expect(h.membership, isA<UnknownMembership>());

      // "Restart" with the clock set back into the paid period.
      h.clock.now = _start.add(const Duration(days: 1));
      h.container.invalidate(membershipProvider);
      await settle();
      expect(h.membership, isA<UnknownMembership>());
      expect(
        h.guest.membership.cache.clockHighWater,
        _inAMonth.add(const Duration(days: 8)),
      );
    });

    test('a known revocation or expiry is never overridden by the '
        'grace', () async {
      for (final reason in [InactiveReason.revoked, InactiveReason.expired]) {
        final h = await offline(
          _verified(
            EntitlementSnapshot.inactive(reason, expiresAt: _start),
            _start,
          ),
          now: _start.add(const Duration(days: 1)),
        );
        expect(h.membership, isA<FreeMembership>(), reason: '$reason');
        expect(h.membership.isPro, isFalse);
      }
    });

    test('connectivity returning refreshes (offline → online only)', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth)
        ..failCustomerInfo = PurchaseFailure.network;
      final h = await _harness(purchases: purchases);
      expect(h.membership, isA<UnknownMembership>());
      final before = purchases.calls('customerInfo');

      // The current state on listen is not a transition.
      h.connectivity.emit(true);
      await settle();
      expect(purchases.calls('customerInfo'), before);

      purchases.failCustomerInfo = null;
      h.connectivity.emit(false);
      await settle();
      expect(purchases.calls('customerInfo'), before);
      h.connectivity.emit(true);
      await settle();
      expect(purchases.calls('customerInfo'), before + 1);
      expect(h.membership.isPro, isTrue);
    });

    test('resume refreshes and picks up an expiry', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      expect(h.membership.isPro, isTrue);
      purchases.customers[_guest] = EntitlementSnapshot.inactive(
        InactiveReason.expired,
        expiresAt: _inAMonth,
      );
      await h.controller.onResume();
      await settle();
      expect(
        h.membership,
        FreeMembership(FreeReason.expired, endedAt: _inAMonth),
      );
    });

    test('quick refreshes are coalesced', () async {
      final purchases = FakePurchaseProvider();
      final h = await _harness(purchases: purchases);
      final before = purchases.calls('customerInfo');
      unawaited(h.controller.refresh());
      unawaited(h.controller.refresh());
      unawaited(h.controller.onResume());
      await settle();
      expect(purchases.calls('customerInfo'), before + 1);
    });
  });

  group('identity isolation', () {
    test('signing in never shows the guest\'s Pro, even briefly, and the '
        'account is verified with its own id', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      expect(h.membership.isPro, isTrue);
      h.seen.clear();
      purchases.holdCustomerInfo = Completer();
      final auth = h.auth;
      await auth.requestCode('alex@example.test', createAccount: false);
      await auth.verifyCode('alex@example.test', '123456');
      expect(h.membership, const UnknownMembership(UnknownReason.loading));
      purchases.holdCustomerInfo!.complete();
      purchases.holdCustomerInfo = null;
      await settle();
      expect(purchases.identity, _alex);
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));
      expect(h.seen.any((s) => s.isPro), isFalse, reason: '${h.seen}');
    });

    test('a slow answer for the previous identity is dropped, never stored '
        'or shown', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth)
        ..holdCustomerInfo = Completer();
      final h = await _harness(purchases: purchases);
      expect(h.membership, const UnknownMembership(UnknownReason.loading));
      final guestAnswer = purchases.holdCustomerInfo!;
      purchases.holdCustomerInfo = null;
      final auth = h.auth;
      await auth.requestCode('alex@example.test', createAccount: false);
      await auth.verifyCode('alex@example.test', '123456');
      guestAnswer.complete();
      await settle();
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));
      expect(h.seen.any((s) => s.isPro), isFalse);
      expect(h.store.membership.cache.verification!.snapshot.isActive, false);
      expect(
        h.guest.membership.cache.verification,
        isNull,
        reason: 'the stale answer is not stored either',
      );
    });

    test('each account keeps its own verification in its own file; signing '
        'out never shows the account\'s Pro to the guest', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_alex] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      await h.signIn('alex@example.test');
      expect(h.membership.isPro, isTrue);
      expect(h.store.identity, LocalIdentity.account(_alexId));
      expect(h.store.membership.cache.verification!.snapshot.isActive, true);
      expect(h.guest.membership.cache.verification!.snapshot.isActive, false);

      h.seen.clear();
      purchases.failCustomerInfo = PurchaseFailure.network;
      await h.auth.signOut();
      await settle();
      expect(purchases.identity, _guest);
      expect(h.membership, isA<FreeMembership>(), reason: 'guest cache');
      expect(h.seen.any((s) => s.isPro), isFalse);

      // Another account on the same device, offline: never Alex's cache.
      await h.signIn('blair@example.test');
      expect(purchases.identity, _blair);
      expect(
        h.membership,
        const UnknownMembership(UnknownReason.neverVerified),
      );
      expect(h.seen.any((s) => s.isPro), isFalse);

      // Back to Alex, offline: Alex's own cache applies.
      await h.auth.signOut();
      await settle();
      await h.signIn('alex@example.test');
      expect((h.membership as ProMembership).source, MembershipSource.cached);
    });

    test('a purchase that outlives an identity switch never grants Pro to '
        'the new identity', () async {
      final purchases = FakePurchaseProvider()..holdPurchase = Completer();
      purchases.onPurchase = (who) {
        purchases.customers[who] = activePro(expiresAt: _inAMonth);
        return PurchaseCompleted(purchases.infoFor(who));
      };
      final h = await _harness(purchases: purchases);
      final purchase = h.controller.purchase('monthly');
      expect(h.view.activity, PurchaseActivity.purchasing);
      final auth = h.auth;
      await auth.requestCode('alex@example.test', createAccount: false);
      await auth.verifyCode('alex@example.test', '123456');
      expect(h.view.activity, PurchaseActivity.idle);
      purchases.holdPurchase!.complete();
      purchases.holdPurchase = null;
      await purchase;
      await settle();
      expect(purchases.customers[_guest]?.isActive, isTrue);
      expect(purchases.identity, _alex);
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));
      expect(h.store.membership.cache.verification!.snapshot.isActive, false);
    });

    test('erasing this device removes the stored verification', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_alex] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      await h.signIn('alex@example.test');
      expect(h.membership.isPro, isTrue);
      purchases.failCustomerInfo = PurchaseFailure.network;
      await h.auth.eraseThisDevice();
      await settle();
      expect(h.store.identity, LocalIdentity.account(_alexId));
      expect(h.store.membership.cache.verification, isNull);
      expect(
        h.membership,
        const UnknownMembership(UnknownReason.neverVerified),
      );
    });
  });

  group('purchases and restores', () {
    test(
      'a completed purchase with an active entitlement unlocks Pro',
      () async {
        for (final period in BillingPeriod.values) {
          final purchases = FakePurchaseProvider();
          purchases.onPurchase = (who) {
            purchases.customers[who] = activePro(
              period: period,
              expiresAt: _inAMonth,
            );
            return PurchaseCompleted(purchases.infoFor(who));
          };
          final h = await _harness(purchases: purchases);
          expect(h.membership.isPro, isFalse);
          expect(
            await h.controller.purchase(period.name),
            PurchaseActivity.idle,
          );
          final pro = h.membership as ProMembership;
          expect(pro.period, period);
          expect(pro.source, MembershipSource.confirmed);
          expect(
            h.guest.membership.cache.verification!.snapshot.isActive,
            true,
          );
        }
      },
    );

    test('pending purchases never unlock Pro', () async {
      final purchases = FakePurchaseProvider()
        ..onPurchase = (_) => const PurchasePending();
      final h = await _harness(purchases: purchases);
      expect(await h.controller.purchase('yearly'), PurchaseActivity.pending);
      expect(h.view.activity, PurchaseActivity.pending);
      expect(h.membership.isPro, isFalse);

      // Completed by the store but not yet active: still pending.
      purchases.onPurchase = (who) => PurchaseCompleted(purchases.infoFor(who));
      expect(await h.controller.purchase('yearly'), PurchaseActivity.pending);
      expect(h.membership.isPro, isFalse);

      // The store confirms the payment later.
      purchases.push(activePro(expiresAt: _inAMonth));
      await settle();
      expect(h.membership.isPro, isTrue);
    });

    group('a pending purchase', () {
      Future<(_H, FakePurchaseProvider)> pending() async {
        final purchases = FakePurchaseProvider()
          ..onPurchase = (_) => const PurchasePending();
        final h = await _harness(purchases: purchases);
        await h.controller.purchase('yearly');
        expect(h.view.activity, PurchaseActivity.pending);
        return (h, purchases);
      }

      test('ends when a later approval is verified', () async {
        final (h, purchases) = await pending();
        purchases.push(activePro(expiresAt: _inAMonth));
        await settle();
        expect(h.membership.isPro, isTrue);
        expect(h.view.activity, PurchaseActivity.idle);
      });

      test('ends when the approval is found on resume', () async {
        final (h, purchases) = await pending();
        purchases.customers[_guest] = activePro(expiresAt: _inAMonth);
        await h.controller.onResume();
        expect(h.membership.isPro, isTrue);
        expect(h.view.activity, PurchaseActivity.idle);
      });

      test('stays while it may still be approved, and never unlocks Pro, '
          'online or offline', () async {
        final (h, purchases) = await pending();
        h.clock.now = _start.add(const Duration(hours: 23));
        await h.controller.refresh();
        expect(h.view.activity, PurchaseActivity.pending);
        expect(h.membership.isPro, isFalse);
        purchases.failCustomerInfo = PurchaseFailure.network;
        await h.controller.refresh();
        expect(h.view.activity, PurchaseActivity.pending);
        expect(h.seen.any((s) => s.isPro), isFalse);
      });

      test(
        'is cleared without Pro once it is too old to be approved',
        () async {
          final (h, _) = await pending();
          h.clock.now = _start.add(MembershipController.pendingLifetime);
          await h.controller.refresh();
          expect(h.view.activity, PurchaseActivity.idle);
          expect(h.membership.isPro, isFalse);
        },
      );

      test('can be followed by a new attempt; cancelling that one clears the '
          'message and a late approval still counts', () async {
        final (h, purchases) = await pending();
        purchases.onPurchase = null; // The store sheet is cancelled.
        expect(await h.controller.purchase('yearly'), PurchaseActivity.idle);
        expect(purchases.calls('purchase'), 2);
        expect(h.view.activity, PurchaseActivity.idle);
        expect(h.membership.isPro, isFalse);
        purchases.push(activePro(expiresAt: _inAMonth));
        await settle();
        expect(h.membership.isPro, isTrue);
      });

      test('is not carried over to another identity', () async {
        final (h, _) = await pending();
        await h.signIn('alex@example.test');
        expect(h.view.activity, PurchaseActivity.idle);
        expect(h.membership.isPro, isFalse);
      });
    });

    test('a cancelled purchase never revokes an existing membership', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      final before = h.membership;
      expect(before.isPro, isTrue);
      expect(await h.controller.purchase('yearly'), PurchaseActivity.idle);
      expect(h.membership, before);
    });

    test(
      'a failed purchase reports the failure and changes nothing else',
      () async {
        final purchases = FakePurchaseProvider()
          ..customers[_guest] = activePro(expiresAt: _inAMonth)
          ..failPurchase = PurchaseFailure.notAllowed;
        final h = await _harness(purchases: purchases);
        final before = h.membership;
        expect(
          await h.controller.purchase('monthly'),
          const PurchaseActivity.failed(PurchaseFailure.notAllowed),
        );
        expect(h.membership, before);
        expect(h.guest.membership.cache.verification!.snapshot.isActive, true);
      },
    );

    test('one operation at a time', () async {
      final purchases = FakePurchaseProvider()..holdPurchase = Completer();
      final h = await _harness(purchases: purchases);
      final first = h.controller.purchase('monthly');
      expect(
        await h.controller.purchase('yearly'),
        PurchaseActivity.purchasing,
      );
      expect(await h.controller.restore(), PurchaseActivity.purchasing);
      purchases.holdPurchase!.complete();
      await first;
      expect(purchases.calls('purchase'), 1);
      expect(purchases.calls('restore'), 0);
    });

    test('restore: restored, nothing to restore, failed', () async {
      final purchases = FakePurchaseProvider();
      final h = await _harness(purchases: purchases);
      expect(
        await h.controller.restore(),
        const PurchaseActivity.restored(RestoreOutcome.nothingToRestore),
      );
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));

      purchases.customers[_guest] = activePro(expiresAt: _inAMonth);
      expect(
        await h.controller.restore(),
        const PurchaseActivity.restored(RestoreOutcome.restored),
      );
      expect(h.membership.isPro, isTrue);

      purchases.failRestore = PurchaseFailure.network;
      expect(
        await h.controller.restore(),
        const PurchaseActivity.failed(PurchaseFailure.network),
      );
      expect(
        h.membership.isPro,
        isTrue,
        reason:
            'a failed restore revokes '
            'nothing',
      );
    });

    test(
      'offers come from the provider; failures give an empty list',
      () async {
        const offer = MembershipOffer(
          id: 'yearly',
          period: BillingPeriod.yearly,
          priceLabel: '€19.99',
          priceMicros: 19990000,
          currencyCode: 'EUR',
        );
        final purchases = FakePurchaseProvider()..offerList = const [offer];
        final h = await _harness(purchases: purchases);
        final result = await h.controller.loadOffers();
        expect((result as OffersLoaded).offers, [offer]);
      },
    );
  });

  group('provider updates', () {
    test('a refund or revocation ends Pro immediately and is remembered '
        'offline', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      expect(h.membership.isPro, isTrue);
      purchases.push(
        const EntitlementSnapshot.inactive(InactiveReason.revoked),
      );
      await settle();
      expect(h.membership, const FreeMembership(FreeReason.revoked));

      purchases.failCustomerInfo = PurchaseFailure.network;
      h.container.invalidate(membershipProvider);
      await settle();
      expect(h.membership, const FreeMembership(FreeReason.revoked));
    });

    test('cancellation and billing problems keep Pro and are shown', () async {
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases);
      purchases.push(
        activePro(
          expiresAt: _inAMonth,
          willRenew: false,
          billingIssue: BillingIssue.billingRetry,
        ),
      );
      await settle();
      final pro = h.membership as ProMembership;
      expect(pro.isCancelled, isTrue);
      expect(pro.billingIssue, BillingIssue.billingRetry);
    });

    test('server time resets the clock high-water mark', () async {
      final server = DateTime.utc(2026, 11, 24, 8);
      final purchases = FakePurchaseProvider(serverTime: server)
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(
        purchases: purchases,
        guestCache: MembershipCache(clockHighWater: DateTime.utc(2030)),
      );
      expect(h.membership.isPro, isTrue);
      expect(h.guest.membership.cache.clockHighWater, server);
      expect(h.guest.membership.cache.verification!.verifiedAt, server);
    });
  });

  group('access and the free limit (not enforced)', () {
    List<Subscription> five() => [
      for (var i = 1; i <= 5; i++) rsub(i, anchor: DateTime(2026, 12, 1)),
    ];

    test('the limit counts the identity\'s active personal subscriptions '
        'and follows the membership', () async {
      final purchases = FakePurchaseProvider();
      final h = await _harness(
        purchases: purchases,
        guestSubscriptions: [
          ...five().take(4),
          rsub(9, anchor: DateTime(2026, 12, 1), pausedOn: DateTime(2026, 10)),
        ],
      );
      h.container.read(subscriptionsProvider);
      var decision = h.container.read(
        subscriptionLimitProvider(LimitAction.add),
      );
      expect(decision.activeCount, 4);
      expect(decision.isAllowed, isTrue);

      await h.container
          .read(subscriptionsProvider.notifier)
          .add(rsub(5, anchor: DateTime(2026, 12, 1)));
      decision = h.container.read(subscriptionLimitProvider(LimitAction.add));
      expect(decision.activeCount, 5);
      expect(decision.access.reason, RestrictionReason.requiresPro);
      expect(
        h.container.read(subscriptionLimitProvider(LimitAction.edit)).isAllowed,
        isTrue,
      );

      purchases.customers[_guest] = activePro(expiresAt: _inAMonth);
      await h.controller.refresh();
      await settle();
      expect(
        h.container.read(subscriptionLimitProvider(LimitAction.add)).isAllowed,
        isTrue,
      );
      // Nothing was changed by any of this.
      expect(h.guest.subscriptions.fetchAll(), hasLength(5 + 1));
    });

    test('sample mode demonstrates everything and never counts towards the '
        'limit', () async {
      final h = await _harness(
        purchases: FakePurchaseProvider(),
        mode: DataMode.sample,
        guestSubscriptions: five(),
      );
      expect(h.membership, const FreeMembership(FreeReason.neverPurchased));
      for (final feature in ProFeature.values) {
        expect(
          h.container.read(proFeatureAccessProvider(feature)).isAllowed,
          isTrue,
        );
      }
      expect(
        h.container.read(subscriptionLimitProvider(LimitAction.add)).isAllowed,
        isTrue,
      );
    });

    test('membership changes never touch subscriptions', () async {
      final subs = five();
      final purchases = FakePurchaseProvider()
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases: purchases, guestSubscriptions: subs);
      purchases.push(
        EntitlementSnapshot.inactive(InactiveReason.expired, expiresAt: _start),
      );
      await settle();
      expect(h.membership.isPro, isFalse);
      expect(h.guest.subscriptions.fetchAll(), unorderedEquals(subs));
      expect(h.guest.subscriptions.fetchEnded(), isEmpty);
    });
  });
}

/// Throws something that isn't a [PurchaseProviderException].
class _ThrowingProvider extends FakePurchaseProvider {
  @override
  Future<CustomerInfo> customerInfo({bool refresh = false}) async =>
      throw StateError('boom');
}
