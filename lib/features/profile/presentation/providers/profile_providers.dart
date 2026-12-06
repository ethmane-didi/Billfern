import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/data/local_store.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../account/domain/auth_models.dart';
import '../../../account/presentation/providers/account_providers.dart';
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

/// The active identity's profile on this device.
///
/// - Follows `activeLocalStoreProvider`: each identity reads only its own
///   file (`LocalStore.profile`); without a store (widget tests) a
///   session-only in-memory repository is used.
/// - Saves are serialized; each captures the identity (generation and
///   store) first and publishes only if it is still current, so a save
///   that outlives a sign-in, sign-out or deletion never shows or writes
///   the name for another identity.
/// - Guest names are never copied into an account.
class ProfileController extends Notifier<LocalProfile> {
  int _generation = 0;
  LocalStore? _store;
  late ProfileRepository _repository;
  ProfileRepository? _sessionRepository;
  Future<void> _tail = Future.value();

  @override
  LocalProfile build() {
    final store = ref.watch(activeLocalStoreProvider);
    _generation++;
    _store = store;
    if (store == null) {
      _repository = _sessionRepository ??= InMemoryProfileRepository();
    } else {
      _sessionRepository = null;
      _repository = store.profile;
    }
    return _repository.profile;
  }

  bool _isCurrent(int generation) =>
      ref.mounted &&
      generation == _generation &&
      identical(ref.read(activeLocalStoreProvider), _store);

  /// Saves [raw] as the display name (an empty name removes it).
  Future<ProfileSaveResult> save(String raw) {
    final check = DisplayName.check(raw);
    if (!check.isValid) return Future.value(ProfileSaveResult.invalid);
    final generation = _generation;
    final repository = _repository;
    final now = ref.read(clockProvider)().toUtc();
    final result = _tail.then((_) async {
      if (!_isCurrent(generation)) return ProfileSaveResult.stale;
      if (repository.profile.displayName == check.value) {
        return ProfileSaveResult.unchanged;
      }
      final next = LocalProfile(displayName: check.value, updatedAt: now);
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
      return ProfileSaveResult.saved;
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

final profileProvider = NotifierProvider<ProfileController, LocalProfile>(
  ProfileController.new,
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
