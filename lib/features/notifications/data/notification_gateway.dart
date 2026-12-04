import 'package:flutter/foundation.dart';

import '../domain/planned_reminder.dart';

/// Notification permission as the operating system reports it
/// (specification section 9.3).
enum NotificationPermission {
  /// Never asked.
  notDetermined,
  granted,

  /// Refused, or turned off in the system settings.
  denied,

  /// The platform has no local notifications (desktop, tests).
  unsupported,
}

/// A request the operating system holds. The plugin returns only these
/// four fields (no scheduled time), which is why payloads carry a schedule
/// fingerprint.
@immutable
class PendingNotification {
  const PendingNotification({
    required this.id,
    this.title,
    this.body,
    this.payload,
  });

  final int id;
  final String? title;
  final String? body;
  final String? payload;

  @override
  bool operator ==(Object other) =>
      other is PendingNotification &&
      other.id == id &&
      other.title == title &&
      other.body == body &&
      other.payload == payload;

  @override
  int get hashCode => Object.hash(id, title, body, payload);

  @override
  String toString() => 'PendingNotification(#$id)';
}

/// The one interface over the native notification plugin.
///
/// **N1 defines the contract only.** The plugin implementation, a no-op for
/// unsupported platforms and a fake for tests arrive in N2; nothing in N1
/// can schedule an operating-system notification or request permission.
/// From N3, only the serial `NotificationOperationQueue` may call the
/// mutating methods, and permission is requested only after a deliberate
/// user action.
abstract interface class NotificationGateway {
  /// The current permission, without prompting.
  Future<NotificationPermission> permission();

  /// Shows the system prompt. Called only after a deliberate user action.
  Future<NotificationPermission> requestPermission();

  /// Every pending request (the source of truth for reconciliation).
  Future<List<PendingNotification>> pending();

  /// Schedules [reminder] at its `fireAt`, replacing any request with the
  /// same id. Implementations re-check the lead time against the injected
  /// clock immediately before the call.
  Future<void> schedule(PlannedReminder reminder);

  /// Cancels the request (and, on iOS, the delivered notification) [id].
  Future<void> cancel(int id);

  /// Cancels every pending and delivered notification of the app.
  Future<void> cancelAll();
}
