import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_store.dart';
import '../data/pending_erasures.dart';
import 'subscription_providers.dart';

/// Opens identity-scoped databases. `main` overrides this with the
/// file-backed opener; tests use an in-memory sembast factory.
final localStoreOpenerProvider = Provider<LocalStoreOpener?>((ref) => null);

/// The store opened in `main` before the first frame (guest, or the
/// account whose session was restored). `null` in widget tests, where the
/// in-memory personal repository is used instead.
final initialLocalStoreProvider = Provider<LocalStore?>((ref) => null);

/// The local store of the current identity.
///
/// Switching identity opens the new database first, then swaps it in and
/// closes the old one, so the UI never sees another identity's data.
class LocalStoreController extends Notifier<LocalStore?> {
  @override
  LocalStore? build() => ref.watch(initialLocalStoreProvider);

  LocalIdentity get identity => state?.identity ?? LocalIdentity.guest;

  Future<void> _queue = Future.value();

  /// Runs [action] after every earlier switch has finished, so identity
  /// changes never interleave.
  Future<void> _serialized(Future<void> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.catchError((Object _) {});
    return next;
  }

  /// Switches to [identity]'s database (no-op when already active).
  Future<void> switchTo(LocalIdentity identity) =>
      _serialized(() => _switchTo(identity));

  Future<void> _switchTo(LocalIdentity identity) async {
    final current = state;
    if (current != null && current.identity == identity) return;
    final opener = ref.read(localStoreOpenerProvider);
    if (opener == null) return;
    final next = await opener.open(identity);
    state = next;
    await current?.close();
  }

  /// Permanently erases [identity]'s local database and returns whether
  /// the erasure is confirmed. Never throws.
  ///
  /// When it is the active store, it is closed first and a guest store
  /// takes its place, whatever the outcome, so the erased identity's
  /// in-memory data is never left on screen. If even that guest store
  /// can't be opened, no store is active (empty, session-only) rather than
  /// the closed one.
  Future<bool> destroy(LocalIdentity identity) async {
    var erased = false;
    await _serialized(() async => erased = await _destroy(identity));
    return erased;
  }

  Future<bool> _destroy(LocalIdentity identity) async {
    final opener = ref.read(localStoreOpenerProvider);
    if (opener == null) return true;
    final current = state;
    final active = current != null && current.identity == identity;
    if (active) {
      try {
        await current.close();
      } on Object {
        // Deleting the file below is what matters.
      }
    }
    var erased = true;
    try {
      await opener.destroy(identity);
    } on Object {
      erased = false;
    }
    if (!active) return erased;
    try {
      state = await opener.open(LocalIdentity.guest);
      return erased;
    } on Object {
      state = null;
      return false;
    }
  }
}

final activeLocalStoreProvider =
    NotifierProvider<LocalStoreController, LocalStore?>(
      LocalStoreController.new,
    );

/// Account databases still to be erased from this device.
final pendingErasuresProvider = Provider<PendingErasures>(
  (ref) => PendingErasures(ref.watch(appPreferenceStoreProvider)),
);
