import 'package:flutter/foundation.dart';

import '../../../core/money/currency_converter.dart';
import '../../../core/money/money.dart';
import '../../dashboard/domain/dashboard_models.dart';
import 'insight_math.dart';
import 'insight_state.dart';

/// Where monthly recurring spending stands against the budget.
enum BudgetLevel {
  /// No budget set.
  none,

  /// A comparison isn't possible: the budget can't be converted to the
  /// display currency, or spending leaves out subscriptions without an
  /// exchange rate. No percentage, remaining or exceeded figure is given.
  incomplete,

  /// Below [BudgetCalculator.nearLimitBasisPoints] of the budget.
  under,

  /// At least 90% of the budget, but below it.
  nearLimit,

  /// Exactly the budget.
  atLimit,

  /// Above the budget.
  over,
}

/// Monthly recurring spending compared with the [SubscriptionBudget].
///
/// The budget keeps its own amount and currency. When it differs from the
/// display currency it is converted for the comparison only
/// ([budgetInDisplay], an estimate); the saved budget is never rewritten.
@immutable
class BudgetStatus {
  const BudgetStatus({
    required this.budget,
    required this.spending,
    required this.level,
    this.budgetInDisplay,
    this.usedBasisPoints,
    this.remaining,
    this.overBy,
  });

  /// The saved budget, unchanged, or `null` when none is set.
  final SubscriptionBudget? budget;

  /// Current monthly recurring spending (the dashboard hero total), with its
  /// exclusions.
  final ConvertedTotal spending;

  /// The budget in the display currency, or `null` without a budget or a
  /// rate.
  final Money? budgetInDisplay;

  final BudgetLevel level;

  /// Share of the budget used, in basis points (`null` unless complete).
  final int? usedBasisPoints;

  /// What is left of the budget (`null` unless complete and not over).
  final Money? remaining;

  /// How far spending exceeds the budget (`null` unless over).
  final Money? overBy;

  bool get hasBudget => budget != null;

  /// Whether a full comparison (percentage, remaining, exceeded) exists.
  bool get isComplete =>
      level != BudgetLevel.none && level != BudgetLevel.incomplete;

  /// The budget had to be converted to the display currency.
  bool get budgetIsConverted {
    final display = budgetInDisplay;
    final saved = budget;
    return saved != null &&
        display != null &&
        display.currencyCode != saved.amount.currencyCode;
  }

  /// No exchange rate for the budget's currency.
  bool get budgetRateMissing => budget != null && budgetInDisplay == null;

  /// Spending leaves out subscriptions without an exchange rate.
  bool get spendingIncomplete => spending.excludedCount > 0;

  /// Any figure involves a conversion.
  bool get isEstimate => budgetIsConverted || spending.isConverted;
}

/// Compares spending with the budget using exact integer arithmetic.
abstract final class BudgetCalculator {
  /// The "approaching the budget" threshold: 90% (specification section 8).
  static const int nearLimitBasisPoints = 9000;

  /// [spending] must be the current monthly recurring spending in the
  /// display currency (`SpendingCalculator.totalForMonth`).
  static BudgetStatus status({
    required SubscriptionBudget? budget,
    required ConvertedTotal spending,
    required MoneyConverter converter,
  }) {
    if (budget == null) {
      return BudgetStatus(
        budget: null,
        spending: spending,
        level: BudgetLevel.none,
      );
    }
    final display = converter.convert(budget.amount);
    if (display == null ||
        display.minorUnits <= 0 ||
        spending.excludedCount > 0) {
      return BudgetStatus(
        budget: budget,
        spending: spending,
        budgetInDisplay: display,
        level: BudgetLevel.incomplete,
      );
    }
    final spent = spending.total.minorUnits;
    final limit = display.minorUnits;
    final BudgetLevel level;
    if (spent > limit) {
      level = BudgetLevel.over;
    } else if (spent == limit) {
      level = BudgetLevel.atLimit;
    } else if (spent * 10000 >= limit * nearLimitBasisPoints) {
      level = BudgetLevel.nearLimit;
    } else {
      level = BudgetLevel.under;
    }
    return BudgetStatus(
      budget: budget,
      spending: spending,
      budgetInDisplay: display,
      level: level,
      usedBasisPoints: InsightMath.basisPoints(spent, limit),
      remaining: spent <= limit ? display - spending.total : null,
      overBy: spent > limit ? spending.total - display : null,
    );
  }
}
