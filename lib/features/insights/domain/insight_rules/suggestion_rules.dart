import '../../../../core/utils/date_math.dart';
import '../../../analytics/domain/analytics_models.dart';
import '../../../analytics/domain/smart_suggestion_engine.dart';
import '../insight.dart';
import '../insight_engine.dart';
import '../insight_evidence.dart';
import '../insight_identity.dart';
import '../insight_math.dart';
import '../insight_ranking.dart';

/// Maps the Phase 4 [SmartSuggestionEngine] (duplicates, overlaps, annual
/// renewals, largest subscription) into insights. The suggestion engine
/// stays the single source of these rules and of their savings figures.
abstract final class SuggestionRules {
  static List<InsightDraft> drafts(
    InsightContext context,
    SmartSuggestionEngine engine,
  ) {
    final suggestions = engine.suggest(
      context.input.subscriptions,
      context.today,
      context.converter,
    );
    return [
      for (final suggestion in suggestions.items) ?_draft(context, suggestion),
    ];
  }

  static InsightDraft? _draft(InsightContext context, SmartSuggestion s) {
    switch (s.kind) {
      case SuggestionKind.duplicateService:
      case SuggestionKind.overlappingServices:
        return InsightDraft(
          kind: s.kind == SuggestionKind.duplicateService
              ? InsightKind.duplicateService
              : InsightKind.overlappingServices,
          evidence: OverlapEvidence(
            subscriptions: s.subscriptions,
            keep: s.keep!,
            cancel: s.cancel,
            overlapGroup: s.overlapGroup,
            monthlySavings: s.monthlySavings,
            annualSavings: s.yearlySavings,
            isEstimate: s.isEstimate,
          ),
          subscriptions: s.subscriptions,
          extraFingerprint: [
            'keep=${s.keep!.id}',
            'savings=${s.monthlySavings.minorUnits}',
          ],
        );
      case SuggestionKind.annualRenewal:
        final sub = s.subscriptions.single;
        final date = s.date!;
        final converted = context.converter.convert(sub.price);
        return InsightDraft(
          kind: InsightKind.annualRenewal,
          evidence: RenewalEvidence(
            subscription: sub,
            date: date,
            daysUntil: DateMath.daysBetween(context.today, date),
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
        );
      case SuggestionKind.largestSubscription:
        // A share is only meaningful when every subscription was converted.
        if (!context.sharesAreReliable) return null;
        final sub = s.subscriptions.single;
        final total = context.monthlyTotal.total;
        final share = InsightMath.shareOf(s.monthlySavings, total);
        if (share == null ||
            share < InsightPriorities.expensiveLowBasisPoints) {
          return null;
        }
        return InsightDraft(
          kind: InsightKind.largestSubscription,
          evidence: LargestSubscriptionEvidence(
            subscription: sub,
            monthly: s.monthlySavings,
            annual: s.yearlySavings,
            monthlyTotal: total,
            shareBasisPoints: share,
            isEstimate: s.isEstimate || context.monthlyTotal.isConverted,
          ),
          subscriptions: [sub],
          extraFingerprint: ['total=${total.minorUnits}', 'share=$share'],
        );
    }
  }
}
