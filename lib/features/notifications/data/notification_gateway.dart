import 'package:flutter/foundation.dart';

import '../domain/planned_reminder.dart';
import '../domain/reminder_payload.dart';

/// Notification permission as the operating system reports it
/// (specification section 9.3).
enum NotificationPermission {
  /// Never asked (or, where the platform can't tell, not yet refused in
  /// this session).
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

  // Never prints text or payloads (section 13.1).
  @override
  String toString() => 'PendingNotification(#$id)';
}

/// A notification already shown and still in the notification centre.
/// Only the id and payload are kept: enough to find another identity's
/// notifications (N3), and no text.
@immutable
class DeliveredNotification {
  const DeliveredNotification({required this.id, this.payload});

  final int id;
  final String? payload;

  @override
  bool operator ==(Object other) =>
      other is DeliveredNotification &&
      other.id == id &&
      other.payload == payload;

  @override
  int get hashCode => Object.hash(id, payload);

  @override
  String toString() => 'DeliveredNotification(#$id)';
}

/// The user tapped a notification (warm: while running; cold: it launched
/// the app).
///
/// The raw payload is decoded strictly at the boundary and never kept:
/// [payload] is `null` when it was missing or malformed, so nothing
/// downstream can navigate from unvalidated data (section 12.2). Routing,
/// including the identity check, is N5's job.
@immutable
class NotificationTap {
  const NotificationTap({
    required this.notificationId,
    required this.payload,
    required this.launchedApp,
  });

  /// Decodes [rawPayload] strictly; anything malformed becomes `null`.
  factory NotificationTap.fromRaw({
    required int? notificationId,
    required String? rawPayload,
    required bool launchedApp,
  }) => NotificationTap(
    notificationId: notificationId,
    payload: ReminderPayload.decode(rawPayload),
    launchedApp: launchedApp,
  );

  final int? notificationId;

  /// The validated payload, or `null` if it was missing or malformed.
  final ReminderPayload? payload;

  /// Whether this tap started the app (cold start).
  final bool launchedApp;

  bool get isMalformed => payload == null;

  @override
  bool operator ==(Object other) =>
      other is NotificationTap &&
      other.notificationId == notificationId &&
      other.payload == payload &&
      other.launchedApp == launchedApp;

  @override
  int get hashCode => Object.hash(notificationId, payload, launchedApp);

  @override
  String toString() =>
      'NotificationTap(#$notificationId, '
      '${isMalformed ? 'malformed' : payload!.kind.name}'
      '${launchedApp ? ', launch' : ''})';
}

/// The gateway operation that failed.
enum NotificationOperation {
  initialize,
  permission,
  requestPermission,
  pending,
  delivered,
  schedule,
  cancel,
  cancelAll,
  launchDetails,
}

/// Why a gateway operation failed. Recoverable: callers record a status and
/// retry on the next trigger.
enum NotificationFailure {
  /// The platform reported an error.
  platform,

  /// The reminder would fire within `ReminderLimits.minimumLead` (or is in
  /// the past); it was not scheduled.
  tooSoon,

  /// The request was rejected before reaching the platform (for example an
  /// invalid id or oversize payload).
  invalid,
}

/// A recoverable gateway failure. It never carries platform messages,
/// notification text or payloads, so it is safe to log (section 13.1).
class NotificationGatewayException implements Exception {
  const NotificationGatewayException(this.operation, this.failure);

  final NotificationOperation operation;
  final NotificationFailure failure;

  @override
  String toString() =>
      'NotificationGatewayException(${operation.name}: ${failure.name})';
}

/// The one interface over the native notification plugin.
///
/// Implementations: `PluginNotificationGateway` (iOS and Android),
/// `NoopNotificationGateway` (unsupported platforms and the default in
/// tests), and a fake in tests. From N3, only the serial
/// `NotificationOperationQueue` may call the mutating methods, and
/// permission is requested only after a deliberate user action.
///
/// Failures surface as [NotificationGatewayException].
abstract interface class NotificationGateway {
  /// Whether this platform has local notifications at all (iOS and
  /// Android). `false` means nothing is ever scheduled, cancelled or
  /// verified, and no isolation is needed.
  bool get isSupported;

  /// Initializes the plugin once (later calls return the first result).
  /// **Never asks for permission.** Returns whether the platform is ready;
  /// a failed initialization may be retried.
  Future<bool> initialize();

  /// Taps on Billfern notifications while the app is running. Taps that
  /// arrive before anything listens are buffered (bounded, in memory only,
  /// without duplicates) and delivered to the first listener.
  Stream<NotificationTap> get taps;

  /// Drops buffered taps nobody has received yet. Called on every identity
  /// change, so a previous session's tap never reaches the next identity.
  void discardPendingTaps();

  /// The tap that launched the app, if any. Returned **once**; later calls
  /// return `null`.
  Future<NotificationTap?> takeLaunchTap();

  /// The current permission, without prompting.
  Future<NotificationPermission> permission();

  /// Shows the system prompt. Called only after a deliberate user action.
  Future<NotificationPermission> requestPermission();

  /// Every pending request (the source of truth for reconciliation).
  Future<List<PendingNotification>> pending();

  /// Notifications already shown and still in the notification centre
  /// (empty where the platform can't list them).
  Future<List<DeliveredNotification>> delivered();

  /// Schedules [reminder] at its `fireAt`, replacing any request with the
  /// same id. Implementations re-check the lead time against the injected
  /// clock immediately before the call.
  Future<void> schedule(PlannedReminder reminder);

  /// Cancels the request (and the delivered notification) [id].
  Future<void> cancel(int id);

  /// Cancels every pending and delivered notification of the app. Billfern
  /// posts no other notifications, so this clears exactly Billfern's.
  Future<void> cancelAll();
}
