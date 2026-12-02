import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/money/money.dart';
import '../../../core/theme/theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../domain/budget_status.dart';
import '../domain/insight.dart';
import '../domain/insight_state.dart';
import '../domain/savings_scenario.dart';
import 'insight_copy.dart';

/// Icons, labels and wording for insight screens. Every status has a text
/// label, so nothing relies on colour alone.
abstract final class InsightPresentation {
  static IconData icon(InsightKind kind) => switch (kind) {
    InsightKind.duplicateService => LucideIcons.copy,
    InsightKind.overlappingServices => LucideIcons.layers,
    InsightKind.annualRenewal ||
    InsightKind.upcomingHighCostRenewal => LucideIcons.calendarClock,
    InsightKind.renewalCluster => LucideIcons.calendarRange,
    InsightKind.largestSubscription => LucideIcons.chartPie,
    InsightKind.priceChange => LucideIcons.tag,
    InsightKind.termsChange => LucideIcons.fileText,
    InsightKind.spendingGrowth => LucideIcons.chartLine,
    InsightKind.reviewReminder => LucideIcons.bookmark,
    InsightKind.budgetNearLimit ||
    InsightKind.budgetExceeded => LucideIcons.wallet,
  };

  /// Calm, non-alarming priority labels.
  static String priorityLabel(InsightPriority priority) => switch (priority) {
    InsightPriority.high => 'Review soon',
    InsightPriority.medium => 'Worth reviewing',
    InsightPriority.low => 'For later',
    InsightPriority.informational => 'For your information',
  };

  static Color priorityTint(InsightPriority priority) => switch (priority) {
    InsightPriority.high => AppColors.yellow,
    InsightPriority.medium => AppColors.yellowSoft,
    InsightPriority.low => AppColors.lavender,
    InsightPriority.informational => AppColors.cream,
  };

  static String money(Money amount, {bool estimate = false}) =>
      '${estimate ? '≈ ' : ''}${CurrencyFormatter.format(amount)}';
}

/// Budget wording.
abstract final class BudgetCopy {
  static String levelLabel(BudgetLevel level) => switch (level) {
    BudgetLevel.none => 'No budget set',
    BudgetLevel.incomplete => 'Comparison unavailable',
    BudgetLevel.under => 'Within budget',
    BudgetLevel.nearLimit => 'Close to the limit',
    BudgetLevel.atLimit => 'At the limit',
    BudgetLevel.over => 'Over budget',
  };

  /// The saved budget in its own currency, plus the converted amount when
  /// the display currency differs.
  static String budgetAmount(BudgetStatus status) {
    final saved = CurrencyFormatter.format(status.budget!.amount);
    final display = status.budgetInDisplay;
    return status.budgetIsConverted && display != null
        ? '$saved (≈ ${CurrencyFormatter.format(display)})'
        : saved;
  }

  /// One line summarising the comparison, or why it isn't possible.
  static String summary(BudgetStatus status) {
    switch (status.level) {
      case BudgetLevel.none:
        return 'Set a monthly budget to compare it with your recurring '
            'spending.';
      case BudgetLevel.incomplete:
        if (status.budgetRateMissing) {
          return 'There is no exchange rate for '
              '${status.budget!.amount.currencyCode}, so the budget can\'t be '
              'compared with your spending.';
        }
        return 'Some subscriptions have no exchange rate, so spending is '
            'incomplete. Percentages and remaining amounts are hidden.';
      case BudgetLevel.under:
      case BudgetLevel.nearLimit:
        return '${InsightCopy.estimatedPercent(status.usedBasisPoints!, isEstimate: status.isEstimate)} used · '
            '${InsightPresentation.money(status.remaining!, estimate: status.isEstimate)} '
            'left this month';
      case BudgetLevel.atLimit:
        return '100% used · the full budget';
      case BudgetLevel.over:
        return '${InsightCopy.estimatedPercent(status.usedBasisPoints!, isEstimate: status.isEstimate)} used · '
            '${InsightPresentation.money(status.overBy!, estimate: status.isEstimate)} '
            'over';
    }
  }

  static String? validationMessage(BudgetError? error) => switch (error) {
    null => null,
    BudgetError.notPositive => 'Enter an amount above zero.',
    BudgetError.tooLarge => 'Budgets can be up to 1,000,000.',
    BudgetError.unknownCurrency => 'Choose a supported currency.',
  };
}

/// Savings-scenario wording. Everything is hypothetical.
abstract final class ScenarioCopy {
  static const String disclaimer =
      'Hypothetical: nothing is cancelled, paused or changed. Use a '
      'subscription\'s details to make real changes.';

  static String skipReason(ScenarioSkipReason reason) => switch (reason) {
    ScenarioSkipReason.notFound => 'no longer in your list',
    ScenarioSkipReason.notActive => 'paused or ended, so it costs nothing now',
    ScenarioSkipReason.duplicate => 'already counted once',
    ScenarioSkipReason.invalidPauseLength => 'pause must be 1–12 months',
  };

  static String pauseLength(int months) =>
      months == 1 ? '1 month' : '$months months';

  static String alreadyPaid(ScenarioLine line) =>
      'Billed ${line.subscription.billingCycle.label.toLowerCase()}: the '
      'current period may already be paid, so savings would start at the '
      'next renewal.';
}

/// Budget level, then the colour used alongside its text label.
extension BudgetLevelTint on BudgetLevel {
  Color get tint => switch (this) {
    BudgetLevel.over => AppColors.dangerSoft,
    BudgetLevel.nearLimit || BudgetLevel.atLimit => AppColors.yellowSoft,
    BudgetLevel.under => AppColors.mintSoft,
    BudgetLevel.none || BudgetLevel.incomplete => AppColors.lavender,
  };
}

/// Insight kinds the overview groups under "Upcoming renewals".
const Set<InsightKind> renewalKinds = {
  InsightKind.annualRenewal,
  InsightKind.upcomingHighCostRenewal,
  InsightKind.renewalCluster,
  InsightKind.reviewReminder,
};
