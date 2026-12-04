import 'package:flutter/foundation.dart';

import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/fnv_hash.dart';
import '../../../shared/models/subscription.dart';
import 'notification_preferences.dart';
import 'planned_reminder.dart';
import 'reminder_copy.dart';
import 'reminder_identity.dart';
import 'reminder_override.dart';
import 'reminder_payload.dart';
import 'reminder_rules.dart';
import 'time_zone.dart';
import 'wall_clock.dart';

/// Planning window, cap and lead time (specification section 6.5, approved
/// D13). Kept in one place, with tests.
abstract final class ReminderLimits {
  /// Reminders are planned for fire dates up to today + 60 days.
  static const int windowDays = 60;

  /// Renewals are looked up to today + 90 days, so 30-day reminders inside
  /// the window are found and reminders beyond it are detected.
  static const int lookaheadDays = 90;

  /// At most 48 pending notifications on both platforms, including the
  /// replenishment notice.
  static const int maxPending = 48;

  /// Nothing is planned unless it fires more than 60 seconds from now.
  static const Duration minimumLead = Duration(seconds: 60);
}

/// The desired set of notifications for one identity.
@immutable
class ReminderPlan {
  const ReminderPlan({
    required this.reminders,
    required this.unscheduledCount,
    required this.hasRemindersBeyondWindow,
    required this.skippedSubscriptionIds,
  });

  static const ReminderPlan empty = ReminderPlan(
    reminders: [],
    unscheduledCount: 0,
    hasRemindersBeyondWindow: false,
    skippedSubscriptionIds: [],
  );

  /// Nearest first; at most [ReminderLimits.maxPending], the replenishment
  /// notice included (always last).
  final List<PlannedReminder> reminders;

  /// Reminders inside the window left out by the cap.
  final int unscheduledCount;

  /// Whether the lookahead found reminders firing after the window.
  final bool hasRemindersBeyondWindow;

  /// Subscriptions whose id can't be carried by a payload (never planned).
  final List<String> skippedSubscriptionIds;

  PlannedReminder? get replenishment =>
      reminders.where((r) => r.isReplenishment).firstOrNull;
}

/// Turns subscriptions, preferences, overrides, the clock and a time zone
/// into the exact set of desired notifications (specification sections 6
/// and 7). Pure and deterministic: no platform calls, nothing scheduled.
///
/// Renewal dates come only from `Subscription.billingDatesBetween`, the
/// app's single renewal calculation, so paused and ended subscriptions get
/// nothing and month-end and 29 February anchors behave as everywhere else.
/// Callers pass the active identity's **personal** subscriptions, never
/// sample data.
abstract final class ReminderPlanner {
  static ReminderPlan plan({
    required Iterable<Subscription> subscriptions,
    required NotificationPreferences preferences,
    required Map<String, ReminderOverride> overrides,
    required DateTime now,
    required ZoneRules zone,
    String? locale,
    int Function(String input) hash = FnvHash.hash32,
  }) {
    final scopeId = preferences.scopeId;
    if (scopeId == null) return ReminderPlan.empty;
    final formatLocale = locale ?? CurrencyFormatter.locale;
    final minute = preferences.reminderMinuteOfDay;
    final earliest = now.toUtc().add(ReminderLimits.minimumLead);
    final today = WallClock.localDate(zone, now);
    final windowEnd = _addDays(today, ReminderLimits.windowDays);
    final lookaheadEnd = _addDays(today, ReminderLimits.lookaheadDays);

    final candidates = <_Candidate>[];
    final keys = <String>{};
    final seenSubscriptions = <String>{};
    final skipped = <String>[];
    var beyondWindow = false;
    for (final subscription in subscriptions) {
      if (!seenSubscriptions.add(subscription.id)) continue;
      if (!subscription.isActive) continue;
      if (!ReminderPayload.isSubscriptionId(subscription.id)) {
        skipped.add(subscription.id);
        continue;
      }
      final effective = ReminderRules.resolve(
        subscription,
        preferences,
        overrides[subscription.id],
      );
      if (effective.isEmpty) continue;
      for (final renewal in subscription.billingDatesBetween(
        today,
        lookaheadEnd,
      )) {
        for (final offset in effective.offsets) {
          final fireDate = _addDays(renewal, -offset.days);
          if (fireDate.isAfter(windowEnd)) {
            beyondWindow = true;
            continue;
          }
          if (fireDate.isBefore(today)) continue; // never back-filled
          final fireAt = WallClock.resolve(zone, fireDate, minute);
          if (!fireAt.isAfter(earliest)) continue; // past or too soon
          final key = ReminderKeys.reminder(
            subscription.id,
            offset.kind,
            renewal,
            offset.days,
          );
          if (!keys.add(key)) continue;
          candidates.add(
            _Candidate(
              subscription: subscription,
              kind: offset.kind,
              renewal: renewal,
              offsetDays: offset.days,
              fireDate: fireDate,
              fireAt: fireAt,
              key: key,
            ),
          );
        }
      }
    }
    candidates.sort(_Candidate.compare);

    // Cap and replenishment notice (section 6.7): every reminder firing
    // before the notice is kept; the notice only ever takes the slot of a
    // reminder at or after its own time.
    const cap = ReminderLimits.maxPending;
    final List<_Candidate> kept;
    DateTime? noticeDate;
    DateTime? noticeAt;
    if (candidates.length > cap || (candidates.length == cap && beyondWindow)) {
      kept = candidates.sublist(0, cap - 1);
      noticeDate = candidates[cap - 1].fireDate;
      noticeAt = candidates[cap - 1].fireAt;
    } else {
      kept = candidates;
      if (beyondWindow) {
        noticeDate = windowEnd;
        noticeAt = WallClock.resolve(zone, windowEnd, minute);
      }
    }
    if (noticeAt != null && !noticeAt.isAfter(earliest)) {
      noticeDate = null;
      noticeAt = null;
    }

    final noticeKey = ReminderKeys.replenish(scopeId);
    final ids = ReminderIdentity.assignIds(scopeId, [
      for (final candidate in kept) candidate.key,
      if (noticeAt != null) noticeKey,
    ], hash: hash);

    PlannedReminder build({
      required String key,
      required ReminderKind kind,
      required String? subscriptionId,
      required DateTime? renewal,
      required int offsetDays,
      required DateTime fireDate,
      required DateTime fireAt,
      required ReminderContent content,
    }) {
      final fingerprint = ReminderIdentity.fingerprint(
        key: key,
        fireAt: fireAt,
        zoneId: zone.id,
        title: content.title,
        body: content.body,
        channelId: ReminderChannel.id,
        hideDetails: preferences.hideDetails,
        locale: formatLocale,
      );
      return PlannedReminder(
        key: key,
        kind: kind,
        subscriptionId: subscriptionId,
        renewalDate: renewal,
        offsetDays: offsetDays,
        localFireDate: fireDate,
        fireAt: fireAt,
        notificationId: ids[key]!,
        title: content.title,
        body: content.body,
        payload: ReminderPayload(
          scope: scopeId,
          subscriptionId: subscriptionId ?? ReminderPayload.noSubscription,
          kind: kind,
          date: renewal ?? fireDate,
          offset: offsetDays,
          fingerprintVersion: ReminderIdentity.fingerprintVersion,
          fingerprint: fingerprint,
        ),
        fingerprint: fingerprint,
      );
    }

    final reminders = <PlannedReminder>[
      for (final candidate in kept)
        build(
          key: candidate.key,
          kind: candidate.kind,
          subscriptionId: candidate.subscription.id,
          renewal: candidate.renewal,
          offsetDays: candidate.offsetDays,
          fireDate: candidate.fireDate,
          fireAt: candidate.fireAt,
          content: _content(candidate, preferences.hideDetails, formatLocale),
        ),
      if (noticeAt != null)
        build(
          key: noticeKey,
          kind: ReminderKind.replenish,
          subscriptionId: null,
          renewal: null,
          offsetDays: 0,
          fireDate: noticeDate!,
          fireAt: noticeAt,
          content: ReminderCopy.replenish,
        ),
    ];
    return ReminderPlan(
      reminders: List.unmodifiable(reminders),
      unscheduledCount: candidates.length - kept.length,
      hasRemindersBeyondWindow: beyondWindow,
      skippedSubscriptionIds: List.unmodifiable(skipped),
    );
  }

  static ReminderContent _content(
    _Candidate candidate,
    bool hideDetails,
    String locale,
  ) {
    final subscription = candidate.subscription;
    return switch (candidate.kind) {
      ReminderKind.annualExtra => ReminderCopy.annualExtra(
        name: subscription.name,
        price: subscription.price,
        cycle: subscription.billingCycle,
        renewalDate: candidate.renewal,
        offsetDays: candidate.offsetDays,
        hideDetails: hideDetails,
        locale: locale,
      ),
      _ => ReminderCopy.renewal(
        name: subscription.name,
        price: subscription.price,
        renewalDate: candidate.renewal,
        offsetDays: candidate.offsetDays,
        hideDetails: hideDetails,
        locale: locale,
      ),
    };
  }

  static DateTime _addDays(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);
}

class _Candidate {
  const _Candidate({
    required this.subscription,
    required this.kind,
    required this.renewal,
    required this.offsetDays,
    required this.fireDate,
    required this.fireAt,
    required this.key,
  });

  final Subscription subscription;
  final ReminderKind kind;
  final DateTime renewal;
  final int offsetDays;
  final DateTime fireDate;
  final DateTime fireAt;
  final String key;

  /// Nearest first; ties by subscription name (case-insensitive, then
  /// exact), then key: a total order.
  static int compare(_Candidate a, _Candidate b) {
    var result = a.fireAt.compareTo(b.fireAt);
    if (result != 0) return result;
    result = a.subscription.name.toLowerCase().compareTo(
      b.subscription.name.toLowerCase(),
    );
    if (result != 0) return result;
    result = a.subscription.name.compareTo(b.subscription.name);
    if (result != 0) return result;
    return a.key.compareTo(b.key);
  }
}
