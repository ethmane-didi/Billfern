import 'dart:ui';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/membership_policy.dart';
import 'package:billfern/features/membership/presentation/membership_copy.dart';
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
const String _blairId = '0b000000-0000-4000-8000-00000000000b';
final PurchaseIdentity _alex = PurchaseIdentity.account(_alexId);
final PurchaseIdentity _blair = PurchaseIdentity.account(_blairId);
final DateTime _now = DateTime.utc(2026, 11, 24, 9);

EntitlementSnapshot _pro({bool sandbox = false}) => EntitlementSnapshot.active(
  period: BillingPeriod.yearly,
  expiresAt: DateTime.utc(2027, 11, 24),
  willRenew: true,
  isSandbox: sandbox,
);

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

class _H {
  _H(this.container, this.purchases, this.guest);

  final ProviderContainer container;
  final FakePurchaseProvider purchases;
  final LocalStore guest;
  final List<MembershipView> seen = [];

  MembershipView get view => container.read(membershipProvider);
  MembershipController get controller =>
      container.read(membershipProvider.notifier);
  AuthController get auth => container.read(authControllerProvider.notifier);
  LocalStore get store => container.read(activeLocalStoreProvider)!;

  Future<void> signIn(String email) async {
    await auth.requestCode(email, createAccount: false);
    await auth.verifyCode(email, '123456');
    await _settle();
  }
}

Future<_H> _harness({FakePurchaseProvider? purchases}) async {
  final provider =
      purchases ?? (FakePurchaseProvider()..accountRequired = true);
  final opener = memoryOpener(clock: () => _now);
  final guest = await opener.open(LocalIdentity.guest);
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => _now),
      deviceLocaleProvider.overrideWithValue(const Locale('en', 'US')),
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      connectivitySignalProvider.overrideWithValue(FakeConnectivity()),
      purchaseProviderProvider.overrideWithValue(provider),
    ],
  );
  addTearDown(container.dispose);
  final h = _H(container, provider, guest);
  container.listen(
    membershipProvider,
    (_, next) => h.seen.add(next),
    fireImmediately: true,
  );
  await _settle();
  return h;
}

void main() {
  group('case 1: a guest uses Free', () {
    test(
      'is Free with the account requirement and is never looked up',
      () async {
        final h = await _harness();
        expect(
          h.view.membership,
          const FreeMembership(FreeReason.accountRequired),
        );
        expect(h.view.requiresSignIn, isTrue);
        expect(h.view.purchasesAvailable, isTrue);
        expect(h.purchases.log, isEmpty, reason: 'no customer record');
        await h.controller.refresh();
        await h.controller.onResume();
        expect(h.purchases.log, isEmpty);
      },
    );

    test('free features need nothing: no Pro, no unknown state', () async {
      final h = await _harness();
      expect(h.view.membership.isPro, isFalse);
      expect(h.view.membership, isA<FreeMembership>());
      expect(
        MembershipCopy.status(h.view.membership),
        contains('Sign in to upgrade'),
      );
    });
  });

  group('case 2: a guest starts a purchase', () {
    test('purchase and restore never reach the provider', () async {
      final h = await _harness();
      expect(
        await h.controller.purchase('yearly'),
        const PurchaseActivity.failed(PurchaseFailure.accountRequired),
      );
      expect(
        await h.controller.restore(),
        const PurchaseActivity.failed(PurchaseFailure.accountRequired),
      );
      expect(h.purchases.calls('purchase'), 0);
      expect(h.purchases.calls('restore'), 0);
      expect(await h.controller.managementUrl(), isNull);
    });

    test('plans can still be shown to a guest', () async {
      final h = await _harness();
      h.purchases.offerList = const [
        MembershipOffer(
          id: 'yearly',
          period: BillingPeriod.yearly,
          priceLabel: '€19.99',
          priceMicros: 19990000,
          currencyCode: 'EUR',
        ),
      ];
      final offers = await h.controller.loadOffers();
      expect((offers as OffersLoaded).offers.single.id, 'yearly');
      expect(h.purchases.calls('customerInfo'), 0);
    });

    test('signing in never starts a purchase', () async {
      final h = await _harness();
      await h.signIn('alex@example.test');
      expect(h.purchases.calls('purchase'), 0);
      expect(h.view.activity, PurchaseActivity.idle);
    });
  });

  group('cases 3 and 4: signing in loads the account\'s own membership', () {
    test('an account without Pro is Free; with Pro it is Pro', () async {
      final h = await _harness();
      h.purchases.customers[_blair] = _pro();
      await h.signIn('alex@example.test');
      expect(h.purchases.identity, _alex);
      expect(h.view.requiresSignIn, isFalse);
      expect(
        h.view.membership,
        const FreeMembership(FreeReason.neverPurchased),
      );
      await h.auth.signOut();
      await _settle();
      await h.signIn('blair@example.test');
      expect(h.view.membership, isA<ProMembership>());
    });

    test('a guest\'s cache is never merged into the account', () async {
      final h = await _harness();
      await h.guest.membership.save(
        MembershipPolicy.afterVerification(
          const MembershipCache(),
          _pro(),
          deviceNow: _now,
        ),
      );
      await h.signIn('alex@example.test');
      expect(h.view.membership.isPro, isFalse);
      expect(h.store.membership.cache.verification!.snapshot.isActive, isFalse);
    });
  });

  group('case 6: several accounts on one device', () {
    test(
      'signing out never leaves the previous account\'s Pro on screen',
      () async {
        final h = await _harness();
        h.purchases.customers[_alex] = _pro();
        await h.signIn('alex@example.test');
        expect(h.view.membership.isPro, isTrue);
        h.seen.clear();
        await h.auth.signOut();
        await _settle();
        expect(
          h.view.membership,
          const FreeMembership(FreeReason.accountRequired),
        );
        expect(h.seen.map((v) => v.membership.isPro), everyElement(isFalse));
        await h.signIn('blair@example.test');
        expect(h.view.membership.isPro, isFalse);
      },
    );
  });

  group('case 7: a store purchase owned by another account', () {
    test('restore reports it and changes nothing', () async {
      final h = await _harness();
      await h.signIn('alex@example.test');
      h.purchases.failRestore = PurchaseFailure.ownedByAnotherAccount;
      final activity = await h.controller.restore();
      expect(activity.failure, PurchaseFailure.ownedByAnotherAccount);
      expect(h.view.membership.isPro, isFalse);
      expect(
        MembershipCopy.activity(h.view.activity),
        MembershipCopy.ownedElsewhere,
      );
    });

    test('a purchase attempt reports it too', () async {
      final h = await _harness();
      await h.signIn('alex@example.test');
      h.purchases.failPurchase = PurchaseFailure.ownedByAnotherAccount;
      final activity = await h.controller.purchase('yearly');
      expect(activity.failure, PurchaseFailure.ownedByAnotherAccount);
    });
  });

  group('case 5 and 8: another device, reinstalling', () {
    test('signing in on a fresh install loads the account\'s Pro; restore '
        'is available', () async {
      final h = await _harness();
      h.purchases.customers[_alex] = _pro();
      await h.signIn('alex@example.test');
      expect(h.view.membership, isA<ProMembership>());
      final activity = await h.controller.restore();
      expect(activity.lastRestore, RestoreOutcome.restored);
    });
  });

  group('environments', () {
    test('Test Store and sandbox purchases are labelled', () async {
      final purchases = FakePurchaseProvider()
        ..accountRequired = true
        ..billingEnvironment = BillingEnvironment.testStore;
      final h = await _harness(purchases: purchases);
      expect(h.view.environment, BillingEnvironment.testStore);
      expect(MembershipCopy.environmentLabel(h.view), MembershipCopy.testStore);

      final store = FakePurchaseProvider()..accountRequired = true;
      store.customers[_alex] = _pro(sandbox: true);
      final s = await _harness(purchases: store);
      await s.signIn('alex@example.test');
      expect(MembershipCopy.environmentLabel(s.view), MembershipCopy.sandbox);
      store.customers[_alex] = _pro();
      await s.controller.refresh();
      await _settle();
      expect(MembershipCopy.environmentLabel(s.view), isNull);
    });

    test('a sandbox verification survives a restart in the cache', () async {
      final h = await _harness();
      h.purchases.customers[_alex] = _pro(sandbox: true);
      await h.signIn('alex@example.test');
      final cached = MembershipPolicy.fromCache(h.store.membership.cache, _now);
      expect((cached as ProMembership).isSandbox, isTrue);
    });
  });
}
