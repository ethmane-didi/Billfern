import 'package:flutter/foundation.dart';

import '../../../core/money/money.dart';
import '../../../shared/models/billing_cycle.dart';
import '../../../shared/models/overlap_group.dart';
import '../../../shared/models/subscription.dart';
import '../../analytics/domain/analytics_models.dart';
import '../../dashboard/domain/dashboard_models.dart';
import 'budget_status.dart';

/// Typed facts behind an insight. Every figure the UI shows comes from here,
/// and every figure here comes from the existing calculators
/// (`SpendingCalculator`, `AnalyticsCalculator`, `Money`).
///
/// Amounts in a subscription's own currency stay in that currency; amounts
/// converted to the display currency are separate fields and flagged with
/// [isEstimate].
sealed class InsightEvidence {
  const InsightEvidence();

  /// Recurring monthly impact in the display currency (for ranking), or
  /// `null` when it can't be converted or doesn't apply.
  Money? get monthlyImpact;

  /// Whether any display-currency figure was converted.
  bool get isEstimate;

  /// The upcoming date the insight is about (for ranking), if any.
  DateTime? get dueDate => null;

  /// When the underlying change happened (for ranking recency), if any.
  DateTime? get changedOn => null;
}

/// Duplicate or overlapping services ([InsightKind.duplicateService],
/// [InsightKind.overlappingServices]). Savings assume keeping [keep], the
/// most expensive, so they are the minimum from keeping only one.
@immutable
final class OverlapEvidence extends InsightEvidence {
  const OverlapEvidence({
    required this.subscriptions,
    required this.keep,
    required this.cancel,
    required this.monthlySavings,
    required this.annualSavings,
    required this.isEstimate,
    this.overlapGroup,
  });

  /// Most expensive first.
  final List<Subscription> subscriptions;
  final Subscription keep;
  final List<Subscription> cancel;

  /// `null` for duplicates of the same service.
  final OverlapGroup? overlapGroup;

  /// Potential savings in the display currency.
  final Money monthlySavings;
  final Money annualSavings;

  @override
  final bool isEstimate;

  @override
  Money get monthlyImpact => monthlySavings;
}

/// A single upcoming renewal ([InsightKind.annualRenewal],
/// [InsightKind.upcomingHighCostRenewal], [InsightKind.reviewReminder]).
@immutable
final class RenewalEvidence extends InsightEvidence {
  const RenewalEvidence({
    required this.subscription,
    required this.date,
    required this.daysUntil,
    required this.convertedPayment,
    required this.convertedMonthly,
    this.shareBasisPoints,
    this.shareIsEstimate = false,
  });

  final Subscription subscription;
  final DateTime date;
  final int daysUntil;

  /// The charge in the subscription's own currency.
  Money get payment => subscription.price;

  /// The charge in the display currency, or `null` without a rate.
  final Money? convertedPayment;

  /// Monthly equivalent in the display currency, or `null` without a rate.
  final Money? convertedMonthly;

  /// The charge as a share of current monthly recurring spending, in basis
  /// points, or `null` when that total is incomplete (missing rates).
  final int? shareBasisPoints;

  /// [shareBasisPoints] involves a conversion (the charge or the monthly
  /// total), so it is shown with "≈".
  final bool shareIsEstimate;

  @override
  bool get isEstimate {
    final converted = convertedPayment;
    return converted != null &&
        converted.currencyCode != subscription.currencyCode;
  }

  @override
  Money? get monthlyImpact => convertedMonthly;

  @override
  DateTime get dueDate => date;
}

/// Several projected payments close together ([InsightKind.renewalCluster]).
@immutable
final class RenewalClusterEvidence extends InsightEvidence {
  const RenewalClusterEvidence({
    required this.payments,
    required this.windowStart,
    required this.windowEnd,
    required this.total,
  });

  /// Soonest first; a subscription may appear more than once.
  final List<ProjectedPayment> payments;
  final DateTime windowStart;
  final DateTime windowEnd;

  /// Projected cash flow in the display currency (not a recurring cost).
  final ConvertedTotal total;

  List<Subscription> get subscriptions {
    final seen = <String>{};
    return [
      for (final payment in payments)
        if (seen.add(payment.subscription.id)) payment.subscription,
    ];
  }

  @override
  bool get isEstimate => total.isConverted;

  /// Cash flow, not a recurring cost, so it doesn't rank by impact.
  @override
  Money? get monthlyImpact => null;

  @override
  DateTime get dueDate => windowStart;
}

/// A price change in the **same currency** ([InsightKind.priceChange]),
/// compared as normalized monthly equivalents.
@immutable
final class PriceChangeEvidence extends InsightEvidence {
  const PriceChangeEvidence({
    required this.subscription,
    required this.effectiveOn,
    required this.previousPrice,
    required this.previousCycle,
    required this.previousMonthly,
    required this.annualChange,
    required this.changeBasisPoints,
    required this.convertedMonthlyChange,
  });

  final Subscription subscription;

  /// When the new terms started (the revision's `until` date).
  final DateTime effectiveOn;

  final Money previousPrice;
  final BillingCycle previousCycle;
  final Money previousMonthly;

  Money get currentPrice => subscription.price;
  BillingCycle get currentCycle => subscription.billingCycle;
  Money get currentMonthly => subscription.monthlyCost;

  /// Signed monthly-equivalent change, in the subscription's currency.
  Money get monthlyChange => currentMonthly - previousMonthly;

  /// Signed change in annual cost, in the subscription's currency.
  final Money annualChange;

  /// Signed change in basis points, or `null` when the previous price was
  /// zero (no percentage against zero).
  final int? changeBasisPoints;

  /// Absolute monthly change in the display currency, or `null` without a
  /// rate.
  final Money? convertedMonthlyChange;

  bool get isIncrease => monthlyChange.minorUnits > 0;

  @override
  bool get isEstimate =>
      convertedMonthlyChange != null &&
      convertedMonthlyChange!.currencyCode != subscription.currencyCode;

  @override
  Money? get monthlyImpact => convertedMonthlyChange;

  @override
  DateTime get changedOn => effectiveOn;
}

/// Why the terms changed without a comparable price change.
enum TermsChangeReason { currency, billingCycle }

/// A currency or billing-cycle change ([InsightKind.termsChange]). Amounts
/// in different currencies are never compared, so there is no percentage.
@immutable
final class TermsChangeEvidence extends InsightEvidence {
  const TermsChangeEvidence({
    required this.subscription,
    required this.effectiveOn,
    required this.previousPrice,
    required this.previousCycle,
    required this.reason,
  });

  final Subscription subscription;
  final DateTime effectiveOn;
  final Money previousPrice;
  final BillingCycle previousCycle;
  final TermsChangeReason reason;

  Money get currentPrice => subscription.price;
  BillingCycle get currentCycle => subscription.billingCycle;

  @override
  bool get isEstimate => false;

  @override
  Money? get monthlyImpact => null;

  @override
  DateTime get changedOn => effectiveOn;
}

/// The subscription taking the largest share of monthly recurring spending
/// ([InsightKind.largestSubscription]).
@immutable
final class LargestSubscriptionEvidence extends InsightEvidence {
  const LargestSubscriptionEvidence({
    required this.subscription,
    required this.monthly,
    required this.annual,
    required this.monthlyTotal,
    required this.shareBasisPoints,
    required this.isEstimate,
  });

  final Subscription subscription;

  /// In the display currency.
  final Money monthly;
  final Money annual;
  final Money monthlyTotal;

  final int shareBasisPoints;

  @override
  final bool isEstimate;

  @override
  Money get monthlyImpact => monthly;
}

/// Recurring spending compared with the preceding equal period
/// ([InsightKind.spendingGrowth]). Exchange-rate movements are never
/// attributed: Billfern has no historical rates.
@immutable
final class SpendingGrowthEvidence extends InsightEvidence {
  const SpendingGrowthEvidence({
    required this.period,
    required this.comparison,
    required this.changeBasisPoints,
    required this.newSubscriptions,
    required this.priceIncreases,
    required this.billingCycleChanges,
    required this.resumed,
    required this.isEstimate,
  });

  final TrendPeriod period;

  /// From `AnalyticsCalculator.trend`, unchanged (keeps `fromZero`).
  final PeriodComparison comparison;

  /// Signed, or `null` when the baseline is zero.
  final int? changeBasisPoints;

  /// Deterministic drivers within the period.
  final List<Subscription> newSubscriptions;
  final List<Subscription> priceIncreases;
  final List<Subscription> billingCycleChanges;
  final List<Subscription> resumed;

  @override
  final bool isEstimate;

  bool get isIncrease =>
      comparison.kind == ComparisonKind.increase ||
      comparison.kind == ComparisonKind.fromZero;

  /// Average monthly change over the period, in the display currency.
  @override
  Money? get monthlyImpact =>
      comparison.change?.abs().divideRounded(period.months);
}

/// Monthly recurring spending against the budget
/// ([InsightKind.budgetNearLimit], [InsightKind.budgetExceeded]). Only
/// produced from a complete comparison (no missing exchange rates).
@immutable
final class BudgetEvidence extends InsightEvidence {
  const BudgetEvidence(this.status);

  final BudgetStatus status;

  @override
  bool get isEstimate => status.isEstimate;

  /// The amount over budget ranks exceeded budgets; otherwise none.
  @override
  Money? get monthlyImpact => status.overBy;
}
