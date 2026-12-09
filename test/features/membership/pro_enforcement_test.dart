// M5a: the enforcement flag, the single gate provider and the free limit
// inside SubscriptionsNotifier, with the flag on and off.
import 'dart:io';
import 'dart:ui';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/membership/domain/feature_access.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/pro_enforcement.dart';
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

final DateTime _now = DateTime(2026, 11, 24, 9);
final DateTime _anchor = DateTime(2026, 12, 1);

const _pro = ProMembership(
  source: MembershipSource.confirmed,
  period: BillingPeriod.yearly,
  expiresAt: null,
  willRenew: true,
);
const _cachedPro = ProMembership(
  source: MembershipSource.cached,
  period: BillingPeriod.monthly,
  expiresAt: null,
  willRenew: true,
);
const _gracePro = ProMembership(
  source: MembershipSource.offlineGrace,
  period: BillingPeriod.monthly,
  expiresAt: null,
  willRenew: true,
);
const _free = FreeMembership(FreeReason.neverPurchased);
const _unknown = UnknownMembership(UnknownReason.verificationNeeded);

/// [count] active subscriptions, numbered from [from].
List<Subscription> _active(int count, {int from = 1}) => [
  for (var n = from; n < from + count; n++) rsub(n, anchor: _anchor),
];

class _H {
  _H(this.container, this.guest);

  final ProviderContainer container;
  final LocalStore guest;

  SubscriptionsNotifier get subscriptions =>
      container.read(subscriptionsProvider.notifier);

  int get stored => guest.subscriptions.fetchAll().length;

  AccessDecision gate(ProFeature feature) =>
      container.read(proGateProvider(feature));
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

Future<_H> _harness({
  required bool enforced,
  MembershipState? membership = _free,
  DataMode mode = DataMode.personal,
  List<Subscription> seed = const [],
}) async {
  final opener = memoryOpener(clock: () => _now);
  final guest = await opener.open(LocalIdentity.guest);
  for (final s in seed) {
    await guest.subscriptions.save(s);
  }
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => _now),
      deviceLocaleProvider.overrideWithValue(const Locale('en', 'US')),
      ...preferenceOverrides(mode: mode),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      connectivitySignalProvider.overrideWithValue(FakeConnectivity()),
      proEnforcementProvider.overrideWithValue(enforced),
      membershipDebugOverrideProvider.overrideWithValue(membership),
    ],
  );
  addTearDown(container.dispose);
  container.read(subscriptionsProvider);
  await _settle();
  return _H(container, guest);
}

void main() {
  group('the flag', () {
    test('default and production builds never enforce', () {
      // Tests compile without --dart-define, like a default build.
      expect(ProEnforcement.fromEnvironment, isFalse);
      expect(ProviderContainer().read(proEnforcementProvider), isFalse);
      expect(ProEnforcement.parse('true'), isTrue);
      for (final raw in ['', 'false', 'TRUE', 'True', '1', 'yes', ' true']) {
        expect(ProEnforcement.parse(raw), isFalse, reason: raw);
      }
    });

    test('no build configuration in the repository turns it on', () {
      // Tracked build configuration only (never the git-ignored local
      // config files or generated build settings).
      final files = [
        ...Directory('.github/workflows').listSync().whereType<File>(),
        ...Directory('config')
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.example.json')),
        File('ios/Flutter/Debug.xcconfig'),
        File('ios/Flutter/Release.xcconfig'),
        File('android/app/build.gradle.kts'),
      ].where((file) => file.existsSync());
      expect(files, isNotEmpty);
      for (final file in files) {
        expect(
          file.readAsStringSync().contains('BILLFERN_ENFORCE_PRO'),
          isFalse,
          reason: file.path,
        );
      }
    });
  });

  group('flag off (every build today)', () {
    test('every gate is open while the plan decision stays available for '
        'display', () async {
      final h = await _harness(enforced: false, membership: _free);
      for (final feature in ProFeature.values) {
        expect(h.gate(feature).isAllowed, isTrue, reason: '$feature');
        expect(
          h.container.read(proFeatureAccessProvider(feature)).reason,
          RestrictionReason.requiresPro,
        );
      }
    });

    test('adding and resuming above five active is never refused', () async {
      final paused = rsub(9, anchor: _anchor, pausedOn: DateTime(2026, 10, 1));
      final h = await _harness(
        enforced: false,
        membership: _unknown,
        seed: [..._active(5), paused],
      );
      expect(
        (await h.subscriptions.add(rsub(6, anchor: _anchor))).isAllowed,
        isTrue,
      );
      expect((await h.subscriptions.resume(paused.id)).isAllowed, isTrue);
      expect(h.stored, 7);
      expect(h.subscriptions.byId(paused.id)!.isPaused, isFalse);
    });
  });

  group('flag on: gates follow the membership', () {
    final expected = <MembershipState, RestrictionReason?>{
      _pro: null,
      _cachedPro: null,
      _gracePro: null,
      _free: RestrictionReason.requiresPro,
      const FreeMembership(FreeReason.expired): RestrictionReason.requiresPro,
      const FreeMembership(FreeReason.revoked): RestrictionReason.requiresPro,
      const FreeMembership(FreeReason.accountRequired):
          RestrictionReason.requiresPro,
      _unknown: RestrictionReason.membershipUnverified,
      const UnknownMembership(UnknownReason.loading):
          RestrictionReason.membershipUnverified,
    };
    for (final entry in expected.entries) {
      test('${entry.key}', () async {
        final h = await _harness(enforced: true, membership: entry.key);
        for (final feature in ProFeature.values) {
          expect(h.gate(feature).reason, entry.value, reason: '$feature');
        }
      });
    }

    test('sample mode demonstrates every feature', () async {
      final h = await _harness(
        enforced: true,
        membership: _free,
        mode: DataMode.sample,
      );
      for (final feature in ProFeature.values) {
        expect(h.gate(feature).isAllowed, isTrue, reason: '$feature');
      }
    });
  });

  group('flag on: the free limit', () {
    test('the fifth active subscription can be added, the sixth cannot, and '
        'a refused add saves nothing', () async {
      final h = await _harness(enforced: true, seed: _active(4));
      expect(
        (await h.subscriptions.add(rsub(5, anchor: _anchor))).isAllowed,
        isTrue,
      );
      final refused = await h.subscriptions.add(rsub(6, anchor: _anchor));
      expect(refused.isAllowed, isFalse);
      expect(refused.access.reason, RestrictionReason.requiresPro);
      expect(refused.activeCount, 5);
      expect(h.stored, 5);
      expect(h.subscriptions.byId(rsub(6, anchor: _anchor).id), isNull);
    });

    test('paused and ended subscriptions are not counted', () async {
      final h = await _harness(
        enforced: true,
        seed: [
          ..._active(4),
          rsub(10, anchor: _anchor, pausedOn: DateTime(2026, 10, 1)),
          rsub(11, anchor: _anchor, pausedOn: DateTime(2026, 9, 1)),
          rsub(12, anchor: _anchor, endedOn: DateTime(2026, 10, 1)),
        ],
      );
      expect(
        (await h.subscriptions.add(rsub(5, anchor: _anchor))).isAllowed,
        isTrue,
      );
      // Current records only: 4 active, 2 paused and the new one.
      expect(h.stored, 7);
    });

    test(
      'resume at the limit is refused; pause, edit and delete never are',
      () async {
        final paused = rsub(
          9,
          anchor: _anchor,
          pausedOn: DateTime(2026, 10, 1),
        );
        final h = await _harness(enforced: true, seed: [..._active(5), paused]);

        final refused = await h.subscriptions.resume(paused.id);
        expect(refused.isAllowed, isFalse);
        expect(h.subscriptions.byId(paused.id)!.isPaused, isTrue);

        final first = _active(1).single;
        await h.subscriptions.update(first.copyWith(name: 'Renamed'));
        expect(h.subscriptions.byId(first.id)!.name, 'Renamed');
        await h.subscriptions.pause(first.id);
        expect(h.subscriptions.byId(first.id)!.isPaused, isTrue);

        // Four active now: resuming is allowed again.
        expect((await h.subscriptions.resume(paused.id)).isAllowed, isTrue);
        expect(h.subscriptions.byId(paused.id)!.isPaused, isFalse);

        await h.subscriptions.delete(paused.id);
        expect(h.subscriptions.byId(paused.id), isNull);
      },
    );

    test('records arriving by sync or guest import are never refused or '
        'hidden, even above the limit', () async {
      final h = await _harness(enforced: true, seed: _active(5));
      // Sync pulls, guest import and "keep this device" write through the
      // repository and reload the list; they never go through add.
      for (final s in _active(3, from: 20)) {
        await h.guest.subscriptions.save(s);
      }
      h.subscriptions.reload();
      expect(h.container.read(subscriptionsProvider), hasLength(8));
      expect(
        (await h.subscriptions.add(rsub(6, anchor: _anchor))).isAllowed,
        isFalse,
      );
      expect(h.container.read(subscriptionsProvider), hasLength(8));
    });

    test('Pro, cached Pro and offline grace are never limited', () async {
      for (final membership in [_pro, _cachedPro, _gracePro]) {
        final h = await _harness(
          enforced: true,
          membership: membership,
          seed: _active(5),
        );
        expect(
          (await h.subscriptions.add(rsub(6, anchor: _anchor))).isAllowed,
          isTrue,
          reason: '$membership',
        );
      }
    });

    test(
      'an unconfirmed membership refuses only at the limit, saying so',
      () async {
        final below = await _harness(
          enforced: true,
          membership: _unknown,
          seed: _active(4),
        );
        expect(
          (await below.subscriptions.add(rsub(5, anchor: _anchor))).isAllowed,
          isTrue,
        );
        final at = await _harness(
          enforced: true,
          membership: _unknown,
          seed: _active(5),
        );
        expect(
          (await at.subscriptions.add(rsub(6, anchor: _anchor))).access.reason,
          RestrictionReason.membershipUnverified,
        );
      },
    );

    test('adding from sample mode counts the personal subscriptions it is '
        'saved to', () async {
      final h = await _harness(
        enforced: true,
        mode: DataMode.sample,
        seed: _active(5),
      );
      final refused = await h.subscriptions.add(rsub(6, anchor: _anchor));
      expect(refused.isAllowed, isFalse);
      expect(h.stored, 5);
    });

    test("two quick adds can't both pass on the same list", () async {
      final h = await _harness(enforced: true, seed: _active(4));
      final results = await Future.wait([
        h.subscriptions.add(rsub(5, anchor: _anchor)),
        h.subscriptions.add(rsub(6, anchor: _anchor)),
      ]);
      expect(results.where((r) => r.isAllowed), hasLength(1));
      expect(h.stored, 5);
    });

    test('the limit follows the active identity', () async {
      final h = await _harness(enforced: true, seed: _active(5));
      expect(
        (await h.subscriptions.add(rsub(6, anchor: _anchor))).isAllowed,
        isFalse,
      );

      final auth = h.container.read(authControllerProvider.notifier);
      await auth.requestCode('alex@example.com', createAccount: true);
      await auth.verifyCode('alex@example.com', '123456');
      await _settle();
      expect(h.container.read(subscriptionsProvider), isEmpty);
      expect(
        (await h.subscriptions.add(rsub(6, anchor: _anchor))).isAllowed,
        isTrue,
      );

      await auth.signOut();
      await _settle();
      expect(h.container.read(subscriptionsProvider), hasLength(5));
      expect(
        (await h.subscriptions.add(rsub(7, anchor: _anchor))).isAllowed,
        isFalse,
      );
      expect(h.stored, 5);
    });
  });
}
