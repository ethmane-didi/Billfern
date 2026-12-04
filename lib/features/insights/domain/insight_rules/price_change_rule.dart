import '../../../../core/utils/date_math.dart';
import '../../../../shared/models/subscription.dart';
import '../insight.dart';
import '../insight_engine.dart';
import '../insight_evidence.dart';
import '../insight_identity.dart';
import '../insight_math.dart';

/// Price and terms changes from the Phase 4 revision history.
///
/// For each active subscription the **latest** recorded change is compared:
/// the terms before it (the last `PriceRevision`) against the current terms.
/// - Same currency: normalized monthly equivalents are compared
///   (`BillingCycle.monthlyCost`, one rounding step). Higher or lower is a
///   [InsightKind.priceChange]; equal with a different cycle is a
///   [InsightKind.termsChange].
/// - Different currency: a [InsightKind.termsChange] with no percentage and
///   no converted difference; amounts in different currencies are never
///   compared.
///
/// Insights stay valid for [validityDays] after the change. Current prices
/// are never applied to earlier periods.
abstract final class PriceChangeRule {
  static const int validityDays = 60;

  static List<InsightDraft> drafts(InsightContext context) => [
    for (final sub in context.input.subscriptions)
      if (sub.isActive && sub.priceHistory.isNotEmpty) ?_draft(context, sub),
  ];

  static InsightDraft? _draft(InsightContext context, Subscription sub) {
    final revision = sub.priceHistory.last;
    final effectiveOn = DateMath.dateOnly(revision.until);
    if (effectiveOn.isAfter(context.today)) return null;
    final validUntil = DateTime(
      effectiveOn.year,
      effectiveOn.month,
      effectiveOn.day + validityDays,
    );
    final scope = InsightIdentity.dateKey(effectiveOn);

    if (revision.currencyCode != sub.currencyCode) {
      return _terms(
        sub,
        revision,
        TermsChangeReason.currency,
        scope,
        validUntil,
      );
    }

    final previousMonthly = revision.monthlyCost;
    final change = sub.monthlyCost - previousMonthly;
    if (change.isZero) {
      if (revision.billingCycle == sub.billingCycle) return null;
      return _terms(
        sub,
        revision,
        TermsChangeReason.billingCycle,
        scope,
        validUntil,
      );
    }

    final previousAnnual = revision.billingCycle.annualCost(revision.price);
    return InsightDraft(
      kind: InsightKind.priceChange,
      evidence: PriceChangeEvidence(
        subscription: sub,
        effectiveOn: effectiveOn,
        previousPrice: revision.price,
        previousCycle: revision.billingCycle,
        previousMonthly: previousMonthly,
        annualChange: sub.annualCost - previousAnnual,
        changeBasisPoints: InsightMath.basisPoints(
          change.minorUnits,
          previousMonthly.minorUnits,
        ),
        convertedMonthlyChange: context.converter.convert(change.abs()),
      ),
      subscriptions: [sub],
      scope: scope,
      validUntil: validUntil,
    );
  }

  static InsightDraft _terms(
    Subscription sub,
    PriceRevision revision,
    TermsChangeReason reason,
    String scope,
    DateTime validUntil,
  ) => InsightDraft(
    kind: InsightKind.termsChange,
    evidence: TermsChangeEvidence(
      subscription: sub,
      effectiveOn: DateMath.dateOnly(revision.until),
      previousPrice: revision.price,
      previousCycle: revision.billingCycle,
      reason: reason,
    ),
    subscriptions: [sub],
    scope: scope,
    validUntil: validUntil,
  );
}
