import 'package:billfern/features/account/domain/auth_models.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/app_preference_store.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/data/pending_erasures.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';
import '../../helpers/flaky_opener.dart';

const String _email = 'alex@example.test';
const String _alexId = '0a000000-0000-4000-8000-00000000000a';
final LocalIdentity _alex = LocalIdentity.account(_alexId);

Subscription _sub(String id) => Subscription(
  id: id,
  name: 'Netflix',
  plan: 'Standard',
  priceMinor: 1549,
  currencyCode: 'USD',
  billingCycle: BillingCycle.monthly,
  category: SubscriptionCategory.entertainment,
  startedOn: DateTime(2026, 1, 1),
);

typedef _Setup = ({
  ProviderContainer container,
  FakeAuthRepository auth,
  FlakyOpener opener,
});

/// A container wired like `main`, with in-memory databases that can be
/// made to refuse deletion.
Future<_Setup> _app({List<Subscription> guestSeed = const []}) async {
  final opener = FlakyOpener(memoryOpener(clock: () => fixedNow));
  final guest = await opener.open(LocalIdentity.guest);
  for (final s in guestSeed) {
    await guest.subscriptions.save(s);
  }
  final auth = FakeAuthRepository();
  final container = ProviderContainer(
    overrides: [
      ...baseTestOverrides,
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(auth),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      syncDebounceProvider.overrideWithValue(Duration.zero),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, auth: auth, opener: opener);
}

Future<void> _signIn(ProviderContainer c) async {
  final auth = c.read(authControllerProvider.notifier);
  await auth.requestCode(_email, createAccount: false);
  await auth.verifyCode(_email, '123456');
}

List<String> _visible(ProviderContainer c) =>
    [for (final s in c.read(subscriptionsProvider)) s.id]..sort();

void main() {
  group('erasing this device', () {
    test('a confirmed erasure reports success', () async {
      final setup = await _app(guestSeed: [_sub('g')]);
      final erased = await setup.container
          .read(authControllerProvider.notifier)
          .eraseThisDevice();
      expect(erased, isTrue);
      expect(_visible(setup.container), isEmpty);
    });

    test('a refused guest erasure reports failure and keeps a working '
        'store, so trying again is safe', () async {
      final setup = await _app(guestSeed: [_sub('g')]);
      final c = setup.container;
      setup.opener.failDestroy.add(LocalIdentity.guest);

      final erased = await c
          .read(authControllerProvider.notifier)
          .eraseThisDevice();
      expect(erased, isFalse);
      expect(_visible(c), ['g']); // nothing claimed, nothing lost
      await c.read(subscriptionsProvider.notifier).add(_sub('after'));
      expect(_visible(c), ['after', 'g']); // the reopened store works

      setup.opener.failDestroy.clear();
      expect(
        await c.read(authControllerProvider.notifier).eraseThisDevice(),
        isTrue,
      );
      expect(_visible(c), isEmpty);
    });

    test('a refused account erasure stays signed in to the same '
        'account, never the guest data', () async {
      final setup = await _app(guestSeed: [_sub('guest')]);
      final c = setup.container;
      await _signIn(c);
      await c.read(subscriptionsProvider.notifier).add(_sub('acct'));
      setup.opener.failDestroy.add(_alex);

      final erased = await c
          .read(authControllerProvider.notifier)
          .eraseThisDevice();
      expect(erased, isFalse);
      expect(c.read(authControllerProvider), isA<SignedIn>());
      expect(c.read(activeLocalStoreProvider)!.identity, _alex);
      expect(_visible(c), ['acct']);
    });

    test('if no store can be reopened, nothing of the erased store stays '
        'on screen', () async {
      final setup = await _app(guestSeed: [_sub('g')]);
      final c = setup.container;
      setup.opener
        ..failDestroy.add(LocalIdentity.guest)
        ..failOpen.add(LocalIdentity.guest);

      final erased = await c
          .read(authControllerProvider.notifier)
          .eraseThisDevice();
      expect(erased, isFalse);
      expect(c.read(activeLocalStoreProvider), isNull);
      expect(_visible(c), isEmpty);
    });
  });

  group('deleting the account', () {
    test('a complete deletion leaves nothing to retry', () async {
      final setup = await _app();
      final c = setup.container;
      await _signIn(c);
      final outcome = await c
          .read(authControllerProvider.notifier)
          .deleteAccount();
      expect(outcome, AccountDeletion.complete);
      expect(c.read(pendingErasuresProvider).identities, isEmpty);
    });

    test('when the server deleted the account but the local file '
        'remains, the account is signed out, its data hidden and the '
        'erasure retried later', () async {
      final setup = await _app(guestSeed: [_sub('guest')]);
      final c = setup.container;
      await _signIn(c);
      await c.read(subscriptionsProvider.notifier).add(_sub('acct'));
      setup.opener.failDestroy.add(_alex);

      final outcome = await c
          .read(authControllerProvider.notifier)
          .deleteAccount();
      expect(outcome, AccountDeletion.localDataPending);
      expect(setup.auth.deleteCalls, 1);
      // The deleted account is never shown as still existing.
      expect(c.read(authControllerProvider), isA<SignedOut>());
      expect(c.read(currentAccountProvider), isNull);
      // Only the guest's data is reachable.
      expect(c.read(activeLocalStoreProvider)!.identity.isGuest, isTrue);
      expect(_visible(c), ['guest']);
      expect(c.read(pendingErasuresProvider).identities, [_alex]);

      // The next launch retries and forgets it once the file is gone.
      setup.opener.failDestroy.clear();
      await c.read(pendingErasuresProvider).retry(setup.opener);
      expect(c.read(pendingErasuresProvider).identities, isEmpty);
      final reopened = await setup.opener.open(_alex);
      expect(reopened.subscriptions.fetchEverything(), isEmpty);
    });

    test('a refused server deletion changes nothing', () async {
      final setup = await _app();
      final c = setup.container;
      await _signIn(c);
      await c.read(subscriptionsProvider.notifier).add(_sub('acct'));
      setup.auth.deleteFails = true;
      await expectLater(
        c.read(authControllerProvider.notifier).deleteAccount(),
        throwsA(isA<AuthFailure>()),
      );
      expect(setup.opener.destroyCalls, 0);
      expect(_visible(c), ['acct']);
      expect(c.read(pendingErasuresProvider).identities, isEmpty);
    });
  });

  group('pending erasures', () {
    const otherId = '0b000000-0000-4000-8000-00000000000b';
    final other = LocalIdentity.account(otherId);

    test('a retry keeps what still fails and never touches the identity '
        'being opened', () async {
      final opener = FlakyOpener(memoryOpener())..failDestroy.add(other);
      final pending = PendingErasures(InMemoryAppPreferenceStore());
      await pending.add(_alex);
      await pending.add(other);

      await pending.retry(opener, keep: _alex);
      expect(pending.identities, unorderedEquals([_alex, other]));
      expect(opener.destroyCalls, 1); // only the other file was tried

      opener.failDestroy.clear();
      await pending.retry(opener);
      expect(pending.identities, isEmpty);
    });

    test('malformed stored entries are ignored', () {
      final pending = PendingErasures(
        InMemoryAppPreferenceStore({PendingErasures.key: 'nope,$otherId'}),
      );
      expect(pending.identities, [other]);
    });
  });
}
