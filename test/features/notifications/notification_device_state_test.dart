import 'package:billfern/features/notifications/data/notification_device_state.dart';
import 'package:billfern/shared/data/app_preference_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Device-level permission history and isolation flag: they survive a
/// restart (a new instance over the same store) and hold nothing else.
void main() {
  test('starts empty', () {
    final state = StoredNotificationDeviceState(InMemoryAppPreferenceStore());
    expect(state.hasRequested, isFalse);
    expect(state.isPending, isFalse);
  });

  test('the permission request is remembered across restarts', () async {
    final store = InMemoryAppPreferenceStore();
    await StoredNotificationDeviceState(store).recordRequest();
    expect(StoredNotificationDeviceState(store).hasRequested, isTrue);
  });

  test('isolation pending survives a restart until cleared', () async {
    final store = InMemoryAppPreferenceStore();
    await StoredNotificationDeviceState(store).setPending(true);
    final restarted = StoredNotificationDeviceState(store);
    expect(restarted.isPending, isTrue);
    await restarted.setPending(false);
    expect(StoredNotificationDeviceState(store).isPending, isFalse);
    expect(store.read(NotificationDeviceKeys.isolationPending), isNull);
  });

  test('stores two flags and nothing else', () async {
    final store = InMemoryAppPreferenceStore();
    final state = StoredNotificationDeviceState(store);
    await state.recordRequest();
    await state.setPending(true);
    expect(NotificationDeviceKeys.all, {
      'notification_permission_requested',
      'notification_isolation_pending',
    });
    for (final key in NotificationDeviceKeys.all) {
      expect(store.read(key), 'true');
    }
  });

  test('the in-memory version behaves the same', () async {
    final state = InMemoryNotificationDeviceState();
    await state.recordRequest();
    await state.setPending(true);
    expect(state.hasRequested, isTrue);
    expect(state.isPending, isTrue);
  });
}
