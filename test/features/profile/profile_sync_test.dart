import 'dart:async';
import 'dart:ui';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/profile/data/profile_remote.dart';
import 'package:billfern/features/profile/data/profile_repository.dart';
import 'package:billfern/features/profile/domain/local_profile.dart';
import 'package:billfern/features/profile/presentation/profile_copy.dart';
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
const String _blairId = '0b000000-0000-4000-8000-00000000000b';
final DateTime _now = DateTime.utc(2026, 11, 24, 9);

/// The account backend's display names, with offline and failure
/// injection and held requests.
class FakeProfileRemote implements ProfileRemote {
  final Map<String, String?> names = {};
  final List<String> log = [];
  ProfileRemoteFailure? fail;
  Completer<void>? hold;

  /// The account the backend session belongs to (`null`: follows the
  /// caller).
  String? sessionUser;

  void _check(String userId) {
    if (fail case final failure?) throw ProfileRemoteException(failure);
    if (sessionUser != null && sessionUser != userId) {
      throw const ProfileRemoteException(ProfileRemoteFailure.identityMismatch);
    }
  }

  @override
  Future<String?> fetch(String userId) async {
    log.add('fetch:$userId');
    if (hold case final h?) await h.future;
    _check(userId);
    return names[userId];
  }

  @override
  Future<String?> push(String userId, String? name) async {
    log.add('push:$userId:$name');
    if (hold case final h?) await h.future;
    _check(userId);
    names[userId] = name;
    return name;
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

class _H {
  _H(this.container, this.remote, this.connectivity, this.guest);

  final ProviderContainer container;
  final FakeProfileRemote remote;
  final FakeConnectivity connectivity;
  final LocalStore guest;

  ProfileController get controller => container.read(profileProvider.notifier);
  LocalProfile get profile => container.read(profileProvider);
  UserProfile get current => container.read(currentProfileProvider);
  ProfileSyncStatus get status => container.read(profileSyncStatusProvider);
  LocalStore get store => container.read(activeLocalStoreProvider)!;
  AuthController get auth => container.read(authControllerProvider.notifier);

  Future<void> signIn(String email) async {
    await auth.requestCode(email, createAccount: false);
    await auth.verifyCode(email, '123456');
    await _settle();
  }
}

Future<_H> _harness({String? guestName, bool withRemote = true}) async {
  final opener = memoryOpener(clock: () => _now);
  final guest = await opener.open(LocalIdentity.guest);
  if (guestName != null) {
    await guest.profile.save(LocalProfile(displayName: guestName));
  }
  final remote = FakeProfileRemote();
  final connectivity = FakeConnectivity();
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => _now),
      deviceLocaleProvider.overrideWithValue(const Locale('en', 'US')),
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      connectivitySignalProvider.overrideWithValue(connectivity),
      if (withRemote) profileRemoteProvider.overrideWithValue(remote),
    ],
  );
  addTearDown(container.dispose);
  // Keep the controller and status alive like the app does.
  container.listen(profileProvider, (_, _) {});
  container.listen(profileSyncStatusProvider, (_, _) {});
  await _settle();
  return _H(container, remote, connectivity, guest);
}

void main() {
  test('guests never talk to the account backend', () async {
    final h = await _harness(guestName: 'Guest');
    expect(await h.controller.save('Other'), ProfileSaveResult.saved);
    await _settle();
    expect(h.remote.log, isEmpty);
    expect(h.status, ProfileSyncStatus.localOnly);
    expect(h.profile.pendingSync, isFalse);
  });

  test('signing in adopts the account\'s name', () async {
    final h = await _harness(guestName: 'Guest');
    h.remote.names[_alexId] = 'Alex Remote';
    await h.signIn('alex@example.test');
    expect(h.profile.displayName, 'Alex Remote');
    expect(h.store.profile.profile.synced, isTrue);
    expect(h.status, ProfileSyncStatus.synced);
    expect(h.remote.log, ['fetch:$_alexId'], reason: 'guest name not pushed');
    expect(h.guest.profile.profile.displayName, 'Guest');
  });

  test('an edit is saved locally, then synced', () async {
    final h = await _harness();
    await h.signIn('alex@example.test');
    expect(await h.controller.save('Alex'), ProfileSaveResult.saved);
    expect(h.store.profile.profile.displayName, 'Alex');
    await _settle();
    expect(h.remote.names[_alexId], 'Alex');
    expect(h.profile.pendingSync, isFalse);
    expect(h.status, ProfileSyncStatus.synced);
    expect(
      ProfileCopy.storageNote(ProfileAccountKind.account, h.status),
      'Synced · saved to your account and this device.',
    );
  });

  test('offline edits stay pending and are sent when the connection '
      'returns', () async {
    final h = await _harness();
    await h.signIn('alex@example.test');
    h.remote.fail = ProfileRemoteFailure.offline;
    h.connectivity.emit(false);
    expect(await h.controller.save('Offline Alex'), ProfileSaveResult.saved);
    await _settle();
    expect(h.profile.displayName, 'Offline Alex', reason: 'shown at once');
    expect(h.store.profile.profile.pendingSync, isTrue, reason: 'persisted');
    expect(h.status, ProfileSyncStatus.pending);
    expect(h.remote.names[_alexId], isNull);

    h.remote.fail = null;
    h.connectivity.emit(true);
    await _settle();
    expect(h.remote.names[_alexId], 'Offline Alex');
    expect(h.store.profile.profile.pendingSync, isFalse);
    expect(h.status, ProfileSyncStatus.synced);
  });

  test('a pending edit survives a restart and wins over the account\'s '
      'value', () async {
    final h = await _harness();
    await h.signIn('alex@example.test');
    h.remote.fail = ProfileRemoteFailure.offline;
    await h.controller.save('Device');
    await _settle();
    h.remote
      ..names[_alexId] = 'Other device'
      ..fail = null;
    // Simulates the next launch: the controller rebuilds for the account.
    h.container.invalidate(profileProvider);
    h.container.read(profileProvider);
    await _settle();
    expect(h.remote.names[_alexId], 'Device');
    expect(h.profile.displayName, 'Device');
  });

  test('without a pending edit the account\'s value replaces the local '
      'copy', () async {
    final h = await _harness();
    await h.signIn('alex@example.test');
    await h.controller.save('Alex');
    await _settle();
    h.remote.names[_alexId] = 'Renamed elsewhere';
    await h.controller.onResume();
    await _settle();
    expect(h.profile.displayName, 'Renamed elsewhere');
  });

  test('a name saved before sync existed is uploaded when the account has '
      'none', () async {
    final h = await _harness();
    await h.signIn('alex@example.test');
    // An M2 record: a name with neither sync flag, then a restart.
    await h.store.profile.save(const LocalProfile(displayName: 'M2 Name'));
    h.container.invalidate(profileProvider);
    h.container.read(profileProvider);
    await _settle();
    expect(h.remote.names[_alexId], 'M2 Name');
    expect(h.store.profile.profile.synced, isTrue);
  });

  test('removing the name removes it from the account', () async {
    final h = await _harness();
    h.remote.names[_alexId] = 'Alex';
    await h.signIn('alex@example.test');
    expect(await h.controller.save(''), ProfileSaveResult.saved);
    await _settle();
    expect(h.remote.names[_alexId], isNull);
    expect(h.remote.names.containsKey(_alexId), isTrue);
    expect(h.current.initials, isNull);
  });

  test('a failed update keeps the name on this device and says so', () async {
    final h = await _harness();
    await h.signIn('alex@example.test');
    h.remote.fail = ProfileRemoteFailure.unknown;
    await h.controller.save('Alex');
    await _settle();
    expect(h.profile.displayName, 'Alex');
    expect(h.status, ProfileSyncStatus.failed);
    expect(h.store.profile.profile.pendingSync, isTrue);
    expect(
      ProfileCopy.storageNote(ProfileAccountKind.account, h.status),
      contains('Sync failed'),
    );
  });

  test('an invalid value in the account is never shown', () async {
    final h = await _harness();
    h.remote.names[_alexId] = 'A\u202EB';
    await h.signIn('alex@example.test');
    expect(h.profile.displayName, isNull);
  });

  test('a session for another account is never applied', () async {
    final h = await _harness();
    h.remote
      ..names[_alexId] = 'Alex'
      ..sessionUser = _blairId;
    await h.signIn('alex@example.test');
    expect(h.profile.displayName, isNull);
    expect(h.status, ProfileSyncStatus.failed);
  });

  test('an answer that arrives after an account switch is dropped', () async {
    final h = await _harness();
    h.remote.names[_alexId] = 'Alex';
    h.remote.hold = Completer();
    await h.auth.requestCode('alex@example.test', createAccount: false);
    await h.auth.verifyCode('alex@example.test', '123456');
    await _settle();
    await h.auth.signOut();
    await _settle();
    h.remote.hold!.complete();
    h.remote.hold = null;
    await _settle();
    expect(h.current.kind, ProfileAccountKind.guest);
    expect(h.profile.displayName, isNull, reason: 'guest never gets it');
    expect(h.guest.profile.profile.displayName, isNull);
  });

  test('an edit made while a sync is running is sent afterwards', () async {
    final h = await _harness();
    h.remote.names[_alexId] = 'Remote';
    h.remote.hold = Completer();
    await h.auth.requestCode('alex@example.test', createAccount: false);
    await h.auth.verifyCode('alex@example.test', '123456');
    await _settle();
    expect(await h.controller.save('Local'), ProfileSaveResult.saved);
    h.remote.hold!.complete();
    h.remote.hold = null;
    await _settle();
    expect(h.profile.displayName, 'Local');
    expect(h.remote.names[_alexId], 'Local');
  });

  test('signing out keeps each identity\'s own name', () async {
    final h = await _harness(guestName: 'Guest');
    h.remote.names[_alexId] = 'Alex';
    await h.signIn('alex@example.test');
    await h.auth.signOut();
    await _settle();
    expect(h.profile.displayName, 'Guest');
    expect(h.status, ProfileSyncStatus.localOnly);
  });

  test('deleting the account removes its local copy', () async {
    final h = await _harness(guestName: 'Guest');
    h.remote.names[_alexId] = 'Alex';
    await h.signIn('alex@example.test');
    await h.auth.deleteAccount();
    await _settle();
    expect(h.profile.displayName, 'Guest');
  });

  test('without an account backend accounts stay device-only', () async {
    final h = await _harness(withRemote: false);
    await h.signIn('alex@example.test');
    await h.controller.save('Alex');
    await _settle();
    expect(h.status, ProfileSyncStatus.localOnly);
    expect(h.store.profile.profile.pendingSync, isFalse);
    expect(
      ProfileCopy.storageNote(ProfileAccountKind.account, h.status),
      contains("isn't synced"),
    );
  });

  test('the codec keeps the sync flags and reads M2 records', () {
    const profile = LocalProfile(
      displayName: 'Ana',
      pendingSync: true,
      synced: true,
    );
    expect(
      LocalProfileCodec.fromMap(LocalProfileCodec.toMap(profile)),
      profile,
    );
    expect(
      LocalProfileCodec.fromMap({'schema': 1, 'displayName': 'Ana'}),
      const LocalProfile(displayName: 'Ana'),
    );
    expect(
      LocalProfileCodec.fromMap({
        'schema': 1,
        'displayName': 'Ana',
        'pendingSync': 'yes',
      }),
      isNull,
    );
  });
}
