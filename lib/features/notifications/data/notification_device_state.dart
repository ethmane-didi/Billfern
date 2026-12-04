import '../../../shared/data/app_preference_store.dart';

/// Whether Billfern has ever asked for notification permission on this
/// installation.
///
/// Neither platform's plugin API tells "never asked" from "refused", so a
/// disabled state is reported as `notDetermined` until a request has been
/// made, and as `denied` afterwards (specification section 9.3). The
/// operating system stays the source of truth for the current
/// authorization; this only records that a request happened.
///
/// Device-level, not per identity: the operating-system permission belongs
/// to the app installation, not to a Billfern account.
abstract interface class PermissionRequestHistory {
  bool get hasRequested;

  Future<void> recordRequest();
}

/// Whether notifications from a previous identity may still be pending or
/// delivered (specification section 8.1, `isolationPending`).
///
/// Set **before** cleanup starts and cleared only once cleanup is verified,
/// so an app killed in between retries the cleanup on its next launch and
/// schedules nothing for the new identity until then. Device-level: it
/// describes the device's notification centre, not an account.
abstract interface class IsolationFlag {
  bool get isPending;

  Future<void> setPending(bool pending);
}

/// In-memory history and flag: tests and the defaults.
class InMemoryNotificationDeviceState
    implements PermissionRequestHistory, IsolationFlag {
  InMemoryNotificationDeviceState({
    bool hasRequested = false,
    bool isPending = false,
  }) : _requested = hasRequested,
       _pending = isPending;

  bool _requested;
  bool _pending;

  @override
  bool get hasRequested => _requested;

  @override
  Future<void> recordRequest() async => _requested = true;

  @override
  bool get isPending => _pending;

  @override
  Future<void> setPending(bool pending) async => _pending = pending;
}

/// The device-level notification state in the app's small settings store
/// (`shared_preferences` in `main`). Holds two flags and nothing else: no
/// notification content, identifiers or account data.
class StoredNotificationDeviceState
    implements PermissionRequestHistory, IsolationFlag {
  const StoredNotificationDeviceState(this._store);

  final AppPreferenceStore _store;

  static const String _true = 'true';

  @override
  bool get hasRequested =>
      _store.read(NotificationDeviceKeys.permissionRequested) == _true;

  @override
  Future<void> recordRequest() =>
      _store.write(NotificationDeviceKeys.permissionRequested, _true);

  @override
  bool get isPending =>
      _store.read(NotificationDeviceKeys.isolationPending) == _true;

  @override
  Future<void> setPending(bool pending) => pending
      ? _store.write(NotificationDeviceKeys.isolationPending, _true)
      : _store.remove(NotificationDeviceKeys.isolationPending);
}

/// Keys of [StoredNotificationDeviceState]; `main` adds them to the
/// settings cache allow-list.
abstract final class NotificationDeviceKeys {
  static const String permissionRequested = 'notification_permission_requested';
  static const String isolationPending = 'notification_isolation_pending';
  static const Set<String> all = {permissionRequested, isolationPending};
}
