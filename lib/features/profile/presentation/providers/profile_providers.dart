import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/data/local_store.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../account/domain/auth_models.dart';
import '../../../account/presentation/providers/account_providers.dart';
import '../../../sync/presentation/providers/sync_providers.dart';
import '../../data/profile_remote.dart';
import '../../data/profile_repository.dart';
import '../../domain/display_name.dart';
import '../../domain/local_profile.dart';
import '../../domain/user_profile.dart';

/// How a profile save ended.
enum ProfileSaveResult {
  /// Stored for the identity it was made for.
  saved,

  /// Nothing to store: the name is already saved.
  unchanged,

  /// The name doesn't pass `DisplayName.check`; nothing was stored.
  invalid,

  /// The identity changed before the save finished; it was never applied
  /// to the new identity.
  stale,

  /// Storage failed; the previous name is kept.
  failed,
}

/// Where the active identity's name stands with its account.
enum ProfileSyncStatus {
  /// A guest, a local-only build, or no account backend: the name is
  /// saved on this device only.
  localOnly,

  /// Saved on this device; the account doesn't have it yet (offline or
  /// not tried yet). Sent automatically.
  pending,

  /// Talking to the account now.
  syncing,

  /// The account has the same name as this device.
  synced,

  /// The last attempt failed for another reason than being offline. The
  /// name stays saved on this device and is retried later.
  failed,
}

/// The account backend for display names. `main` overrides it when
/// Supabase is configured; `null` (local only) by default and in tests.
final profileRemoteProvider = Provider<ProfileRemote?>((ref) => null);

/// The active identity's profile on this device, synced to the account
/// when signed in (Phase 8 M3, section 6.3).
///
/// - Follows `activeLocalStoreProvider`: each identity reads only its own
///   file (`LocalStore.profile`); without a store (widget tests) a
///   session-only in-memory repository is used.
/// - Saves are serialized; each captures the identity (generation and
///   store) first and publishes only if it is still current, so a save
///   that outlives a sign-in, sign-out or deletion never shows or writes
///   the name for another identity.
/// - Guest names are never copied into an account.
/// - **Accounts:** every save is stored locally first (works offline) and
///   marked `pendingSync`; [sync] then sends it to the account's user
///   metadata. Conflict rule: a pending edit on this device wins (it is
///   the latest deliberate edit here); otherwise the account's value is
///   adopted. A name saved before sync existed (never reconciled) is
///   uploaded when the account has none. Network calls run outside the
///   save queue; their result is applied only if the local record is
///   unchanged and the identity is still current, else another round
///   runs. Sync runs when the identity becomes active, after each save,
///   when the connection returns and when the app resumes.
class ProfileController extends Notifier<LocalProfile> {
  int _generation = 0;
  LocalStore? _store;
  late ProfileRepository _repository;
  ProfileRepository? _sessionRepository;
  Future<void> _tail = Future.value();

  ProfileRemote? _remote;
  String? _userId;
  bool _syncing = false;
  bool _syncAgain = false;

  @override
  LocalProfile build() {
    final store = ref.watch(activeLocalStoreProvider);
    final remote = ref.watch(profileRemoteProvider);
    final generation = ++_generation;
    _store = store;
    _syncing = false;
    _syncAgain = false;
    if (store == null) {
      _repository = _sessionRepository ??= InMemoryProfileRepository();
    } else {
      _sessionRepository = null;
      _repository = store.profile;
    }
    final userId = store?.identity.userId;
    _remote = userId == null ? null : remote;
    _userId = _remote == null ? null : userId;
    final profile = _repository.profile;
    if (_userId != null) {
      bool? wasOnline;
      final connectivity = ref.read(connectivitySignalProvider).changes.listen((
        online,
      ) {
        final previous = wasOnline;
        wasOnline = online;
        if (online && previous == false) unawaited(sync());
      }, onError: (Object _) {});
      ref.onDispose(connectivity.cancel);
      // After this build: never update another provider while building.
      scheduleMicrotask(() {
        if (_isCurrent(generation)) unawaited(sync());
      });
    }
    return profile;
  }

  bool _isCurrent(int generation) =>
      ref.mounted &&
      generation == _generation &&
      identical(ref.read(activeLocalStoreProvider), _store);

  void _setStatus(int generation, ProfileSyncStatus status) {
    if (_isCurrent(generation)) {
      ref.read(profileSyncStatusProvider.notifier).set(status);
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Saves [raw] as the display name (an empty name removes it). For an
  /// account the change is kept as pending and synced afterwards.
  Future<ProfileSaveResult> save(String raw) {
    final check = DisplayName.check(raw);
    if (!check.isValid) return Future.value(ProfileSaveResult.invalid);
    final generation = _generation;
    final repository = _repository;
    final syncs = _userId != null;
    final now = ref.read(clockProvider)().toUtc();
    final result = _enqueue(() async {
      if (!_isCurrent(generation)) return ProfileSaveResult.stale;
      final current = repository.profile;
      if (current.displayName == check.value) {
        return ProfileSaveResult.unchanged;
      }
      final next = LocalProfile(
        displayName: check.value,
        updatedAt: now,
        pendingSync: syncs,
        synced: current.synced,
      );
      try {
        await repository.save(next);
      } on Object {
        // A write that outlived its identity (whose file may already be
        // closed) is stale, not a storage failure.
        return _isCurrent(generation)
            ? ProfileSaveResult.failed
            : ProfileSaveResult.stale;
      }
      if (!_isCurrent(generation)) return ProfileSaveResult.stale;
      state = next;
      if (syncs) _setStatus(generation, ProfileSyncStatus.pending);
      return ProfileSaveResult.saved;
    });
    if (syncs) {
      unawaited(
        result.then((saved) {
          if (saved == ProfileSaveResult.saved) return sync();
        }),
      );
    }
    return result;
  }

  /// Reconciles the account's name with this device (accounts only).
  /// Concurrent calls coalesce into one more round at most.
  Future<void> sync() async {
    final remote = _remote;
    final userId = _userId;
    if (remote == null || userId == null) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    final generation = _generation;
    _syncing = true;
    try {
      var rounds = 0;
      do {
        _syncAgain = false;
        await _syncOnce(generation, remote, userId);
        rounds++;
      } while (_syncAgain && _isCurrent(generation) && rounds < 5);
    } finally {
      if (generation == _generation) _syncing = false;
    }
  }

  /// The app returned to the foreground.
  Future<void> onResume() => sync();

  Future<void> _syncOnce(
    int generation,
    ProfileRemote remote,
    String userId,
  ) async {
    if (!_isCurrent(generation)) return;
    final repository = _repository;
    final snapshot = repository.profile;
    _setStatus(generation, ProfileSyncStatus.syncing);
    String? accountName;
    try {
      if (snapshot.pendingSync) {
        accountName = await remote.push(userId, snapshot.displayName);
      } else {
        accountName = await remote.fetch(userId);
        if (!snapshot.synced &&
            _valid(accountName) == null &&
            snapshot.displayName != null) {
          accountName = await remote.push(userId, snapshot.displayName);
        }
      }
    } on ProfileRemoteException catch (error) {
      _setStatus(generation, switch (error.failure) {
        ProfileRemoteFailure.offline => ProfileSyncStatus.pending,
        ProfileRemoteFailure.identityMismatch ||
        ProfileRemoteFailure.unknown => ProfileSyncStatus.failed,
      });
      return;
    } on Object {
      _setStatus(generation, ProfileSyncStatus.failed);
      return;
    }
    final adopted = _valid(accountName);
    final now = ref.read(clockProvider)().toUtc();
    await _enqueue(() async {
      if (!_isCurrent(generation)) return;
      if (repository.profile != snapshot) {
        // Edited while the request was running: send the newer edit.
        _syncAgain = true;
        return;
      }
      final next = LocalProfile(
        displayName: adopted,
        updatedAt: adopted == snapshot.displayName ? snapshot.updatedAt : now,
        synced: true,
      );
      if (next != snapshot) {
        try {
          await repository.save(next);
        } on Object {
          _setStatus(generation, ProfileSyncStatus.failed);
          return;
        }
      }
      if (!_isCurrent(generation)) return;
      state = next;
      _setStatus(generation, ProfileSyncStatus.synced);
    });
  }

  /// The account's value if it is a valid display name (anything else,
  /// for example set by another client, is treated as no name).
  static String? _valid(String? raw) {
    if (raw == null) return null;
    final check = DisplayName.check(raw);
    return check.isValid ? check.value : null;
  }
}

final profileProvider = NotifierProvider<ProfileController, LocalProfile>(
  ProfileController.new,
);

/// The active identity's sync status. Reset on every identity change;
/// updated by [ProfileController] only while that identity is current.
class ProfileSyncStatusNotifier extends Notifier<ProfileSyncStatus> {
  @override
  ProfileSyncStatus build() {
    final store = ref.watch(activeLocalStoreProvider);
    final remote = ref.watch(profileRemoteProvider);
    if (store == null || store.identity.isGuest || remote == null) {
      return ProfileSyncStatus.localOnly;
    }
    final profile = store.profile.profile;
    return profile.pendingSync || !profile.synced
        ? ProfileSyncStatus.pending
        : ProfileSyncStatus.synced;
  }

  void set(ProfileSyncStatus status) {
    if (state != ProfileSyncStatus.localOnly) state = status;
  }
}

final profileSyncStatusProvider =
    NotifierProvider<ProfileSyncStatusNotifier, ProfileSyncStatus>(
      ProfileSyncStatusNotifier.new,
    );

/// The person using the app: the active identity's display name and
/// account. The single source for the dashboard greeting and avatar, the
/// Settings profile card and the profile screen.
///
/// The name is shown only while the account state and the active store
/// agree: during a sign-in or sign-out one changes just before the other,
/// and neither may briefly pair one identity's name with the other.
final currentProfileProvider = Provider<UserProfile>((ref) {
  final profile = ref.watch(profileProvider);
  final auth = ref.watch(authControllerProvider);
  final store = ref.watch(activeLocalStoreProvider)?.identity;
  final consistent = switch (auth) {
    SignedIn(:final user) =>
      store == null || store.userId == user.id.toLowerCase(),
    _ => store == null || store.isGuest,
  };
  final name = consistent ? profile.displayName : null;
  return switch (auth) {
    AuthUnavailable() => UserProfile(
      kind: ProfileAccountKind.localOnly,
      displayName: name,
    ),
    SignedOut() => UserProfile(
      kind: ProfileAccountKind.guest,
      displayName: name,
    ),
    SignedIn(:final user) => UserProfile(
      kind: ProfileAccountKind.account,
      displayName: name,
      email: user.email.isEmpty ? null : user.email,
    ),
  };
});
