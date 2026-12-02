import 'package:flutter/widgets.dart';

import '../../../../core/money/money.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../shared/models/billing_cycle.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../analytics/domain/analytics_models.dart';
import '../../domain/budget_status.dart';
import '../../domain/insight_evidence.dart';
import '../insight_copy.dart';
import '../insight_presentation.dart';

/// The facts behind an insight, in plain language. Every value comes from
/// the insight's evidence; nothing is calculated here.
class EvidenceFacts extends StatelessWidget {
  const EvidenceFacts({super.key, required this.evidence});

  final InsightEvidence evidence;

  @override
  Widget build(BuildContext context) {
    final facts = _facts(evidence);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < facts.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            _Fact(label: facts[i].$1, value: facts[i].$2),
          ],
        ],
      ),
    );
  }

  static String _money(Money amount, {bool estimate = false}) =>
      InsightPresentation.money(amount, estimate: estimate);

  static String _terms(Money price, BillingCycle cycle) =>
      '${CurrencyFormatter.format(price)} ${cycle.label.toLowerCase()}';

  static List<(String, String)> _facts(InsightEvidence evidence) {
    switch (evidence) {
      case OverlapEvidence(
        :final subscriptions,
        :final keep,
        :final monthlySavings,
        :final annualSavings,
        :final isEstimate,
      ):
        return [
          ('Services', subscriptions.map((s) => s.name).join(', ')),
          ('Kept in this estimate', keep.name),
          (
            'Potential monthly savings',
            _money(monthlySavings, estimate: isEstimate),
          ),
          (
            'Potential annualized savings',
            _money(annualSavings, estimate: isEstimate),
          ),
        ];
      case RenewalEvidence(
        :final date,
        :final daysUntil,
        :final payment,
        :final convertedPayment,
        :final shareBasisPoints,
        :final shareIsEstimate,
      ):
        return [
          (
            'Projected renewal',
            '${DateLabels.shortDate(date)} · '
                '${DateLabels.relativeDays(daysUntil)}',
          ),
          (
            'Projected charge',
            convertedPayment == null ||
                    convertedPayment.currencyCode == payment.currencyCode
                ? CurrencyFormatter.format(payment)
                : '${CurrencyFormatter.format(payment)} '
                      '(≈ ${CurrencyFormatter.format(convertedPayment)})',
          ),
          if (shareBasisPoints != null)
            (
              'Share of monthly spending',
              InsightCopy.estimatedPercent(
                shareBasisPoints,
                isEstimate: shareIsEstimate,
              ),
            ),
        ];
      case RenewalClusterEvidence(:final payments, :final total):
        return [
          for (final payment in payments)
            (
              '${payment.subscription.name} · '
                  '${DateLabels.shortDate(payment.date)}',
              CurrencyFormatter.format(payment.subscription.price),
            ),
          (
            'Projected charges in total',
            total.excludedCount > 0
                ? 'Not shown: some amounts have no exchange rate'
                : _money(total.total, estimate: total.isConverted),
          ),
        ];
      case PriceChangeEvidence():
        return [
          ('Before', _terms(evidence.previousPrice, evidence.previousCycle)),
          ('Now', _terms(evidence.currentPrice, evidence.currentCycle)),
          ('Since', DateLabels.shortDate(evidence.effectiveOn)),
          if (evidence.changeBasisPoints != null)
            ('Change', InsightCopy.percent(evidence.changeBasisPoints!)),
          (
            'Change in annualized cost',
            CurrencyFormatter.signed(evidence.annualChange),
          ),
        ];
      case TermsChangeEvidence():
        return [
          ('Before', _terms(evidence.previousPrice, evidence.previousCycle)),
          ('Now', _terms(evidence.currentPrice, evidence.currentCycle)),
          ('Since', DateLabels.shortDate(evidence.effectiveOn)),
          (
            'What changed',
            evidence.reason == TermsChangeReason.currency
                ? 'The billing currency (amounts aren\'t compared)'
                : 'The billing cycle (same monthly equivalent)',
          ),
        ];
      case LargestSubscriptionEvidence(
        :final monthly,
        :final monthlyTotal,
        :final shareBasisPoints,
        :final isEstimate,
      ):
        return [
          ('Monthly equivalent', _money(monthly, estimate: isEstimate)),
          (
            'Share of monthly spending',
            InsightCopy.estimatedPercent(
              shareBasisPoints,
              isEstimate: isEstimate,
            ),
          ),
          (
            'Monthly recurring spending',
            _money(monthlyTotal, estimate: isEstimate),
          ),
        ];
      case SpendingGrowthEvidence():
        final c = evidence.comparison;
        return [
          (
            'Last ${evidence.period.label} (estimated)',
            _money(c.current, estimate: evidence.isEstimate),
          ),
          if (c.previous != null)
            (
              'The ${evidence.period.label} before',
              _money(c.previous!, estimate: evidence.isEstimate),
            ),
          if (evidence.changeBasisPoints != null)
            (
              'Change',
              InsightCopy.estimatedPercent(
                evidence.changeBasisPoints!,
                isEstimate: evidence.isEstimate,
              ),
            ),
          if (c.kind == ComparisonKind.fromZero) ('Change', 'Up from nothing'),
          if (evidence.newSubscriptions.isNotEmpty)
            (
              'New subscriptions',
              evidence.newSubscriptions.map((s) => s.name).join(', '),
            ),
          if (evidence.priceIncreases.isNotEmpty)
            (
              'Price increases',
              evidence.priceIncreases.map((s) => s.name).join(', '),
            ),
          if (evidence.billingCycleChanges.isNotEmpty)
            (
              'Billing changes',
              evidence.billingCycleChanges.map((s) => s.name).join(', '),
            ),
          if (evidence.resumed.isNotEmpty)
            ('Resumed', evidence.resumed.map((s) => s.name).join(', ')),
        ];
      case BudgetEvidence(:final status):
        return [
          ('Monthly budget', BudgetCopy.budgetAmount(status)),
          (
            'Monthly recurring spending',
            _money(
              status.spending.total,
              estimate: status.spending.isConverted,
            ),
          ),
          (
            'Used',
            InsightCopy.estimatedPercent(
              status.usedBasisPoints!,
              isEstimate: status.isEstimate,
            ),
          ),
          if (status.level == BudgetLevel.over)
            ('Over by', _money(status.overBy!, estimate: status.isEstimate))
          else
            ('Left', _money(status.remaining!, estimate: status.isEstimate)),
        ];
    }
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textMuted,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTypography.labelLarge,
            ),
          ),
        ],
      ),
    );
  }
}
