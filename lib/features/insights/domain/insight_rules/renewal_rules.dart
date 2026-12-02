import '../../../../core/utils/date_math.dart';
import '../../../dashboard/domain/spending_calculator.dart';
import '../insight.dart';
import '../insight_engine.dart';
import '../insight_evidence.dart';
import '../insight_identity.dart';
import '../insight_ranking.dart';

/// Renewal insights, all built on `SpendingCalculator.projectedPayments`
/// and `Subscription.nextRenewal` (paused and ended subscriptions are never
/// projected). No notifications are scheduled (Phase 7).
abstract final class RenewalRules {
  /// A high-cost renewal is flagged this many days ahead.
  static const int highCostWindowDays = 14;

  /// A cluster window starts within this many days …
  static const int clusterHorizonDays = 30;

  /// … and spans this many days (inclusive).
  static const int clusterSpanDays = 7;

  /// Payments needed for a cluster, from at least two subscriptions.
  static const int clusterMinimumPayments = 3;

  /// A marked-for-review subscription is reminded this many days ahead.
  static const int reviewWindowDays = 14;

  /// [InsightKind.upcomingHighCostRenewal]: the next payment of a
  /// subscription within [highCostWindowDays] that is at least
  /// [InsightPriorities.highCostBasisPoints] of monthly recurring spending.
  /// Suppressed when that total is incomplete (missing rates).
  static List<InsightDraft> highCostRenewals(InsightContext context) {
    if (!context.sharesAreReliable) return const [];
    final payments = SpendingCalculator.projectedPayments(
      context.input.subscriptions,
      context.today,
      context.converter,
      withinDays: highCostWindowDays,
    );
    final seen = <String>{};
    final drafts = <InsightDraft>[];
    for (final payment in payments) {
      final sub = payment.subscription;
      if (!seen.add(sub.id)) continue; // the next payment only
      final share = context.shareOfMonthly(payment.convertedAmount);
      if (share == null || share < InsightPriorities.highCostBasisPoints) {
        continue;
      }
      drafts.add(
        InsightDraft(
          kind: InsightKind.upcomingHighCostRenewal,
          evidence: RenewalEvidence(
            subscription: sub,
            date: payment.date,
            daysUntil: payment.daysUntil,
            convertedPayment: payment.convertedAmount,
            convertedMonthly: context.converter.convert(sub.monthlyCost),
            shareBasisPoints: share,
            shareIsEstimate:
                context.monthlyTotal.isConverted ||
                payment.convertedAmount?.currencyCode != sub.currencyCode,
          ),
          subscriptions: [sub],
          scope: InsightIdentity.dateKey(payment.date),
          validUntil: payment.date,
          extraFingerprint: ['share=$share'],
        ),
      );
    }
    return drafts;
  }

  /// [InsightKind.renewalCluster]: the earliest [clusterSpanDays]-day window
  /// starting within [clusterHorizonDays] that holds at least
  /// [clusterMinimumPayments] payments from two or more subscriptions.
  static List<InsightDraft> cluster(InsightContext context) {
    final payments = SpendingCalculator.projectedPayments(
      context.input.subscriptions,
      context.today,
      context.converter,
      withinDays: clusterHorizonDays + clusterSpanDays - 1,
    );
    for (final start in payments) {
      if (start.daysUntil > clusterHorizonDays) break;
      final windowEnd = DateTime(
        start.date.year,
        start.date.month,
        start.date.day + clusterSpanDays - 1,
      );
      final window = [
        for (final payment in payments)
          if (!payment.date.isBefore(start.date) &&
              !payment.date.isAfter(windowEnd))
            payment,
      ];
      final distinct = window.map((p) => p.subscription.id).toSet();
      if (window.length < clusterMinimumPayments || distinct.length < 2) {
        continue;
      }
      final evidence = RenewalClusterEvidence(
        payments: window,
        windowStart: start.date,
        windowEnd: windowEnd,
        total: SpendingCalculator.convertedSum(
          window.map((payment) => payment.subscription),
          (sub) => sub.price,
          context.converter,
        ),
      );
      return [
        InsightDraft(
          kind: InsightKind.renewalCluster,
          evidence: evidence,
          subscriptions: evidence.subscriptions,
          scope: InsightIdentity.dateKey(start.date),
          validUntil: window.last.date,
          extraFingerprint: [
            for (final payment in window)
              '${payment.subscription.id}@'
                  '${InsightIdentity.dateKey(payment.date)}',
          ],
        ),
      ];
    }
    return const [];
  }

  /// [InsightKind.reviewReminder]: a subscription the user marked for
  /// review that renews within [reviewWindowDays].
  static List<InsightDraft> reviewReminders(InsightContext context) {
    final reviewed = context.input.reviewedSubscriptionIds;
    if (reviewed.isEmpty) return const [];
    final drafts = <InsightDraft>[];
    for (final sub in context.input.subscriptions) {
      if (!sub.isActive || !reviewed.contains(sub.id)) continue;
      final date = sub.nextRenewal(context.today);
      if (date == null) continue;
      final days = DateMath.daysBetween(context.today, date);
      if (days > reviewWindowDays) continue;
      final converted = context.converter.convert(sub.price);
      drafts.add(
        InsightDraft(
          kind: InsightKind.reviewReminder,
          evidence: RenewalEvidence(
            subscription: sub,
            date: date,
            daysUntil: days,
            convertedPayment: converted,
            convertedMonthly: context.converter.convert(sub.monthlyCost),
            shareBasisPoints: context.shareOfMonthly(converted),
            shareIsEstimate:
                context.monthlyTotal.isConverted ||
                converted?.currencyCode != sub.currencyCode,
          ),
          subscriptions: [sub],
          scope: InsightIdentity.dateKey(date),
          validUntil: date,
        ),
      );
    }
    return drafts;
  }
}
