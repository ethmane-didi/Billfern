import 'package:billfern/shared/data/local_store.dart';

/// A [LocalStoreOpener] whose erasures and opens can be made to fail, to
/// test what the user sees when the device refuses to delete a file.
class FlakyOpener implements LocalStoreOpener {
  FlakyOpener(this._inner);

  final LocalStoreOpener _inner;

  /// Identities whose files refuse to be deleted.
  final Set<LocalIdentity> failDestroy = {};

  /// Identities whose files refuse to open.
  final Set<LocalIdentity> failOpen = {};

  int destroyCalls = 0;

  @override
  Future<LocalStore> open(LocalIdentity identity) {
    if (failOpen.contains(identity)) {
      return Future.error(StateError('open refused'));
    }
    return _inner.open(identity);
  }

  @override
  Future<void> destroy(LocalIdentity identity) {
    destroyCalls++;
    if (failDestroy.contains(identity)) {
      return Future.error(StateError('delete refused'));
    }
    return _inner.destroy(identity);
  }
}
