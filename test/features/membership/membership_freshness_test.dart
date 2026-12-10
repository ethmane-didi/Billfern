// M4 regression tests (specification 9.4): answers replayed from the
// provider's own cache (RevenueCat's CustomerInfo cache) are never shown
// as fresh confirmations and never replace a newer known state.
import 'dart:ui';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';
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

final DateTime _now = DateTime.utc(2026, 11, 24, 9);
final DateTime _inAMonth = DateTime.utc(2026, 12, 24, 9);
const PurchaseIdentity _guest = PurchaseIdentity.anonymous;

/// The Free reason, or `null` when the membership isn't Free.
FreeReason? _reason(MembershipState state) =>
    state is FreeMembership ? state.reason : null;

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

class _H {
  _H(this.container, this.guest);

  final ProviderContainer container;
  final LocalStore guest;

  MembershipState get membership =>
      container.read(membershipProvider).membership;
}

Future<_H> _harness(FakePurchaseProvider purchases) async {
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
      purchaseProviderProvider.overrideWithValue(purchases),
    ],
  );
  addTearDown(container.dispose);
  container.listen(membershipProvider, (_, _) {});
  await _settle();
  return _H(container, guest);
}

void main() {
  test('a fresh answer is a confirmation', () async {
    final purchases = FakePurchaseProvider()
      ..observedAt = _now.subtract(const Duration(minutes: 1))
      ..customers[_guest] = activePro(expiresAt: _inAMonth);
    final h = await _harness(purchases);
    expect((h.membership as ProMembership).source, MembershipSource.confirmed);
  });

  test('a cached answer is shown as cached, never as confirmed', () async {
    final cachedAt = _now.subtract(const Duration(days: 2));
    final purchases = FakePurchaseProvider()
      ..observedAt = cachedAt
      ..customers[_guest] = activePro(expiresAt: _inAMonth);
    final h = await _harness(purchases);
    final pro = h.membership as ProMembership;
    expect(pro.source, MembershipSource.cached);
    expect(h.guest.membership.cache.verification!.observedAt, cachedAt);
  });

  test(
    'an older cached "active" answer never undoes a known revocation',
    () async {
      final purchases = FakePurchaseProvider()
        ..observedAt = _now
        ..customers[_guest] = EntitlementSnapshot.inactive(
          InactiveReason.revoked,
          expiresAt: _inAMonth,
        );
      final h = await _harness(purchases);
      expect(_reason(h.membership), FreeReason.revoked);

      // RevenueCat replays its cached CustomerInfo from before the refund.
      purchases.push(
        activePro(expiresAt: _inAMonth),
        observedAt: _now.subtract(const Duration(hours: 1)),
      );
      await _settle();
      expect(_reason(h.membership), FreeReason.revoked);
      expect(h.guest.membership.cache.verification!.snapshot.isActive, isFalse);
      expect(h.guest.membership.cache.verification!.observedAt, _now);
    },
  );

  test(
    'a newer answer still replaces the stored one, even when cached',
    () async {
      final purchases = FakePurchaseProvider()
        ..observedAt = _now.subtract(const Duration(days: 3))
        ..customers[_guest] = activePro(expiresAt: _inAMonth);
      final h = await _harness(purchases);
      expect(h.membership.isPro, isTrue);

      purchases.push(
        EntitlementSnapshot.inactive(
          InactiveReason.expired,
          expiresAt: _now.subtract(const Duration(days: 1)),
        ),
        observedAt: _now.subtract(const Duration(days: 2)),
      );
      await _settle();
      expect(_reason(h.membership), FreeReason.expired);
    },
  );

  test('providers without answer times behave as before (fresh)', () async {
    final purchases = FakePurchaseProvider()
      ..customers[_guest] = activePro(expiresAt: _inAMonth);
    final h = await _harness(purchases);
    expect((h.membership as ProMembership).source, MembershipSource.confirmed);
    expect(h.guest.membership.cache.verification!.observedAt, isNull);
  });
}
