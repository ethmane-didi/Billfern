import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../shared/models/billing_cycle.dart';
import '../../../shared/models/subscription.dart';
import '../../analytics/domain/smart_suggestion_engine.dart';
import 'notification_preferences.dart';
import 'planned_reminder.dart';
import 'reminder_override.dart';

/// One reminder offset of a subscription and its kind.
typedef ReminderOffset = ({int days, ReminderKind kind});

/// The reminders that apply to one subscription (specification section
/// 6.1), before dates are considered.
@immutable
class EffectiveReminders {
  const EffectiveReminders({
    required this.offsets,
    required this.clampedOut,
    required this.mode,
  });

  static const EffectiveReminders none = EffectiveReminders(
    offsets: [],
    clampedOut: [],
    mode: null,
  );

  /// Ascending by days; at most one entry per day count.
  final List<ReminderOffset> offsets;

  /// Requested offsets dropped because they aren't shorter than the cycle
  /// (shown as a caption by the per-subscription control in N5).
  final List<int> clampedOut;

  /// The override mode in force, or `null` for an inactive subscription.
  final ReminderOverrideMode? mode;

  bool get isEmpty => offsets.isEmpty;
}

/// Pure reminder rules shared by the planner and (later) the UI.
abstract final class ReminderRules {
  static const List<int> _monthLengths = [
    31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31, //
  ];

  /// "Annual" means billed every six months or less often: the same
  /// definition as the annual-renewal insight.
  static bool isLongCycle(BillingCycle cycle) =>
      RuleBasedSuggestionEngine.isLongCycle(cycle);

  /// The shortest possible length of one billing period, in days: weekly 7,
  /// monthly 28, quarterly 89, yearly 365, and the minimum of any custom
  /// interval (section 6.4).
  static int minimumCycleDays(BillingCycle cycle) => switch (cycle.unit) {
    BillingUnit.day => cycle.count,
    BillingUnit.week => 7 * cycle.count,
    BillingUnit.month => _minimumMonthsDays(cycle.count),
    BillingUnit.year => 365 * cycle.count,
  };

  /// The fewest days in [months] consecutive calendar months.
  static int _minimumMonthsDays(int months) {
    final remainder = months % 12;
    var shortest = 0;
    if (remainder > 0) {
      shortest = 1 << 30;
      for (var start = 0; start < 12; start++) {
        var days = 0;
        for (var i = 0; i < remainder; i++) {
          days += _monthLengths[(start + i) % 12];
        }
        shortest = min(shortest, days);
      }
    }
    return (months ~/ 12) * 365 + shortest;
  }

  /// The reminders in force for [subscription]:
  ///
  /// 1. none unless it is active (paused and ended subscriptions get none);
  /// 2. its override (or, before the legacy import, its legacy equivalent):
  ///    Off gives none, Custom uses its own offsets and renewal-day flag,
  ///    Default uses the global ones;
  /// 3. the renewal day adds offset 0;
  /// 4. a long-cycle plan with the annual extra on gets a 30-day
  ///    [ReminderKind.annualExtra] reminder (merged with a regular 30-day
  ///    one);
  /// 5. offsets not shorter than the cycle are dropped.
  static EffectiveReminders resolve(
    Subscription subscription,
    NotificationPreferences preferences,
    ReminderOverride? override,
  ) {
    if (!subscription.isActive) return EffectiveReminders.none;
    final choice = override ?? LegacyReminders.seedFor(subscription);
    final List<int> days;
    final bool renewalDay;
    switch (choice.mode) {
      case ReminderOverrideMode.off:
        return const EffectiveReminders(
          offsets: [],
          clampedOut: [],
          mode: ReminderOverrideMode.off,
        );
      case ReminderOverrideMode.custom:
        days = choice.offsetsDays;
        renewalDay = choice.renewalDay;
      case ReminderOverrideMode.inherit:
        days = preferences.offsetsDays;
        renewalDay = preferences.renewalDay;
    }
    final kinds = <int, ReminderKind>{
      for (final day in days) day: ReminderKind.renewal,
      if (renewalDay) ReminderOffsets.renewalDay: ReminderKind.renewal,
    };
    final cycle = subscription.billingCycle;
    if (preferences.annualExtra && isLongCycle(cycle)) {
      kinds[ReminderOffsets.annualExtra] = ReminderKind.annualExtra;
    }
    final limit = minimumCycleDays(cycle);
    final sorted = kinds.keys.toList()..sort();
    return EffectiveReminders(
      offsets: List.unmodifiable([
        for (final day in sorted)
          if (day < limit) (days: day, kind: kinds[day]!),
      ]),
      clampedOut: List.unmodifiable([
        for (final day in sorted)
          if (day >= limit) day,
      ]),
      mode: choice.mode,
    );
  }
}
