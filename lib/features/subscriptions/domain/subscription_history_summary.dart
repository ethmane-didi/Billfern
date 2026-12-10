import 'package:flutter/foundation.dart';

import '../../../core/money/money.dart';
import '../../../core/utils/date_math.dart';
import '../../../shared/models/subscription.dart';

/// What one subscription contributed to the spending history: the months it
/// counted in and the estimated amount, from the same rules the dashboard
/// and Analytics use ([Subscription.isBilledInMonth] and
/// [Subscription.monthlyCostForMonth]).
///
/// These are **estimates** from billing terms, never recorded payments:
/// Billfern doesn't know what was actually charged.
@immutable
class SubscriptionHistorySummary {
  const SubscriptionHistorySummary._({
    required this.countedMonths,
    required this.firstMonth,
    required this.lastMonth,
    required this.estimatedTotals,
  });

  /// Summarizes [subscription] from the month it started up to the month
  /// containing [today] (an ended subscription stops counting on its own).
  factory SubscriptionHistorySummary.of(
    Subscription subscription, {
    required DateTime today,
  }) {
    final start = DateMath.monthStart(subscription.startedOn);
    final ended = subscription.endedOn;
    final lastCandidate = DateMath.monthStart(
      ended != null && ended.isBefore(today) ? ended : today,
    );
    var counted = 0;
    DateTime? first;
    DateTime? last;
    // Insertion order keeps currencies in the order they were charged.
    final totals = <String, int>{};
    for (
      var month = start;
      !month.isAfter(lastCandidate);
      month = DateMath.addMonths(month, 1)
    ) {
      if (!subscription.isBilledInMonth(month)) continue;
      counted++;
      first ??= month;
      last = month;
      final cost = subscription.monthlyCostForMonth(month);
      totals[cost.currencyCode] =
          (totals[cost.currencyCode] ?? 0) + cost.minorUnits;
    }
    return SubscriptionHistorySummary._(
      countedMonths: counted,
      firstMonth: first,
      lastMonth: last,
      estimatedTotals: List.unmodifiable([
        for (final entry in totals.entries) Money(entry.value, entry.key),
      ]),
    );
  }

  /// Calendar months the subscription counted in.
  final int countedMonths;

  /// First and last counted months (`null` when none counted).
  final DateTime? firstMonth;
  final DateTime? lastMonth;

  /// Estimated spending per currency it was charged in (a currency change
  /// gives two amounts; they are never added together).
  final List<Money> estimatedTotals;

  bool get hasHistory => countedMonths > 0;
}
