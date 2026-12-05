import '../../../shared/models/subscription.dart';
import '../data/notification_device_state.dart';
import '../data/notification_gateway.dart';
import '../data/notification_preferences_repository.dart';
import '../domain/notification_preferences.dart';
import '../domain/planned_reminder.dart';
import '../domain/reminder_override.dart';
import '../domain/reminder_payload.dart';
import '../domain/reminder_planner.dart';
import '../domain/time_zone.dart';
import 'notification_operation_queue.dart';
import 'reminder_schedule_status.dart';

/// What scheduling reads for the active identity: its own reminder
/// settings and its **personal** subscriptions (never sample data, D5).
class ReminderTarget {
  const ReminderTarget({required this.settings, required this.subscriptions});

  final NotificationPreferencesRepository settings;

  /// The identity's current personal subscriptions.
  final List<Subscription> Function() subscriptions;
}

/// The one serialized, identity-aware reconciler (specification section 8).
///
/// - The operating system's pending list is the **only** source of truth:
///   there is no scheduling ledger. Each reconcile diffs the desired plan
///   against it by notification id, key and versioned fingerprint, cancels
///   what is stale, schedules what is missing (nearest first), keeps what
///   matches, then verifies the cap and the absence of duplicate keys.
/// - Every mutation and permission request goes through one
///   [NotificationOperationQueue]; identity changes advance its generation
///   synchronously and every platform call is preceded by a generation
///   check.
/// - Identity changes clear every pending and delivered notification
///   before the store switches. If that can't be verified, the scheduler
///   stays [isolationPending] (persisted in [IsolationFlag]) and schedules
///   nothing until a later run verifies the cleanup. Cleanup failures never
///   stop the account operation itself.
/// - Failures are isolated per call and recorded by category only; nothing
///   logs text, payloads, ids, names or prices.
class NotificationScheduler {
  NotificationScheduler({
    required this._gateway,
    required this._resolver,
    required this._now,
    required this._target,
    IsolationFlag? isolation,
    NotificationOperationQueue? queue,
    this._locale,
  }) : _isolation = isolation ?? InMemoryNotificationDeviceState(),
       _queue = queue ?? NotificationOperationQueue() {
    _isolationPending = _isolation.isPending;
  }

  final NotificationGateway _gateway;
  final TimeZoneResolver _resolver;
  final DateTime Function() _now;
  final ReminderTarget? Function() _target;
  final IsolationFlag _isolation;
  final NotificationOperationQueue _queue;
  final String? _locale;

  bool _isolationPending = false;
  int _changingIdentity = 0;
  ReminderScheduleStatus _status = ReminderScheduleStatus.idle;

  bool get isSupported => _gateway.isSupported;

  /// Scheduling is blocked until a previous session's notifications are
  /// verified gone (section 8.1).
  bool get isolationPending => _isolationPending;

  /// An identity change is in progress (its store switch hasn't finished).
  bool get isChangingIdentity => _changingIdentity > 0;

  int get generation => _queue.generation;

  ReminderScheduleStatus get status => _status;

  /// Queues a reconcile for the current identity.
  Future<ReminderScheduleStatus> reconcile() {
    final generation = _queue.generation;
    return _queue.run(() async {
      try {
        return await _reconcile(generation);
      } on Object {
        // Unexpected: record a recoverable status; the next trigger retries.
        return _publish(
          generation,
          const ReminderScheduleStatus(ReminderScheduleState.updateFailed),
        );
      }
    });
  }

  /// The current permission, **without prompting**; serialized with every
  /// other operation. Throws [NotificationGatewayException] when the
  /// platform can't be initialized or read.
  Future<NotificationPermission> readPermission() => _queue.run(() async {
    if (!isSupported) return NotificationPermission.unsupported;
    if (!await _initialize()) {
      throw const NotificationGatewayException(
        NotificationOperation.initialize,
        NotificationFailure.platform,
      );
    }
    return _gateway.permission();
  });

  /// Applies [change] to the **latest** stored preferences of [expected],
  /// serialized with every other operation, so a reconcile's own writes
  /// (scope, zone, legacy seeding) are never lost and rapid edits compose.
  ///
  /// Writes nothing and returns `null` when the identity changed since
  /// [generation] or [expected] is no longer the active identity's
  /// repository: a screen left open across a sign-in or sign-out never
  /// writes into another identity. Storage errors propagate.
  Future<NotificationPreferences?> updatePreferences({
    required NotificationPreferencesRepository expected,
    required int generation,
    required NotificationPreferences Function(NotificationPreferences) change,
  }) => _queue.run(() async {
    if (!_queue.isCurrent(generation)) return null;
    if (!identical(_target()?.settings, expected)) return null;
    final current = expected.settings.preferences;
    final next = change(current);
    if (next == current) return current;
    return expected.savePreferences(next);
  });

  /// Stores one subscription's reminder choice (Default, Off or Custom) in
  /// [expected], serialized with every other operation (N5).
  ///
  /// Returns `false` and writes nothing when the identity changed since
  /// [generation], [expected] is no longer the active identity's
  /// repository, or the subscription isn't one of that identity's current
  /// personal subscriptions (sample data, deleted or ended). Storage errors
  /// propagate. The legacy synced `Subscription.reminder` field is never
  /// written.
  Future<bool> setOverride({
    required NotificationPreferencesRepository expected,
    required int generation,
    required ReminderOverride override,
  }) => _queue.run(() async {
    if (!_queue.isCurrent(generation)) return false;
    final target = _target();
    if (target == null || !identical(target.settings, expected)) return false;
    final id = override.subscriptionId;
    if (!target.subscriptions().any((s) => s.id == id && !s.isEnded)) {
      return false;
    }
    if (expected.settings.overrides[id] == override) return true;
    await expected.setOverride(override);
    return true;
  });

  /// The notification tap that launched the app, if any, after the plugin
  /// is initialized (never prompting); serialized with every other
  /// operation. Returned once; `null` when unsupported or unreadable.
  Future<NotificationTap?> takeLaunchTap() => _queue.run(() async {
    if (!isSupported || !await _initialize()) return null;
    try {
      return await _gateway.takeLaunchTap();
    } on Object {
      return null;
    }
  });

  /// Completes once every operation queued so far has finished, including
  /// an identity change in progress (N5: notification taps are handled
  /// only after it).
  Future<void> idle() => _queue.run(() async {});

  /// Shows the system prompt. Only ever called after a deliberate user
  /// action (N4); serialized with every other operation.
  Future<NotificationPermission> requestPermission() => _queue.run(() async {
    if (!isSupported) return NotificationPermission.unsupported;
    return _gateway.requestPermission();
  });

  /// Invalidates the current identity **immediately** (no debounce):
  ///
  /// 1. advances the generation, so in-flight work stops at its next check,
  ///    and drops taps nobody has received yet
  /// 2. queued behind any operation already executing: cancels every
  ///    pending and delivered notification and verifies they're gone
  ///    (otherwise [isolationPending])
  /// 3. runs [switchStore] (sign-in, sign-out, deletion, erase)
  ///
  /// The caller then reconciles for the new identity. Cleanup failures are
  /// absorbed; errors from [switchStore] propagate unchanged.
  Future<void> changeIdentity(Future<void> Function() switchStore) async {
    _queue.advance();
    _gateway.discardPendingTaps();
    _changingIdentity++;
    try {
      await _queue.run(() async {
        await _invalidate();
        await switchStore();
      });
    } finally {
      _changingIdentity--;
    }
  }

  /// Clears every Billfern notification. Never throws.
  Future<void> _invalidate() async {
    if (!isSupported) return;
    // Recorded first, so an app killed before verification retries the
    // cleanup on its next launch.
    await _setIsolationPending(true);
    var clean = false;
    try {
      if (await _initialize()) {
        try {
          await _gateway.cancelAll();
        } on Object {
          // Verified below; leftovers are cancelled one by one.
        }
        clean = await _removeForeign(null);
      }
    } on Object {
      clean = false;
    }
    if (clean) await _setIsolationPending(false);
  }

  /// Cancels every pending or delivered notification that doesn't belong
  /// to [scope] (all of them when [scope] is `null`), then verifies.
  /// Returns whether nothing foreign remains.
  Future<bool> _removeForeign(String? scope) async {
    bool foreign(String? raw) {
      final payload = ReminderPayload.decode(raw);
      return scope == null || payload == null || payload.scope != scope;
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      final Set<int> ids;
      try {
        ids = {
          for (final p in await _gateway.pending())
            if (foreign(p.payload)) p.id,
          for (final d in await _gateway.delivered())
            if (foreign(d.payload)) d.id,
        };
      } on Object {
        return false;
      }
      if (ids.isEmpty) return true;
      if (attempt == 1) return false;
      for (final id in ids) {
        try {
          await _gateway.cancel(id);
        } on Object {
          // Checked by the second read.
        }
      }
    }
    return false;
  }

  Future<void> _setIsolationPending(bool pending) async {
    _isolationPending = pending;
    try {
      await _isolation.setPending(pending);
    } on Object {
      // The in-memory flag still blocks scheduling in this session.
    }
  }

  Future<bool> _initialize() async {
    try {
      return await _gateway.initialize();
    } on Object {
      return false;
    }
  }

  ReminderScheduleStatus _publish(
    int generation,
    ReminderScheduleStatus status,
  ) {
    if (_queue.isCurrent(generation)) _status = status;
    return _status;
  }

  static const ReminderScheduleStatus _updateFailed = ReminderScheduleStatus(
    ReminderScheduleState.updateFailed,
  );

  Future<ReminderScheduleStatus> _reconcile(int generation) async {
    bool current() => _queue.isCurrent(generation);
    if (!current()) return _status;
    if (!isSupported) {
      return _publish(
        generation,
        const ReminderScheduleStatus(ReminderScheduleState.unsupported),
      );
    }
    final target = _target();
    if (target == null) {
      return _publish(generation, ReminderScheduleStatus.idle);
    }
    if (!await _initialize()) return _publish(generation, _updateFailed);
    final settings = target.settings;

    // 8.1: isolation must be restored before anything is scheduled.
    if (_isolationPending) {
      final scope = settings.settings.preferences.scopeId;
      if (!await _removeForeign(scope)) {
        return _publish(
          generation,
          const ReminderScheduleStatus(ReminderScheduleState.isolationPending),
        );
      }
      if (!current()) return _status;
      await _setIsolationPending(false);
    }

    final NotificationPermission permission;
    try {
      permission = await _gateway.permission();
    } on Object {
      return _publish(generation, _updateFailed);
    }
    if (!current()) return _status;

    var preferences = settings.settings.preferences;
    if (!preferences.enabled || permission != NotificationPermission.granted) {
      final state = !preferences.enabled
          ? ReminderScheduleState.off
          : switch (permission) {
              NotificationPermission.denied => ReminderScheduleState.blocked,
              NotificationPermission.unsupported =>
                ReminderScheduleState.unsupported,
              _ => ReminderScheduleState.permissionRequired,
            };
      return _publish(generation, await _cancelAllPending(generation, state));
    }

    // 8.4: records of deleted or ended subscriptions are removed. Best
    // effort: a failure never blocks scheduling and is retried next run.
    try {
      await settings.removeStaleOverrides();
    } on Object {
      // Retried on the next reconcile.
    }
    if (!current()) return _status;

    // 5.3: subscriptions without a record are seeded from their legacy
    // choice the first time the planner sees them.
    try {
      await settings.importLegacy();
      preferences = await settings.ensureScope();
    } on Object {
      return _publish(generation, _updateFailed);
    }
    if (!current()) return _status;
    final scope = preferences.scopeId!;

    // 10.4: database rules, checked against the OS at every fire time;
    // verified platform rules on a mismatch; otherwise deferral.
    var resolution = await _resolver.resolve();
    if (resolution is! ZoneResolved) {
      return _publish(
        generation,
        const ReminderScheduleStatus(ReminderScheduleState.zoneDeferred),
      );
    }
    final now = _now();
    var plan = _plan(target, preferences, now, resolution.rules);
    if (resolution.source == ZoneSource.database &&
        !await _resolver.agreesWithPlatform(resolution.rules, [
          now,
          for (final reminder in plan.reminders) reminder.fireAt,
        ])) {
      final fallback = await _resolver.platformFallback();
      if (fallback is! ZoneResolved) {
        return _publish(
          generation,
          const ReminderScheduleStatus(ReminderScheduleState.zoneDeferred),
        );
      }
      resolution = fallback;
      plan = _plan(target, preferences, now, fallback.rules);
    }
    final rules = resolution.rules;
    if (!current()) return _status;

    List<PendingNotification> pending;
    try {
      pending = await _gateway.pending();
    } on Object {
      // No safe diff without the pending list: change nothing.
      return _publish(generation, _updateFailed);
    }
    if (!current()) return _status;

    var failures = 0;

    // Delivered notifications of another scope (a previous identity or an
    // erased scope) or unreadable ones are removed. Best effort.
    final removed = <int>{};
    try {
      for (final shown in await _gateway.delivered()) {
        final payload = ReminderPayload.decode(shown.payload);
        if (payload != null && payload.scope == scope) continue;
        if (!current()) return _status;
        try {
          await _gateway.cancel(shown.id);
          removed.add(shown.id);
        } on Object {
          failures++;
        }
      }
    } on Object {
      // Listing delivered notifications is best effort.
    }
    pending = [
      for (final request in pending)
        if (!removed.contains(request.id)) request,
    ];

    // Diff: keep exact matches (id, key, fingerprint version and
    // fingerprint), everything else is stale.
    final desired = {for (final r in plan.reminders) r.key: r};
    final kept = <String>{};
    final occupied = <int>{};
    final stale = <PendingNotification>[];
    for (final request in pending) {
      final payload = ReminderPayload.decode(request.payload);
      final wanted = payload == null || payload.scope != scope
          ? null
          : desired[payload.key];
      if (wanted != null &&
          wanted.notificationId == request.id &&
          wanted.payload == payload &&
          kept.add(wanted.key)) {
        occupied.add(request.id);
      } else {
        stale.add(request);
      }
    }

    // Cancel before scheduling. A stale request that can't be cancelled
    // still occupies its slot, and its key isn't scheduled under another
    // id (no duplicates); the next run retries.
    final blocked = <String, int>{};
    for (final request in stale) {
      if (!current()) return _status;
      try {
        await _gateway.cancel(request.id);
      } on Object {
        failures++;
        occupied.add(request.id);
        final payload = ReminderPayload.decode(request.payload);
        if (payload != null && payload.scope == scope) {
          blocked[payload.key] = request.id;
        }
      }
    }

    // Schedule what is missing, nearest first, never above the cap.
    for (final reminder in plan.reminders) {
      if (kept.contains(reminder.key)) continue;
      if (!current()) return _status;
      final id = reminder.notificationId;
      final blocker = blocked[reminder.key];
      if (blocker != null && blocker != id) {
        failures++;
        continue;
      }
      if (!reminder.fireAt.isAfter(_now().add(ReminderLimits.minimumLead))) {
        continue; // too soon now: never delivered late
      }
      if (!occupied.contains(id) &&
          occupied.length >= ReminderLimits.maxPending) {
        failures++;
        continue;
      }
      try {
        await _gateway.schedule(reminder);
        occupied.add(id);
        kept.add(reminder.key);
      } on NotificationGatewayException catch (error) {
        if (error.failure != NotificationFailure.tooSoon) failures++;
      } on Object {
        failures++;
      }
    }
    if (!current()) return _status;

    // Verify: duplicate keys and the cap, against the OS list again.
    var confirmed = kept.length;
    var confirmedKeys = kept;
    try {
      final result = await _verify(generation, scope, desired);
      confirmed = result.confirmed;
      confirmedKeys = result.keys;
      failures += result.failures;
    } on Object {
      // Only what the OS accepted in this run is listed.
      failures++;
    }
    if (!current()) return _status;

    final zoneChanged =
        preferences.lastZoneId != null && preferences.lastZoneId != rules.id;
    if (preferences.lastZoneId != rules.id) {
      try {
        await settings.recordZone(rules.id);
      } on Object {
        // Recorded by the next successful run.
      }
    }
    final listed = [
      for (final reminder in plan.reminders)
        if (reminder.kind != ReminderKind.replenish &&
            kept.contains(reminder.key) &&
            confirmedKeys.contains(reminder.key))
          reminder,
    ];
    UpcomingReminder upcoming(PlannedReminder reminder) => UpcomingReminder(
      fireAt: reminder.fireAt,
      title: reminder.title,
      kind: reminder.kind,
      subscriptionId: reminder.subscriptionId,
      renewalDate: reminder.renewalDate,
      offsetDays: reminder.offsetDays,
    );
    return _publish(
      generation,
      ReminderScheduleStatus(
        failures > 0
            ? ReminderScheduleState.partial
            : ReminderScheduleState.scheduled,
        upcoming: List.unmodifiable([
          for (final reminder in listed.take(UpcomingReminder.listLimit))
            upcoming(reminder),
        ]),
        upcomingTotal: listed.length,
        scheduled: List.unmodifiable([
          for (final reminder in listed) upcoming(reminder),
        ]),
        pendingCount: confirmed,
        failureCount: failures,
        unscheduledCount: plan.unscheduledCount,
        hasRemindersBeyondWindow: plan.hasRemindersBeyondWindow,
        zoneSource: resolution.source,
        zoneFallbackReason: resolution.fallbackReason,
        zoneChanged: zoneChanged,
      ),
    );
  }

  ReminderPlan _plan(
    ReminderTarget target,
    NotificationPreferences preferences,
    DateTime now,
    ZoneRules rules,
  ) => ReminderPlanner.plan(
    subscriptions: target.subscriptions(),
    preferences: preferences,
    overrides: target.settings.settings.overrides,
    now: now,
    zone: rules,
    locale: _locale,
  );

  /// Cancels every pending request (reminders off, or no permission).
  Future<ReminderScheduleStatus> _cancelAllPending(
    int generation,
    ReminderScheduleState state,
  ) async {
    final List<PendingNotification> pending;
    try {
      pending = await _gateway.pending();
    } on Object {
      return _updateFailed;
    }
    var failures = 0;
    for (final request in pending) {
      if (!_queue.isCurrent(generation)) return _status;
      try {
        await _gateway.cancel(request.id);
      } on Object {
        failures++;
      }
    }
    return ReminderScheduleStatus(state, failureCount: failures);
  }

  /// Section 8.3's verify step: re-reads the pending list, cancels extra
  /// requests with a duplicate key, then the farthest extras above the cap
  /// (unrecognised requests first).
  Future<({int confirmed, Set<String> keys, int failures})> _verify(
    int generation,
    String scope,
    Map<String, PlannedReminder> desired,
  ) async {
    final after = await _gateway.pending();
    final exact = <String, PendingNotification>{};
    final others = <PendingNotification>[];
    final keyOf = <int, String?>{};
    for (final request in after) {
      final payload = ReminderPayload.decode(request.payload);
      final key = payload == null || payload.scope != scope
          ? null
          : payload.key;
      keyOf[request.id] = key;
      final wanted = key == null ? null : desired[key];
      if (wanted != null &&
          wanted.notificationId == request.id &&
          wanted.payload == payload &&
          !exact.containsKey(key)) {
        exact[key!] = request;
      } else {
        others.add(request);
      }
    }
    var failures = 0;
    var remaining = after.length;
    Future<bool> remove(PendingNotification request) async {
      if (!_queue.isCurrent(generation)) return false;
      try {
        await _gateway.cancel(request.id);
        remaining--;
        return true;
      } on Object {
        failures++;
        return false;
      }
    }

    // Another request with the key of an exact match is a duplicate.
    final duplicates = [
      for (final request in others)
        if (exact.containsKey(keyOf[request.id])) request,
    ];
    for (final request in duplicates) {
      await remove(request);
      others.remove(request);
    }
    if (remaining > ReminderLimits.maxPending) {
      final farthestFirst = [
        ...others,
        ...exact.values.toList()..sort(
          (a, b) => desired[keyOf[b.id]]!.fireAt.compareTo(
            desired[keyOf[a.id]]!.fireAt,
          ),
        ),
      ];
      for (final request in farthestFirst) {
        if (remaining <= ReminderLimits.maxPending) break;
        if (await remove(request) && exact[keyOf[request.id]] == request) {
          exact.remove(keyOf[request.id]);
        }
      }
    }
    return (
      confirmed: exact.length,
      keys: exact.keys.toSet(),
      failures: failures,
    );
  }
}
