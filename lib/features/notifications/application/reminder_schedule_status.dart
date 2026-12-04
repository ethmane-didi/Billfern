import 'package:flutter/foundation.dart';

import '../domain/planned_reminder.dart';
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
    this.upcoming = const [],
    this.upcomingTotal = 0,
    this.scheduled = const [],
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

  /// The nearest confirmed renewal reminders (at most
  /// [UpcomingReminder.listLimit]), nearest first. Empty unless this run
  /// scheduled. The replenishment notice is never listed.
  final List<UpcomingReminder> upcoming;

  /// How many confirmed renewal reminders there are in all.
  final int upcomingTotal;

  /// Every confirmed renewal reminder (at most the 48-request cap), nearest
  /// first, for the notification centre. Only reminders the operating
  /// system accepted in this run **and** that the verify step found pending
  /// are listed; planned but unconfirmed ones never are. Empty unless this
  /// run scheduled.
  final List<UpcomingReminder> scheduled;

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
      other.zoneChanged == zoneChanged &&
      listEquals(other.upcoming, upcoming) &&
      other.upcomingTotal == upcomingTotal &&
      listEquals(other.scheduled, scheduled);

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
    Object.hashAll(upcoming),
    upcomingTotal,
    Object.hashAll(scheduled),
  );

  @override
  String toString() =>
      'ReminderScheduleStatus(${state.name}, pending: $pendingCount, '
      'failures: $failureCount)';
}

/// One confirmed upcoming reminder, for the settings screen's list and the
/// notification centre. Holds the notification's own (privacy-aware)
/// title and the subscription it is about (a local id, looked up in the
/// active identity's own repository), never a payload or scope.
@immutable
class UpcomingReminder {
  const UpcomingReminder({
    required this.fireAt,
    required this.title,
    required this.kind,
    this.subscriptionId,
    this.renewalDate,
    this.offsetDays = 0,
  });

  /// How many the settings screen lists.
  static const int listLimit = 5;

  /// The absolute fire time (UTC).
  final DateTime fireAt;

  /// The notification title, already without details when `hideDetails` is
  /// on.
  final String title;

  final ReminderKind kind;

  /// The subscription, or `null` when unknown.
  final String? subscriptionId;

  /// The renewal this reminds about (a local calendar date).
  final DateTime? renewalDate;

  /// Days before [renewalDate] (0: on the renewal day).
  final int offsetDays;

  @override
  bool operator ==(Object other) =>
      other is UpcomingReminder &&
      other.fireAt == fireAt &&
      other.title == title &&
      other.kind == kind &&
      other.subscriptionId == subscriptionId &&
      other.renewalDate == renewalDate &&
      other.offsetDays == offsetDays;

  @override
  int get hashCode =>
      Object.hash(fireAt, title, kind, subscriptionId, renewalDate, offsetDays);
}
