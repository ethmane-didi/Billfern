import '../../../core/money/money.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_labels.dart';
import '../../../shared/models/billing_cycle.dart';
import '../../../shared/models/subscription.dart';
import '../../analytics/domain/analytics_models.dart';
import '../domain/budget_status.dart';
import '../domain/insight.dart';
import '../domain/insight_evidence.dart';

/// All insight wording, generated from typed evidence. No figure is typed in
/// here: every amount, share and date comes from the evidence.
///
/// Rules (enforced by tests): neutral language only. Never claim a service
/// is unused, unnecessary or wasted (Billfern has no usage data), never
/// promise savings or refunds, and never pressure the user. Savings are
/// "potential"; converted amounts are marked "≈".
abstract final class InsightCopy {
  static String title(Insight insight) => switch (insight.evidence) {
    OverlapEvidence(:final subscriptions, :final overlapGroup) =>
      overlapGroup == null
          ? 'You have ${subscriptions.length} subscriptions to '
                '${subscriptions.first.name}'
          : '${subscriptions.length} ${overlapGroup.noun} services',
    RenewalEvidence(:final subscription, :final date, :final daysUntil) =>
      switch (insight.kind) {
        InsightKind.reviewReminder =>
          'Review ${subscription.name} before it renews',
        InsightKind.upcomingHighCostRenewal =>
          '${subscription.name} renews ${_relative(daysUntil)}',
        _ => '${subscription.name} renews ${DateLabels.shortDate(date)}',
      },
    RenewalClusterEvidence(
      :final payments,
      :final windowStart,
      :final windowEnd,
    ) =>
      '${payments.length} renewals between ${DateLabels.shortDate(windowStart)} '
          'and ${DateLabels.shortDate(windowEnd)}',
    final PriceChangeEvidence e =>
      '${e.subscription.name} price went ${e.isIncrease ? 'up' : 'down'}',
    TermsChangeEvidence(:final subscription) =>
      '${subscription.name} billing terms changed',
    LargestSubscriptionEvidence(:final subscription) =>
      '${subscription.name} is your largest subscription',
    final SpendingGrowthEvidence e =>
      'Recurring spending is ${e.isIncrease ? 'up' : 'down'}',
    BudgetEvidence() =>
      insight.kind == InsightKind.budgetExceeded
          ? 'Over your monthly budget'
          : 'Close to your monthly budget',
  };

  static String message(Insight insight) => switch (insight.evidence) {
    final OverlapEvidence e => _overlap(e),
    final RenewalEvidence e => _renewal(insight.kind, e),
    final RenewalClusterEvidence e => _cluster(e),
    final PriceChangeEvidence e => _priceChange(e),
    final TermsChangeEvidence e => _termsChange(e),
    final LargestSubscriptionEvidence e =>
      'It represents ${estimatedPercent(e.shareBasisPoints, isEstimate: e.isEstimate)} '
          'of your monthly recurring '
          'expenses (${_money(e.monthly, e.isEstimate)} a month). Worth '
          'checking that the plan still fits.',
    final SpendingGrowthEvidence e => _growth(e),
    final BudgetEvidence e => _budget(e.status),
  };

  /// The single figure that best summarises [insight] in a compact preview
  /// (the dashboard card), or `null` when no reliable figure exists (for
  /// example a renewal cluster with an unconvertible amount). Every value
  /// comes from the evidence; converted values carry "≈".
  static InsightFigure? keyFigure(Insight insight) {
    switch (insight.evidence) {
      case final OverlapEvidence e:
        return InsightFigure(
          label: 'Potential savings',
          value: '${_money(e.annualSavings, e.isEstimate)} a year',
          isEstimate: e.isEstimate,
        );
      case final RenewalEvidence e:
        return InsightFigure(
          label: 'Projected charge',
          value: _charge(e),
          isEstimate: e.isEstimate,
        );
      case final RenewalClusterEvidence e:
        if (e.total.excludedCount > 0) return null;
        return InsightFigure(
          label: 'Projected charges',
          value: _money(e.total.total, e.total.isConverted),
          isEstimate: e.total.isConverted,
        );
      case final PriceChangeEvidence e:
        return InsightFigure(
          label: 'Change in annualized cost',
          value: CurrencyFormatter.signed(e.annualChange),
          isEstimate: false,
        );
      case final TermsChangeEvidence e:
        return InsightFigure(
          label: 'Billed now',
          value: _terms(e.currentPrice, e.currentCycle),
          isEstimate: false,
        );
      case final LargestSubscriptionEvidence e:
        return InsightFigure(
          label: 'Share of monthly spending',
          value: estimatedPercent(e.shareBasisPoints, isEstimate: e.isEstimate),
          isEstimate: e.isEstimate,
        );
      case final SpendingGrowthEvidence e:
        final points = e.changeBasisPoints;
        if (points == null) {
          return InsightFigure(
            label: 'Last ${e.period.label} (estimated)',
            value: _money(e.comparison.current, e.isEstimate),
            isEstimate: e.isEstimate,
          );
        }
        return InsightFigure(
          label: 'Compared with the ${e.period.label} before',
          value:
              '${e.isIncrease ? 'Up' : 'Down'} '
              '${estimatedPercent(points.abs(), isEstimate: e.isEstimate)}',
          isEstimate: e.isEstimate,
        );
      case final BudgetEvidence e:
        return InsightFigure(
          label: 'Budget used',
          value: estimatedPercent(
            e.status.usedBasisPoints!,
            isEstimate: e.status.isEstimate,
          ),
          isEstimate: e.status.isEstimate,
        );
    }
  }

  static String _overlap(OverlapEvidence e) {
    final savings =
        '${_money(e.monthlySavings, e.isEstimate)} a month '
        '(${_money(e.annualSavings, e.isEstimate)} a year)';
    if (e.overlapGroup == null) {
      return 'You may have separate accounts on purpose. Review whether you '
          'need all of them; keeping one would reduce recurring costs by '
          'about $savings.';
    }
    final count = e.subscriptions.length;
    return 'You have ${_names(e.subscriptions)}. They may serve a similar '
        'purpose. Review whether ${count == 2 ? 'both' : 'all $count'} are still useful to you. Keeping '
        'only ${e.keep.name} would reduce recurring costs by at least '
        '$savings.';
  }

  static String _renewal(InsightKind kind, RenewalEvidence e) {
    final sub = e.subscription;
    final charge = _charge(e);
    return switch (kind) {
      InsightKind.reviewReminder =>
        'You marked ${sub.name} for review. It renews '
            '${_relative(e.daysUntil).toLowerCase()} for $charge. Consider '
            'whether you still need it.',
      InsightKind.upcomingHighCostRenewal =>
        'A charge of $charge is projected on ${DateLabels.shortDate(e.date)}'
            '${e.shareBasisPoints == null ? '' : ', about ${estimatedPercent(e.shareBasisPoints!, isEstimate: e.shareIsEstimate)} of your monthly recurring spending'}'
            '. Worth reviewing before it renews.',
      _ =>
        'A ${sub.billingCycle.label.toLowerCase()} charge of $charge is '
            'projected ${_relative(e.daysUntil).toLowerCase()}. Review the plan '
            'before it renews; you can also compare plans directly with '
            '${sub.name}.',
    };
  }

  static String _cluster(RenewalClusterEvidence e) {
    final total = e.total;
    final amount = total.excludedCount > 0
        ? 'charges'
        : '${_money(total.total, total.isConverted)} in charges';
    final note = total.excludedCount > 0
        ? ' Some amounts can\'t be converted to your display currency.'
        : '';
    return '${_names(e.subscriptions)} are projected to bring $amount within '
        'seven days.$note';
  }

  static String _priceChange(PriceChangeEvidence e) {
    final name = e.subscription.name;
    final from = _terms(e.previousPrice, e.previousCycle);
    final to = _terms(e.currentPrice, e.currentCycle);
    final points = e.changeBasisPoints;
    final share = points == null
        ? ''
        : ' That\'s ${percent(points.abs())} ${e.isIncrease ? 'more' : 'less'}';
    final annual = CurrencyFormatter.format(e.annualChange.abs());
    final impact = e.isIncrease
        ? 'an additional $annual in annualized recurring costs'
        : '$annual less in annualized recurring costs';
    final joiner = points == null ? ' That\'s' : ',';
    return '$name changed from $from to $to on '
        '${DateLabels.shortDate(e.effectiveOn)}.$share$joiner $impact.';
  }

  static String _termsChange(TermsChangeEvidence e) {
    final name = e.subscription.name;
    final from = _terms(e.previousPrice, e.previousCycle);
    final to = _terms(e.currentPrice, e.currentCycle);
    final date = DateLabels.shortDate(e.effectiveOn);
    return switch (e.reason) {
      TermsChangeReason.currency =>
        '$name is billed $to instead of $from since $date. The currency '
            'changed, so the amounts aren\'t compared directly.',
      TermsChangeReason.billingCycle =>
        '$name is billed $to instead of $from since $date. The monthly '
            'equivalent is unchanged.',
    };
  }

  static String _growth(SpendingGrowthEvidence e) {
    final c = e.comparison;
    final period = e.period.label;
    final current = _money(c.current, e.isEstimate);
    final change = switch (c.kind) {
      ComparisonKind.fromZero => 'up from nothing in the $period before',
      _ =>
        '${e.changeBasisPoints == null ? '' : '${estimatedPercent(e.changeBasisPoints!.abs(), isEstimate: e.isEstimate)} '}'
            '${e.isIncrease ? 'more' : 'less'} than the $period before '
            '(${_money(c.previous!, e.isEstimate)})',
    };
    final drivers = [
      if (e.newSubscriptions.isNotEmpty)
        _count(e.newSubscriptions.length, 'new subscription'),
      if (e.priceIncreases.isNotEmpty)
        'price increases on ${_names(e.priceIncreases)}',
      if (e.billingCycleChanges.isNotEmpty)
        'billing changes on ${_names(e.billingCycleChanges)}',
      if (e.resumed.isNotEmpty) '${_names(e.resumed)} resumed',
    ];
    final because = drivers.isEmpty
        ? ''
        : ' Contributing: ${drivers.join('; ')}.';
    return 'Over the last $period your estimated recurring spending was '
        '$current, $change.$because';
  }

  static String _budget(BudgetStatus status) {
    final spending = _money(status.spending.total, status.spending.isConverted);
    final saved = CurrencyFormatter.format(status.budget!.amount);
    final budget = status.budgetIsConverted
        ? '$saved (≈ ${CurrencyFormatter.format(status.budgetInDisplay!)})'
        : saved;
    final used = estimatedPercent(
      status.usedBasisPoints!,
      isEstimate: status.isEstimate,
    );
    final detail = switch (status.level) {
      BudgetLevel.over =>
        'That\'s ${_money(status.overBy!, status.isEstimate)} over.',
      BudgetLevel.atLimit => 'That\'s the full budget.',
      _ => '${_money(status.remaining!, status.isEstimate)} is left.',
    };
    return 'Your estimated monthly recurring spending is $spending, $used of '
        'your $budget budget. $detail';
  }

  /// Basis points as a percentage: "28%", "12.5%".
  static String percent(int basisPoints) {
    final tenths = (basisPoints.abs() * 2 + 10) ~/ 20;
    final sign = basisPoints < 0 ? '-' : '';
    final whole = tenths ~/ 10;
    final fraction = tenths % 10;
    return fraction == 0 ? '$sign$whole%' : '$sign$whole.$fraction%';
  }

  /// [percent], marked "≈" when it is derived from converted amounts (the
  /// same rule as money), so a converted share or growth figure is never
  /// presented as exact.
  static String estimatedPercent(int basisPoints, {required bool isEstimate}) =>
      '${isEstimate ? '≈ ' : ''}${percent(basisPoints)}';

  static String _charge(RenewalEvidence e) {
    final original = CurrencyFormatter.format(e.payment);
    final converted = e.convertedPayment;
    if (converted == null || !e.isEstimate) return original;
    return '$original (≈ ${CurrencyFormatter.format(converted)})';
  }

  static String _terms(Money price, BillingCycle cycle) =>
      '${CurrencyFormatter.format(price)}/${cycle.shortLabel}';

  static String _money(Money amount, bool isEstimate) =>
      '${isEstimate ? '≈ ' : ''}${CurrencyFormatter.format(amount)}';

  static String _relative(int days) => DateLabels.relativeDays(days);

  static String _count(int count, String noun) =>
      '$count ${count == 1 ? noun : '${noun}s'}';

  static String _names(List<Subscription> subs) {
    final names = [for (final sub in subs) sub.name];
    if (names.length <= 1) return names.join();
    return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }
}

/// A labelled figure from an insight's evidence, already formatted.
class InsightFigure {
  const InsightFigure({
    required this.label,
    required this.value,
    required this.isEstimate,
  });

  final String label;
  final String value;

  /// The value involves a currency conversion (shown with "≈").
  final bool isEstimate;
}
