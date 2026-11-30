import '../../../core/utils/date_math.dart';
import 'insight.dart';
import 'insight_evidence.dart';

/// Priority assignment: the approved initial thresholds (specification
/// section 10), kept in one place.
abstract final class InsightPriorities {
  /// A high-cost renewal this close is high priority.
  static const int urgentRenewalDays = 7;

  /// An annual renewal this close is medium priority.
  static const int annualRenewalMediumDays = 30;

  /// A price increase of at least this much …
  static const int priceIncreaseHighBasisPoints = 1000;

  /// … that took effect this recently is high priority.
  static const int priceIncreaseRecentDays = 30;

  /// Largest-subscription share thresholds.
  static const int expensiveMediumBasisPoints = 2500;
  static const int expensiveLowBasisPoints = 1000;

  /// A renewal costing at least this share of monthly recurring spending is
  /// "high cost".
  static const int highCostBasisPoints = 2500;

  static InsightPriority of(
    InsightKind kind,
    InsightEvidence evidence,
    DateTime today,
  ) {
    switch (evidence) {
      case OverlapEvidence():
        return InsightPriority.medium;
      case BudgetEvidence():
        return kind == InsightKind.budgetExceeded
            ? InsightPriority.high
            : InsightPriority.medium;
      case RenewalClusterEvidence():
        return InsightPriority.medium;
      case TermsChangeEvidence():
        return InsightPriority.informational;
      case LargestSubscriptionEvidence(:final shareBasisPoints):
        return shareBasisPoints >= expensiveMediumBasisPoints
            ? InsightPriority.medium
            : InsightPriority.low;
      case PriceChangeEvidence():
        if (!evidence.isIncrease) return InsightPriority.informational;
        final points = evidence.changeBasisPoints;
        final daysAgo = DateMath.daysBetween(evidence.effectiveOn, today);
        return points != null &&
                points >= priceIncreaseHighBasisPoints &&
                daysAgo <= priceIncreaseRecentDays
            ? InsightPriority.high
            : InsightPriority.low;
      case SpendingGrowthEvidence():
        return evidence.isIncrease
            ? InsightPriority.low
            : InsightPriority.informational;
      case RenewalEvidence(:final daysUntil, :final shareBasisPoints):
        return switch (kind) {
          InsightKind.upcomingHighCostRenewal =>
            daysUntil <= urgentRenewalDays
                ? InsightPriority.high
                : InsightPriority.low,
          InsightKind.annualRenewal =>
            daysUntil <= annualRenewalMediumDays
                ? InsightPriority.medium
                : InsightPriority.low,
          _ =>
            (shareBasisPoints ?? 0) >= highCostBasisPoints
                ? InsightPriority.low
                : InsightPriority.informational,
        };
    }
  }
}

/// Deterministic ordering (specification section 10):
/// 1. priority (high first);
/// 2. days until the relevant date (sooner first; no date last);
/// 3. recurring monthly impact in the display currency (larger first;
///    unconvertible impacts after convertible ones, never mixed);
/// 4. recency of the underlying change (newer first);
/// 5. kind, then id (a total order, so output is stable).
abstract final class InsightRanking {
  static List<Insight> sorted(Iterable<Insight> insights) =>
      insights.toList()..sort(compare);

  static int compare(Insight a, Insight b) {
    final byPriority = b.priority.index.compareTo(a.priority.index);
    if (byPriority != 0) return byPriority;

    final byDue = _compareNullableAsc(a.evidence.dueDate, b.evidence.dueDate);
    if (byDue != 0) return byDue;

    final impactA = a.evidence.monthlyImpact;
    final impactB = b.evidence.monthlyImpact;
    if (impactA != null && impactB != null) {
      if (impactA.currencyCode == impactB.currencyCode) {
        final byImpact = impactB.compareTo(impactA);
        if (byImpact != 0) return byImpact;
      }
    } else if (impactA != null) {
      return -1;
    } else if (impactB != null) {
      return 1;
    }

    final changedA = a.evidence.changedOn;
    final changedB = b.evidence.changedOn;
    if (changedA != null && changedB != null) {
      final byRecency = changedB.compareTo(changedA);
      if (byRecency != 0) return byRecency;
    } else if (changedA != null) {
      return -1;
    } else if (changedB != null) {
      return 1;
    }

    final byKind = a.kind.index.compareTo(b.kind.index);
    return byKind != 0 ? byKind : a.id.compareTo(b.id);
  }

  static int _compareNullableAsc(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return a.compareTo(b);
  }
}
