import 'dart:async';
import 'dart:ui';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/profile/data/profile_repository.dart';
import 'package:billfern/features/profile/domain/local_profile.dart';
import 'package:billfern/features/profile/domain/user_profile.dart';
import 'package:billfern/features/profile/presentation/providers/profile_providers.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/providers/clock_provider.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart' show preferenceOverrides;

const String _alexId = '0a000000-0000-4000-8000-00000000000a';
final DateTime _now = DateTime.utc(2026, 11, 24, 9);

/// A profile repository whose saves can be held or made to fail.
class _ScriptedProfileRepository implements ProfileRepository {
  _ScriptedProfileRepository(this._inner);

  final ProfileRepository _inner;
  Completer<void>? hold;
  bool fail = false;
  int saves = 0;

  @override
  LocalProfile get profile => _inner.profile;

  @override
  Future<void> save(LocalProfile profile) async {
    saves++;
    final hold = this.hold;
    if (hold != null) await hold.future;
    if (fail) throw StateError('disk full');
    await _inner.save(profile);
  }
}

class _H {
  _H(this.container, this.guest, this.guestProfile);

  final ProviderContainer container;
  final LocalStore guest;
  final _ScriptedProfileRepository guestProfile;
  final List<UserProfile> seen = [];

  ProfileController get controller => container.read(profileProvider.notifier);
  LocalProfile get profile => container.read(profileProvider);
  UserProfile get current => container.read(currentProfileProvider);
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

Future<_H> _harness({String? guestName}) async {
  final opener = memoryOpener(clock: () => _now);
  final opened = await opener.open(LocalIdentity.guest);
  if (guestName != null) {
    await opened.profile.save(LocalProfile(displayName: guestName));
  }
  final scripted = _ScriptedProfileRepository(opened.profile);
  final guest = LocalStore(
    identity: opened.identity,
    database: opened.database,
    subscriptions: opened.subscriptions,
    insightState: opened.insightState,
    notificationSettings: opened.notificationSettings,
    membership: opened.membership,
    profile: scripted,
    sync: opened.sync,
  );
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => _now),
      deviceLocaleProvider.overrideWithValue(const Locale('en', 'US')),
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      connectivitySignalProvider.overrideWithValue(FakeConnectivity()),
    ],
  );
  addTearDown(container.dispose);
  final h = _H(container, guest, scripted);
  container.listen(
    currentProfileProvider,
    (_, next) => h.seen.add(next),
    fireImmediately: true,
  );
  await settle();
  return h;
}

void main() {
  test('a guest starts without a name and a neutral identity', () async {
    final h = await _harness();
    expect(h.profile, LocalProfile.empty);
    expect(h.current.kind, ProfileAccountKind.guest);
    expect(h.current.displayName, isNull);
    expect(h.current.initials, isNull);
    expect(h.current.email, isNull);
  });

  test('a guest saves, edits and removes a name on this device', () async {
    final h = await _harness();
    expect(await h.controller.save('  Ana   María '), ProfileSaveResult.saved);
    expect(h.profile.displayName, 'Ana María');
    expect(h.profile.updatedAt, _now);
    expect(h.guestProfile.profile.displayName, 'Ana María', reason: 'stored');
    expect(h.current.initials, 'AM');
    expect(h.current.greetingName, 'Ana');

    expect(await h.controller.save('Ana María'), ProfileSaveResult.unchanged);
    expect(h.guestProfile.saves, 1);

    expect(await h.controller.save('Ana'), ProfileSaveResult.saved);
    expect(h.current.initials, 'A');

    expect(await h.controller.save(''), ProfileSaveResult.saved);
    expect(h.profile.displayName, isNull);
    expect(h.current.initials, isNull);
  });

  test('invalid names are refused without writing', () async {
    final h = await _harness(guestName: 'Ana');
    expect(await h.controller.save('a' * 51), ProfileSaveResult.invalid);
    expect(await h.controller.save('A\u0000B'), ProfileSaveResult.invalid);
    expect(h.guestProfile.saves, 0);
    expect(h.profile.displayName, 'Ana');
  });

  test('a failed save keeps the previous name', () async {
    final h = await _harness(guestName: 'Ana');
    h.guestProfile.fail = true;
    expect(await h.controller.save('Blair'), ProfileSaveResult.failed);
    expect(h.profile.displayName, 'Ana');
    h.guestProfile.fail = false;
    expect(await h.controller.save('Blair'), ProfileSaveResult.saved);
    expect(h.profile.displayName, 'Blair');
  });

  test('rapid saves are serialized and the last one wins', () async {
    final h = await _harness();
    final first = h.controller.save('One');
    final second = h.controller.save('Two');
    final third = h.controller.save('Three');
    expect(await first, ProfileSaveResult.saved);
    expect(await second, ProfileSaveResult.saved);
    expect(await third, ProfileSaveResult.saved);
    expect(h.profile.displayName, 'Three');
    expect(h.guestProfile.profile.displayName, 'Three');
  });

  test('a saved name survives a restart', () async {
    final opener = memoryOpener(clock: () => _now);
    final first = await opener.open(LocalIdentity.guest);
    await first.profile.save(const LocalProfile(displayName: 'Ana'));
    final reopened = await opener.open(LocalIdentity.guest);
    expect(reopened.profile.profile.displayName, 'Ana');
  });

  group('identity isolation', () {
    test('an account never sees the guest name, and the guest name is '
        'never copied into it', () async {
      final h = await _harness(guestName: 'Guest Name');
      await h.signIn('alex@example.test');
      expect(h.store.identity, LocalIdentity.account(_alexId));
      expect(h.current.kind, ProfileAccountKind.account);
      expect(h.current.email, 'alex@example.test');
      expect(h.current.displayName, isNull);
      expect(h.current.initials, isNull, reason: 'never from the email');
      expect(h.store.profile.profile, LocalProfile.empty);

      expect(await h.controller.save('Alex'), ProfileSaveResult.saved);
      expect(h.store.profile.profile.displayName, 'Alex');
      expect(h.guestProfile.profile.displayName, 'Guest Name');
    });

    test('signing out shows the guest name again; signing back in shows '
        "the account's own name", () async {
      final h = await _harness(guestName: 'Guest Name');
      await h.signIn('alex@example.test');
      await h.controller.save('Alex');
      h.seen.clear();
      await h.auth.signOut();
      await settle();
      expect(h.current.kind, ProfileAccountKind.guest);
      expect(h.current.displayName, 'Guest Name');
      expect(
        h.seen.where((p) => p.kind == ProfileAccountKind.guest),
        everyElement(predicate<UserProfile>((p) => p.displayName != 'Alex')),
        reason: 'no flash of the account name for the guest',
      );

      await h.signIn('blair@example.test');
      expect(h.current.displayName, isNull, reason: "never Alex's name");
      await h.auth.signOut();
      await settle();
      await h.signIn('alex@example.test');
      expect(h.current.displayName, 'Alex');
    });

    test('a save that outlives an identity change is never applied to the '
        'new identity (timing window)', () async {
      final h = await _harness(guestName: 'Guest Name');
      h.guestProfile.hold = Completer();
      final pending = h.controller.save('Late Guest');
      await settle();
      // Sign in while the guest save is still running.
      await h.auth.requestCode('alex@example.test', createAccount: false);
      await h.auth.verifyCode('alex@example.test', '123456');
      h.guestProfile.hold!.complete();
      expect(await pending, ProfileSaveResult.stale);
      await settle();
      expect(h.current.kind, ProfileAccountKind.account);
      expect(h.current.displayName, isNull);
      expect(h.store.profile.profile, LocalProfile.empty);
      expect(
        h.seen
            .where((p) => p.kind == ProfileAccountKind.account)
            .map((p) => p.displayName),
        everyElement(isNull),
      );
    });

    test('a save queued before a switch but run after it is stale', () async {
      final h = await _harness();
      h.guestProfile.hold = Completer();
      final first = h.controller.save('First');
      final second = h.controller.save('Second');
      await h.auth.requestCode('alex@example.test', createAccount: false);
      await h.auth.verifyCode('alex@example.test', '123456');
      h.guestProfile.hold!.complete();
      expect(await first, ProfileSaveResult.stale);
      expect(await second, ProfileSaveResult.stale);
      await settle();
      expect(h.store.profile.profile, LocalProfile.empty);
      expect(h.current.displayName, isNull);
    });

    test('deleting the account removes its name with its file', () async {
      final h = await _harness(guestName: 'Guest Name');
      await h.signIn('alex@example.test');
      await h.controller.save('Alex');
      await h.auth.deleteAccount();
      await settle();
      expect(h.current.kind, ProfileAccountKind.guest);
      expect(h.current.displayName, 'Guest Name');
      await h.signIn('alex@example.test');
      expect(h.current.displayName, isNull, reason: 'a fresh account file');
    });

    test('erasing this device clears the guest name', () async {
      final h = await _harness(guestName: 'Guest Name');
      await h.auth.eraseThisDevice();
      await settle();
      expect(h.current.displayName, isNull);
    });
  });
}
