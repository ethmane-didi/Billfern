import 'dart:async';

import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/data/notification_tap_buffer.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:billfern/features/notifications/domain/reminder_planner.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';

/// A deterministic in-memory operating system for reminder tests
/// (specification section 16.2).
///
/// It behaves like the real gateway (scheduling an existing id replaces
/// it; the lead time is re-checked with the injected clock; cancel removes
/// pending and delivered) and adds failure injection, a call log, a
/// concurrency probe and hooks that run in the middle of a call.
class FakeNotificationGateway implements NotificationGateway {
  FakeNotificationGateway({required this.now, this.isSupported = true});

  DateTime Function() now;

  @override
  final bool isSupported;

  bool initializeResult = true;
  NotificationPermission permissionValue = NotificationPermission.granted;
  NotificationPermission requestResult = NotificationPermission.granted;
  int requestPermissionCalls = 0;

  /// The OS pending list (insertion order) and each request's fire time.
  final Map<int, PendingNotification> pendingById = {};
  final Map<int, DateTime> fireAtById = {};

  /// Shown notifications still in the notification centre.
  final Map<int, String?> deliveredById = {};

  /// Every call, in order: `pending`, `schedule:<id>`, `cancel:<id>`, …
  final List<String> log = [];

  // ---- failure injection ----
  bool failInitialize = false;
  bool failPermission = false;
  bool failPending = false;
  bool failDelivered = false;
  bool failCancelAll = false;

  /// `cancelAll` succeeds but the OS keeps everything (verified later).
  bool cancelAllKeepsEverything = false;
  bool failEveryCancel = false;
  final Set<int> failCancelIds = {};
  final Set<int> failScheduleIds = {};

  /// Schedules after this many successful ones fail.
  int? failSchedulesAfter;

  /// Quirk: every schedule also leaves an extra copy under [id] + offset.
  int? duplicateOffset;

  /// Runs inside `schedule`, before the request is stored (mid-await).
  Future<void> Function(PlannedReminder reminder)? onSchedule;

  /// Runs inside `pending`, before the list is returned (mid-await).
  Future<void> Function()? onPending;

  int _scheduled = 0;
  int _inFlight = 0;
  int maxInFlight = 0;

  final NotificationTapBuffer tapBuffer = NotificationTapBuffer();
  NotificationTap? launchTap;

  Future<T> _op<T>(String name, FutureOr<T> Function() body) async {
    _inFlight++;
    if (_inFlight > maxInFlight) maxInFlight = _inFlight;
    log.add(name);
    try {
      await Future<void>.delayed(Duration.zero);
      return await body();
    } finally {
      _inFlight--;
    }
  }

  static Never _fail(NotificationOperation operation) =>
      throw NotificationGatewayException(
        operation,
        NotificationFailure.platform,
      );

  // ---- test helpers ----

  /// Calls of [name] (`schedule`, `cancel`, …) in the log.
  List<String> calls(String name) => [
    for (final entry in log)
      if (entry == name || entry.startsWith('$name:')) entry,
  ];

  /// Clears the log (and the concurrency probe).
  void resetLog() {
    log.clear();
    maxInFlight = 0;
  }

  /// Mutating calls only (schedule, cancel, cancelAll).
  List<String> get mutations => [
    for (final entry in log)
      if (entry.startsWith('schedule:') ||
          entry.startsWith('cancel:') ||
          entry == 'cancelAll')
        entry,
  ];

  List<ReminderPayload?> get pendingPayloads => [
    for (final request in pendingById.values)
      ReminderPayload.decode(request.payload),
  ];

  /// Keys of decodable pending requests, in OS order.
  List<String> get pendingKeys => [
    for (final payload in pendingPayloads)
      if (payload != null) payload.key,
  ];

  /// Puts [reminder] in the pending list as if scheduled earlier.
  void seed(PlannedReminder reminder) {
    pendingById[reminder.notificationId] = _request(reminder);
    fireAtById[reminder.notificationId] = reminder.fireAt;
  }

  void seedRaw(int id, String? payload) => pendingById[id] =
      PendingNotification(id: id, title: 'x', body: 'y', payload: payload);

  /// The OS shows pending request [id] (it moves to delivered).
  void deliver(int id) {
    final request = pendingById.remove(id);
    fireAtById.remove(id);
    if (request != null) deliveredById[id] = request.payload;
  }

  /// The plugin reports a tap (warm).
  void tap(int id, String? payload) => tapBuffer.add(
    NotificationTap.fromRaw(
      notificationId: id,
      rawPayload: payload,
      launchedApp: false,
    ),
  );

  static PendingNotification _request(PlannedReminder reminder) =>
      PendingNotification(
        id: reminder.notificationId,
        title: reminder.title,
        body: reminder.body,
        payload: reminder.payload.encode(),
      );

  // ---- NotificationGateway ----

  @override
  Stream<NotificationTap> get taps => tapBuffer.stream;

  @override
  void discardPendingTaps() {
    log.add('discardTaps');
    tapBuffer.clear();
  }

  @override
  Future<bool> initialize() => _op('initialize', () {
    if (failInitialize) _fail(NotificationOperation.initialize);
    return initializeResult;
  });

  @override
  Future<NotificationTap?> takeLaunchTap() async {
    final tap = launchTap;
    launchTap = null;
    return tap;
  }

  @override
  Future<NotificationPermission> permission() => _op('permission', () {
    if (failPermission) _fail(NotificationOperation.permission);
    return permissionValue;
  });

  @override
  Future<NotificationPermission> requestPermission() =>
      _op('requestPermission', () {
        requestPermissionCalls++;
        permissionValue = requestResult;
        return requestResult;
      });

  @override
  Future<List<PendingNotification>> pending() => _op('pending', () async {
    if (failPending) _fail(NotificationOperation.pending);
    await onPending?.call();
    return List.of(pendingById.values);
  });

  @override
  Future<List<DeliveredNotification>> delivered() => _op('delivered', () {
    if (failDelivered) _fail(NotificationOperation.delivered);
    return [
      for (final MapEntry(:key, :value) in deliveredById.entries)
        DeliveredNotification(id: key, payload: value),
    ];
  });

  @override
  Future<void> schedule(PlannedReminder reminder) =>
      _op('schedule:${reminder.notificationId}', () async {
        await onSchedule?.call(reminder);
        if (reminder.fireAt.difference(now()) <= ReminderLimits.minimumLead) {
          throw const NotificationGatewayException(
            NotificationOperation.schedule,
            NotificationFailure.tooSoon,
          );
        }
        final limit = failSchedulesAfter;
        if (failScheduleIds.contains(reminder.notificationId) ||
            (limit != null && _scheduled >= limit)) {
          _fail(NotificationOperation.schedule);
        }
        _scheduled++;
        seed(reminder);
        final offset = duplicateOffset;
        if (offset != null) {
          pendingById[reminder.notificationId + offset] = _request(reminder);
        }
      });

  @override
  Future<void> cancel(int id) => _op('cancel:$id', () {
    if (failEveryCancel || failCancelIds.contains(id)) {
      _fail(NotificationOperation.cancel);
    }
    pendingById.remove(id);
    fireAtById.remove(id);
    deliveredById.remove(id);
  });

  @override
  Future<void> cancelAll() => _op('cancelAll', () {
    if (failCancelAll) _fail(NotificationOperation.cancelAll);
    if (cancelAllKeepsEverything) return;
    pendingById.clear();
    fireAtById.clear();
    deliveredById.clear();
  });
}

/// A scriptable [TimeZoneResolver].
class FakeTimeZoneResolver implements TimeZoneResolver {
  FakeTimeZoneResolver(this.resolution);

  ZoneResolution resolution;

  /// Whether the rules agree with the OS at the checked instants.
  bool agrees = true;
  ZoneResolution fallback = const ZoneDeferred(ZoneDeferralReason.unverified);
  int resolveCalls = 0;
  final List<DateTime> checkedInstants = [];

  @override
  Future<ZoneResolution> resolve() async {
    resolveCalls++;
    return resolution;
  }

  @override
  Future<bool> agreesWithPlatform(
    ZoneRules rules,
    Iterable<DateTime> instants,
  ) async {
    checkedInstants
      ..clear()
      ..addAll(instants);
    return agrees;
  }

  @override
  Future<ZoneResolution> platformFallback() async => fallback;
}

/// Records timers instead of starting them; tests fire them explicitly.
class FakeTimers {
  final List<FakeTimer> created = [];

  Timer call(Duration duration, void Function() callback) {
    final timer = FakeTimer(duration, callback);
    created.add(timer);
    return timer;
  }

  List<FakeTimer> get active => [
    for (final timer in created)
      if (timer.isActive) timer,
  ];
}

class FakeTimer implements Timer {
  FakeTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  /// Fires the timer (once).
  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;
}
