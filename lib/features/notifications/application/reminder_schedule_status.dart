import 'package:flutter/foundation.dart';

import '../domain/time_zone.dart';

/// The outcome of the last reconcile (specification sections 8.3 and 9.4).
/// N4's status card reads it; nothing here identifies the user.
enum ReminderScheduleState {
  /// Nothing has run yet, or there is no local store.
  idle,

  /// The platform has no local notifications (desktop, tests).
  unsupported,

  /// Reminders are turned off; nothing is pending.
  off,

  /// Reminders are on but permission hasn't been asked for yet.
  permissionRequired,

  /// Reminders are on but notifications are refused or turned off.
  blocked,

  /// The pending list matches the plan.
  scheduled,

  /// Some cancellations or schedules failed; the next trigger retries.
  partial,

  /// The pending list (or permission, or storage) couldn't be read, so
  /// nothing was changed: "Reminders couldn't be updated."
  updateFailed,

  /// The time zone couldn't be confirmed, so nothing was changed.
  zoneDeferred,

  /// A previous session's notifications may still be present; nothing is
  /// scheduled until their removal is verified.
  isolationPending,
}

@immutable
class ReminderScheduleStatus {
  const ReminderScheduleStatus(
    this.state, {
    this.pendingCount = 0,
    this.failureCount = 0,
    this.unscheduledCount = 0,
    this.hasRemindersBeyondWindow = false,
    this.zoneSource,
    this.zoneFallbackReason,
    this.zoneChanged = false,
  });

  static const ReminderScheduleStatus idle = ReminderScheduleStatus(
    ReminderScheduleState.idle,
  );

  final ReminderScheduleState state;

  /// Billfern reminders confirmed pending after the run.
  final int pendingCount;

  /// Failed (or deferred to the next run) operations.
  final int failureCount;

  /// Reminders inside the window left out by the cap.
  final int unscheduledCount;

  final bool hasRemindersBeyondWindow;

  /// Where the zone rules came from, when a plan was made.
  final ZoneSource? zoneSource;
  final ZoneFallbackReason? zoneFallbackReason;

  /// The zone differs from the last successful reconcile's (section 10.3).
  final bool zoneChanged;

  @override
  bool operator ==(Object other) =>
      other is ReminderScheduleStatus &&
      other.state == state &&
      other.pendingCount == pendingCount &&
      other.failureCount == failureCount &&
      other.unscheduledCount == unscheduledCount &&
      other.hasRemindersBeyondWindow == hasRemindersBeyondWindow &&
      other.zoneSource == zoneSource &&
      other.zoneFallbackReason == zoneFallbackReason &&
      other.zoneChanged == zoneChanged;

  @override
  int get hashCode => Object.hash(
    state,
    pendingCount,
    failureCount,
    unscheduledCount,
    hasRemindersBeyondWindow,
    zoneSource,
    zoneFallbackReason,
    zoneChanged,
  );

  @override
  String toString() =>
      'ReminderScheduleStatus(${state.name}, pending: $pendingCount, '
      'failures: $failureCount)';
}
