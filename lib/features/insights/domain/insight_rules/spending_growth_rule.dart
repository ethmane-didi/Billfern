import '../../../../core/utils/date_math.dart';
import '../../../../shared/models/subscription.dart';
import '../../../analytics/domain/analytics_calculator.dart';
import '../../../analytics/domain/analytics_models.dart';
import '../insight.dart';
import '../insight_engine.dart';
import '../insight_evidence.dart';
import '../insight_identity.dart';
import '../insight_math.dart';

/// Recurring spending over the last [period] compared with the preceding
/// equal period, using `AnalyticsCalculator.trend` and its
/// `PeriodComparison` unchanged:
/// - `noBaseline` (the earlier period isn't fully tracked) and `unchanged`
///   produce no insight; `fromZero` has no percentage.
/// - Totals that leave out subscriptions (missing rates) produce no insight,
///   so an incomplete total is never presented as a change.
/// - Drivers are only what can be computed deterministically: new
///   subscriptions, same-currency price increases, billing-cycle changes and
///   resumed subscriptions. Exchange-rate movements are never attributed
///   (Billfern has no historical rates).
abstract final class SpendingGrowthRule {
  static const TrendPeriod period = TrendPeriod.sixMonths;

  static List<InsightDraft> drafts(InsightContext context) {
    final history = context.input.history;
    final trend = AnalyticsCalculator.trend(
      history,
      context.today,
      context.converter,
      period,
    );
    if (trend.excludedCount > 0) return const [];
    final comparison = trend.periodComparison;
    final relevant = switch (comparison.kind) {
      ComparisonKind.increase ||
      ComparisonKind.decrease ||
      ComparisonKind.fromZero => true,
      ComparisonKind.noBaseline || ComparisonKind.unchanged => false,
    };
    if (!relevant) return const [];

    final windowStart = DateMath.addMonths(
      DateMath.monthStart(context.today),
      -(period.months - 1),
    );
    bool inWindow(DateTime date) {
      final day = DateMath.dateOnly(date);
      return !day.isBefore(windowStart) && !day.isAfter(context.today);
    }

    final newSubs = [
      for (final sub in history)
        if (inWindow(sub.startedOn)) sub,
    ];
    final increases = <Subscription>[];
    final cycleChanges = <Subscription>[];
    for (final sub in history) {
      for (var i = 0; i < sub.priceHistory.length; i++) {
        final revision = sub.priceHistory[i];
        if (!inWindow(revision.until)) continue;
        final next = i + 1 < sub.priceHistory.length
            ? sub.priceHistory[i + 1]
            : null;
        final nextCurrency = next?.currencyCode ?? sub.currencyCode;
        final nextCycle = next?.billingCycle ?? sub.billingCycle;
        final nextMonthly = next?.monthlyCost ?? sub.monthlyCost;
        if (nextCycle != revision.billingCycle && !cycleChanges.contains(sub)) {
          cycleChanges.add(sub);
        }
        if (nextCurrency == revision.currencyCode &&
            nextMonthly.compareTo(revision.monthlyCost) > 0 &&
            !increases.contains(sub)) {
          increases.add(sub);
        }
      }
    }
    final resumed = [
      for (final sub in history)
        if (sub.pauseHistory.any((pause) => inWindow(pause.until))) sub,
    ];

    final previous = comparison.previous;
    final change = comparison.change;
    final drivers = <Subscription>{
      ...newSubs,
      ...increases,
      ...cycleChanges,
      ...resumed,
    }.toList();
    return [
      InsightDraft(
        kind: InsightKind.spendingGrowth,
        evidence: SpendingGrowthEvidence(
          period: period,
          comparison: comparison,
          changeBasisPoints: previous == null || change == null
              ? null
              : InsightMath.basisPoints(change.minorUnits, previous.minorUnits),
          newSubscriptions: newSubs,
          priceIncreases: increases,
          billingCycleChanges: cycleChanges,
          resumed: resumed,
          isEstimate: trend.isEstimate,
        ),
        subscriptions: drivers,
        idSubscriptionIds: const [],
        scope:
            '${period.months}m:'
            '${InsightIdentity.dateKey(DateMath.monthStart(context.today)).substring(0, 7)}',
        extraFingerprint: [
          'current=${comparison.current.minorUnits}',
          'previous=${previous?.minorUnits}',
          comparison.kind.name,
        ],
      ),
    ];
  }
}
