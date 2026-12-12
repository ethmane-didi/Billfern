import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../shared/data/local_store.dart';
import '../../../../shared/data/pending_erasures.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../notifications/presentation/providers/reminder_scheduling_providers.dart';
import '../../data/auth_repository.dart';
import '../../domain/auth_models.dart';
import '../../domain/guest_migration.dart';

/// Build-time backend configuration. `main` overrides it.
final supabaseConfigProvider = Provider<SupabaseConfig>(
  (ref) => SupabaseConfig.none,
);

/// Authentication backend. `main` overrides it with the Supabase
/// implementation when configured; local-only otherwise.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => const LocalOnlyAuthRepository(),
);

/// Whether email codes (and changing the email) are offered. Never in the
/// App Store version, which signs in with Apple only: sending codes to
/// everyone would need a verified domain.
final emailSignInEnabledProvider = Provider<bool>(
  (ref) => !(kReleaseMode && defaultTargetPlatform == TargetPlatform.iOS),
);

/// Authentication state, and the local-store switches that go with it:
/// signing in shows that account's database, signing out (or an expired
/// session) shows the guest database. Account data stays isolated in its
/// own file and is never deleted by signing out.
class AuthController extends Notifier<AuthStatus> {
  StreamSubscription<AuthChange>? _subscription;
  bool _deleting = false;

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  AuthStatus build() {
    final repository = ref.watch(authRepositoryProvider);
    if (!repository.isConfigured) return const AuthUnavailable();
    _subscription = repository.changes.listen(_onChange);
    ref.onDispose(() => _subscription?.cancel());
    final user = repository.currentUser;
    return user == null ? const SignedOut() : SignedIn(user);
  }

  void _onChange(AuthChange change) {
    final user = change.user;
    if (user != null) {
      final current = state;
      if (current is SignedIn && current.user == user) return;
      state = SignedIn(user);
      unawaited(_switchTo(LocalIdentity.account(user.id)));
    } else if (state is SignedIn) {
      state = SignedOut(sessionExpired: change.sessionExpired);
      unawaited(_switchTo(LocalIdentity.guest));
    }
  }

  /// Renewal reminders: every identity change goes through here, so the
  /// previous identity's notifications are cleared before the store
  /// switches (Phase 7, section 8.1). Cleanup failures never stop the
  /// switch itself.
  ReminderSchedulingController get _reminders =>
      ref.read(reminderSchedulingProvider.notifier);

  Future<void> _switchTo(LocalIdentity identity) async {
    final stores = ref.read(activeLocalStoreProvider.notifier);
    if (ref.read(activeLocalStoreProvider)?.identity == identity) {
      await stores.switchTo(identity);
    } else {
      await _reminders.changeIdentity(() => stores.switchTo(identity));
    }
    ref.read(subscriptionsProvider.notifier).reload();
  }

  /// Emails a one-time code.
  Future<void> requestCode(String email, {required bool createAccount}) =>
      _repository.requestEmailCode(email, createAccount: createAccount);

  /// Verifies the code, opens the account's local database and signs in.
  Future<AccountUser> verifyCode(String email, String code) async {
    final user = await _repository.verifyEmailCode(email, code);
    await _enter(user);
    return user;
  }

  /// Signs in with Apple and opens the account's local database. `null`
  /// when the person closes Apple's sheet: nothing changed.
  Future<AppleSignIn?> signInWithApple() async {
    final signIn = await _repository.signInWithApple();
    if (signIn != null) await _enter(signIn.user);
    return signIn;
  }

  Future<void> _enter(AccountUser user) async {
    await _switchTo(LocalIdentity.account(user.id));
    state = SignedIn(user);
  }

  /// Signs out, as for an expired session, when the person removed Billfern
  /// from their Apple Account. Their data on this device is kept.
  Future<void> checkAppleAccess() async {
    final before = state;
    if (before is! SignedIn || _deleting) return;
    if (!await _repository.isAppleAccessRevoked()) return;
    if (!ref.mounted || _deleting || state != before) return;
    await _repository.signOut();
    state = const SignedOut(sessionExpired: true);
    await _switchTo(LocalIdentity.guest);
  }

  /// Signs out on this device. Pending changes stay in the account's
  /// database and are sent after the next sign-in.
  Future<void> signOut() async {
    await _repository.signOut();
    state = const SignedOut();
    await _switchTo(LocalIdentity.guest);
  }

  /// Permanently deletes the account (server function), then erases the
  /// account's local database on this device.
  ///
  /// Throws [AuthFailure] when the server refused or couldn't be reached, or
  /// Apple didn't confirm (see [AuthRepository.deleteAccount]): nothing
  /// changed. Otherwise the account is gone and this is signed out,
  /// even if the local file couldn't be erased
  /// ([AccountDeletion.localDataPending]): it is then recorded in
  /// [PendingErasures], never opened again, and erased on a later launch.
  Future<AccountDeletion> deleteAccount({bool confirmWithApple = true}) async {
    final current = state;
    if (current is! SignedIn) return AccountDeletion.complete;
    _deleting = true;
    try {
      await _repository.deleteAccount(confirmWithApple: confirmWithApple);
    } finally {
      _deleting = false;
    }
    state = const SignedOut();
    final identity = LocalIdentity.account(current.user.id);
    final stores = ref.read(activeLocalStoreProvider.notifier);
    var erased = false;
    try {
      // Notifications are cleared before the account's file is destroyed.
      await _reminders.changeIdentity(() async {
        erased = await stores.destroy(identity);
        await stores.switchTo(LocalIdentity.guest);
      });
    } on Object {
      // The guest store couldn't be opened; nothing of the account is
      // active (see LocalStoreController.destroy).
    }
    if (!erased) await _recordPendingErasure(identity);
    ref.read(subscriptionsProvider.notifier).reload();
    return erased ? AccountDeletion.complete : AccountDeletion.localDataPending;
  }

  Future<void> _recordPendingErasure(LocalIdentity identity) async {
    try {
      await ref.read(pendingErasuresProvider).add(identity);
    } on Object {
      // The file stays unreachable; only the automatic retry is lost.
    }
  }

  /// Erases this device's copy of the current identity's data, and
  /// returns whether that is confirmed. Never throws.
  ///
  /// Guest: permanently deletes local subscriptions and their history.
  /// Account: deletes the local cache, pending changes and sync state; the
  /// cloud copy is untouched and downloads again on the next sync.
  /// On failure the identity's store is reopened as it is, so retrying is
  /// safe.
  Future<bool> eraseThisDevice() async {
    final controller = ref.read(activeLocalStoreProvider.notifier);
    final identity = controller.identity;
    var erased = false;
    try {
      // The erased file takes its reminder scope with it: the old scope's
      // notifications are cleared first, and a new scope is generated.
      await _reminders.changeIdentity(() async {
        erased = await controller.destroy(identity);
        await controller.switchTo(identity);
      });
    } on Object {
      erased = false;
    }
    ref.read(subscriptionsProvider.notifier).reload();
    ref.invalidate(guestMigrationProvider);
    return erased;
  }

  /// The backend confirmed new details for the signed-in account (for
  /// example a verified email change). Applied only to the same account;
  /// never switches identity.
  void accountUpdated(AccountUser user) {
    final current = state;
    if (current is SignedIn && current.user.id == user.id) {
      state = SignedIn(user);
    }
  }

  /// Clears the "session expired" notice.
  void acknowledgeExpiry() {
    if (state case SignedOut(sessionExpired: true)) {
      state = const SignedOut();
    }
  }
}

/// How an account deletion ended once the server confirmed it.
enum AccountDeletion {
  /// The account and this device's copy are gone.
  complete,

  /// The account is gone, but its local file couldn't be erased yet.
  localDataPending,
}

final authControllerProvider = NotifierProvider<AuthController, AuthStatus>(
  AuthController.new,
);

/// The signed-in user, if any.
final currentAccountProvider = Provider<AccountUser?>((ref) {
  final status = ref.watch(authControllerProvider);
  return status is SignedIn ? status.user : null;
});

// ---- Guest-data migration ----------------------------------------------

/// Whether the signed-in account needs the user's decision about existing
/// guest data, with a summary for the consent screen.
sealed class GuestMigrationState {
  const GuestMigrationState();
}

final class NoGuestMigration extends GuestMigrationState {
  const NoGuestMigration();
}

final class GuestMigrationNeeded extends GuestMigrationState {
  const GuestMigrationNeeded(this.summary);

  final GuestDataSummary summary;
}

class GuestMigrationController extends AsyncNotifier<GuestMigrationState> {
  static const _service = GuestMigrationService();

  @override
  Future<GuestMigrationState> build() async {
    final account = ref.watch(activeLocalStoreProvider);
    if (account == null || account.identity.isGuest) {
      return const NoGuestMigration();
    }
    if (await _service.decisionFor(account) != null) {
      return const NoGuestMigration();
    }
    final summary = await _withGuest(
      (guest) async => _service.summarize(guest, account),
    );
    if (summary == null || summary.isEmpty) return const NoGuestMigration();
    return GuestMigrationNeeded(summary);
  }

  Future<T?> _withGuest<T>(Future<T> Function(LocalStore guest) action) async {
    final opener = ref.read(localStoreOpenerProvider);
    if (opener == null) return null;
    final guest = await opener.open(LocalIdentity.guest);
    try {
      return await action(guest);
    } finally {
      await guest.close();
    }
  }

  /// Uploads (merges) guest subscriptions into the account after consent.
  Future<int> merge() async {
    final account = ref.read(activeLocalStoreProvider);
    if (account == null || account.identity.isGuest) return 0;
    final copied =
        await _withGuest(
          (guest) => _service.merge(guest: guest, account: account),
        ) ??
        0;
    ref.read(subscriptionsProvider.notifier).reload();
    state = const AsyncData(NoGuestMigration());
    return copied;
  }

  /// Keeps guest data on this device only.
  Future<void> decline() async {
    final account = ref.read(activeLocalStoreProvider);
    if (account == null || account.identity.isGuest) return;
    await _service.decline(account);
    state = const AsyncData(NoGuestMigration());
  }
}

final guestMigrationProvider =
    AsyncNotifierProvider<GuestMigrationController, GuestMigrationState>(
      GuestMigrationController.new,
    );
