import 'package:flutter/foundation.dart';

import 'reminder_payload.dart';

/// What a notification is about. The names are persisted in payloads and
/// keys: never rename them.
enum ReminderKind {
  /// A reminder before (or on) a renewal.
  renewal,

  /// The extra 30-day reminder for an annual (long-cycle) plan.
  annualExtra,

  /// The single quiet notice asking the user to open Billfern so later
  /// reminders can be scheduled (approved D4).
  replenish,
}

/// The notification channel (Android) and thread (iOS) of every reminder.
abstract final class ReminderChannel {
  static const String id = 'renewal_reminders';
  static const String name = 'Renewal reminders';
  static const String description =
      'Reminders before your subscriptions renew.';
  static const String groupKey = 'com.billfern.app.renewals';
  static const String threadIdentifier = 'renewals';
}

/// Stable reminder keys (specification section 5.4).
abstract final class ReminderKeys {
  /// `<subscriptionId>|<kind>|<renewal yyyy-mm-dd>|<offsetDays>`.
  static String reminder(
    String subscriptionId,
    ReminderKind kind,
    DateTime renewalDate,
    int offsetDays,
  ) => '$subscriptionId|${kind.name}|${dateKey(renewalDate)}|$offsetDays';

  /// `replenish|<scopeId>`: one per identity, so at most one is pending.
  static String replenish(String scopeId) =>
      '${ReminderKind.replenish.name}|$scopeId';

  /// Calendar date as `YYYY-MM-DD`.
  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

/// One notification the planner wants pending. Computed, never stored.
@immutable
class PlannedReminder {
  const PlannedReminder({
    required this.key,
    required this.kind,
    required this.subscriptionId,
    required this.renewalDate,
    required this.offsetDays,
    required this.localFireDate,
    required this.fireAt,
    required this.notificationId,
    required this.title,
    required this.body,
    required this.payload,
    required this.fingerprint,
  });

  final String key;
  final ReminderKind kind;

  /// `null` for the replenishment notice.
  final String? subscriptionId;

  /// The renewal this reminds about; `null` for the replenishment notice.
  final DateTime? renewalDate;

  /// Days before [renewalDate] (0 for the renewal day and the notice).
  final int offsetDays;

  /// The local calendar date the notification fires on.
  final DateTime localFireDate;

  /// When it fires, as a UTC instant.
  final DateTime fireAt;

  /// Stable, collision-free positive 31-bit id (section 7.1).
  final int notificationId;

  final String title;
  final String body;

  /// Versioned payload: no names, prices or account identifiers.
  final ReminderPayload payload;

  /// Schedule fingerprint (section 7.3), also carried by [payload].
  final String fingerprint;

  bool get isReplenishment => kind == ReminderKind.replenish;

  @override
  bool operator ==(Object other) =>
      other is PlannedReminder &&
      other.key == key &&
      other.notificationId == notificationId &&
      other.fireAt == fireAt &&
      other.title == title &&
      other.body == body &&
      other.payload == payload &&
      other.fingerprint == fingerprint;

  @override
  int get hashCode =>
      Object.hash(key, notificationId, fireAt, title, body, fingerprint);

  @override
  String toString() =>
      'PlannedReminder($key, #$notificationId, ${fireAt.toIso8601String()})';
}
