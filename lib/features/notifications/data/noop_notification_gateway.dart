import '../domain/planned_reminder.dart';
import 'notification_gateway.dart';

/// [NotificationGateway] for platforms without local notifications
/// (desktop, web) and the default in tests: permission is
/// [NotificationPermission.unsupported], nothing is ever pending, and
/// mutating calls do nothing.
class NoopNotificationGateway implements NotificationGateway {
  const NoopNotificationGateway();

  @override
  bool get isSupported => false;

  @override
  Future<bool> initialize() async => false;

  @override
  void discardPendingTaps() {}

  @override
  Stream<NotificationTap> get taps => const Stream.empty();

  @override
  Future<NotificationTap?> takeLaunchTap() async => null;

  @override
  Future<NotificationPermission> permission() async =>
      NotificationPermission.unsupported;

  @override
  Future<NotificationPermission> requestPermission() async =>
      NotificationPermission.unsupported;

  @override
  Future<List<PendingNotification>> pending() async => const [];

  @override
  Future<List<DeliveredNotification>> delivered() async => const [];

  @override
  Future<void> schedule(PlannedReminder reminder) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}
}
