import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../domain/planned_reminder.dart';
import '../domain/reminder_identity.dart';
import '../domain/reminder_payload.dart';
import '../domain/reminder_planner.dart';
import 'notification_device_state.dart';
import 'notification_gateway.dart';
import 'notification_tap_buffer.dart';
import 'time_zone_database.dart';

/// [NotificationGateway] over `flutter_local_notifications` 23.0.4 on iOS
/// and Android (specification sections 3.1, 9 and 15).
///
/// - [initialize] runs once and **never requests permission** (the Darwin
///   request flags are all off; Android has no prompt at initialization).
/// - Reminders are scheduled at their absolute `fireAt` instant, passed to
///   the plugin in UTC, so the native side never re-applies its own
///   daylight-saving rules to Billfern's times (section 10.2).
/// - Android uses approximate scheduling
///   ([AndroidScheduleMode.inexactAllowWhileIdle]; approved decision D3)
///   and private lock-screen visibility (section 13.2).
/// - Payloads are validated before scheduling and decoded strictly on taps.
///   Taps are buffered until someone listens ([NotificationTapBuffer]).
/// - Whether permission was ever requested is kept in a device-level
///   [PermissionRequestHistory], so a refusal still reads as `denied` after
///   a restart. The operating system stays the source of truth for the
///   current authorization.
/// - Platform errors become [NotificationGatewayException]s without any
///   platform message, text or payload. Nothing is logged.
class PluginNotificationGateway implements NotificationGateway {
  PluginNotificationGateway({
    required this._now,
    FlutterLocalNotificationsPlugin? plugin,
    PermissionRequestHistory? permissionHistory,
    NotificationTapBuffer? taps,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _history = permissionHistory ?? InMemoryNotificationDeviceState(),
       _taps = taps ?? NotificationTapBuffer();

  final DateTime Function() _now;
  final FlutterLocalNotificationsPlugin _plugin;
  final PermissionRequestHistory _history;
  final NotificationTapBuffer _taps;

  /// Android small icon: the neutral monochrome bell (approved decision D8,
  /// `android/app/src/main/res/drawable/ic_stat_reminder.xml`).
  static const String androidSmallIcon = 'ic_stat_reminder';

  static const InitializationSettings initializationSettings =
      InitializationSettings(
        android: AndroidInitializationSettings(androidSmallIcon),
        iOS: DarwinInitializationSettings(
          // Permission is requested only after a deliberate user action.
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
          requestProvisionalPermission: false,
          // Shown while Billfern is open (section 9.1); no badge.
          defaultPresentAlert: true,
          defaultPresentBanner: true,
          defaultPresentList: true,
          defaultPresentSound: true,
          defaultPresentBadge: false,
        ),
      );

  static const AndroidNotificationChannel androidChannel =
      AndroidNotificationChannel(
        ReminderChannel.id,
        ReminderChannel.name,
        description: ReminderChannel.description,
        showBadge: false,
      );

  static const NotificationDetails notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      ReminderChannel.id,
      ReminderChannel.name,
      channelDescription: ReminderChannel.description,
      channelShowBadge: false,
      icon: androidSmallIcon,
      groupKey: ReminderChannel.groupKey,
      category: AndroidNotificationCategory.reminder,
      // Secure lock screens show the system's redacted version.
      visibility: NotificationVisibility.private,
    ),
    iOS: DarwinNotificationDetails(
      threadIdentifier: ReminderChannel.threadIdentifier,
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentSound: true,
      presentBadge: false,
      interruptionLevel: InterruptionLevel.active,
    ),
  );

  Future<bool>? _initialization;
  bool _launchTapTaken = false;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  bool get isSupported => true;

  @override
  Stream<NotificationTap> get taps => _taps.stream;

  @override
  void discardPendingTaps() => _taps.clear();

  @override
  Future<bool> initialize() {
    return _initialization ??= _initialize().then((ready) {
      if (!ready) _initialization = null;
      return ready;
    });
  }

  Future<bool> _initialize() async {
    try {
      // On iOS the plugin's result reflects permission, not readiness;
      // completing without an error is what matters.
      await _plugin.initialize(
        settings: initializationSettings,
        onDidReceiveNotificationResponse: _onResponse,
      );
      await _android?.createNotificationChannel(androidChannel);
      return true;
    } on Object {
      return false;
    }
  }

  void _onResponse(NotificationResponse response) {
    // Billfern's notifications have no actions; only taps open the app.
    if (response.notificationResponseType !=
        NotificationResponseType.selectedNotification) {
      return;
    }
    _taps.add(
      NotificationTap.fromRaw(
        notificationId: response.id,
        rawPayload: response.payload,
        launchedApp: false,
      ),
    );
  }

  @override
  Future<NotificationTap?> takeLaunchTap() async {
    if (_launchTapTaken) return null;
    _launchTapTaken = true;
    return _guard(NotificationOperation.launchDetails, () async {
      final details = await _plugin.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details == null || !details.didNotificationLaunchApp) return null;
      if (response == null) return null;
      final tap = NotificationTap.fromRaw(
        notificationId: response.id,
        rawPayload: response.payload,
        launchedApp: true,
      );
      // The same response reported again as a warm tap is dropped.
      _taps.markDelivered(
        NotificationTap(
          notificationId: tap.notificationId,
          payload: tap.payload,
          launchedApp: false,
        ),
      );
      return tap;
    });
  }

  @override
  Future<NotificationPermission> permission() =>
      _guard(NotificationOperation.permission, () async {
        final android = _android;
        if (android != null) {
          return _fromEnabled(await android.areNotificationsEnabled());
        }
        final ios = _ios;
        if (ios != null) {
          final options = await ios.checkPermissions();
          return _fromEnabled(options?.isEnabled);
        }
        return NotificationPermission.unsupported;
      });

  @override
  Future<NotificationPermission> requestPermission() =>
      _guard(NotificationOperation.requestPermission, () async {
        final bool? granted;
        final android = _android;
        final ios = _ios;
        if (android != null) {
          granted = await android.requestNotificationsPermission();
        } else if (ios != null) {
          // Section 11: alerts and sounds, no badge, not provisional (D7).
          granted = await ios.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          );
        } else {
          return NotificationPermission.unsupported;
        }
        if (granted == null) return NotificationPermission.unsupported;
        try {
          await _history.recordRequest();
        } on Object {
          // The answer still stands; only the "asked before" note is lost.
        }
        return granted
            ? NotificationPermission.granted
            : NotificationPermission.denied;
      });

  NotificationPermission _fromEnabled(bool? enabled) => switch (enabled) {
    null => NotificationPermission.unsupported,
    true => NotificationPermission.granted,
    // Off after a request (refused, or granted and later turned off in
    // Settings): denied. Off without any request yet: not determined.
    false =>
      _history.hasRequested
          ? NotificationPermission.denied
          : NotificationPermission.notDetermined,
  };

  @override
  Future<List<PendingNotification>> pending() =>
      _guard(NotificationOperation.pending, () async {
        final requests = await _plugin.pendingNotificationRequests();
        return [
          for (final request in requests)
            PendingNotification(
              id: request.id,
              title: request.title,
              body: request.body,
              payload: request.payload,
            ),
        ];
      });

  @override
  Future<List<DeliveredNotification>> delivered() =>
      _guard(NotificationOperation.delivered, () async {
        final active = await _plugin.getActiveNotifications();
        return [
          for (final notification in active)
            if (notification.id != null)
              DeliveredNotification(
                id: notification.id!,
                payload: notification.payload,
              ),
        ];
      });

  @override
  Future<void> schedule(PlannedReminder reminder) =>
      _guard(NotificationOperation.schedule, () async {
        final id = reminder.notificationId;
        if (id < 1 || id > ReminderIdentity.maxId) {
          throw const NotificationGatewayException(
            NotificationOperation.schedule,
            NotificationFailure.invalid,
          );
        }
        final payload = reminder.payload.encode();
        if (ReminderPayload.decode(payload) != reminder.payload) {
          throw const NotificationGatewayException(
            NotificationOperation.schedule,
            NotificationFailure.invalid,
          );
        }
        // Re-checked immediately before the call (section 6.2).
        if (reminder.fireAt.difference(_now()) <= ReminderLimits.minimumLead) {
          throw const NotificationGatewayException(
            NotificationOperation.schedule,
            NotificationFailure.tooSoon,
          );
        }
        await _plugin.zonedSchedule(
          id: id,
          title: reminder.title,
          body: reminder.body,
          scheduledDate: scheduledDate(reminder.fireAt),
          notificationDetails: notificationDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        );
      });

  @override
  Future<void> cancel(int id) =>
      _guard(NotificationOperation.cancel, () => _plugin.cancel(id: id));

  @override
  Future<void> cancelAll() =>
      _guard(NotificationOperation.cancelAll, _plugin.cancelAll);

  /// [fireAt] as the plugin's zoned date: the same instant, in UTC.
  static tz.TZDateTime scheduledDate(DateTime fireAt) =>
      tz.TZDateTime.from(fireAt.toUtc(), BundledTimeZones.utc);

  /// Stops delivering taps (tests and disposal).
  Future<void> dispose() => _taps.close();

  /// Initializes first, then runs [action]; every failure becomes a
  /// [NotificationGatewayException] without platform details.
  Future<T> _guard<T>(
    NotificationOperation operation,
    Future<T> Function() action,
  ) async {
    if (!await initialize()) {
      throw NotificationGatewayException(
        operation,
        NotificationFailure.platform,
      );
    }
    try {
      return await action();
    } on NotificationGatewayException {
      rethrow;
    } on ArgumentError {
      throw NotificationGatewayException(
        operation,
        NotificationFailure.invalid,
      );
    } on Object {
      throw NotificationGatewayException(
        operation,
        NotificationFailure.platform,
      );
    }
  }
}
