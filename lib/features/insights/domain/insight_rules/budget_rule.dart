import '../budget_status.dart';
import '../insight.dart';
import '../insight_engine.dart';
import '../insight_evidence.dart';

/// Budget insights (specification section 8):
/// [InsightKind.budgetNearLimit] from 90% of the budget up to and including
/// 100%, [InsightKind.budgetExceeded] above it. Incomplete comparisons
/// (missing exchange rates) produce no insight: the budget status states the
/// limitation instead of a misleading figure.
abstract final class BudgetRule {
  static List<InsightDraft> drafts(InsightContext context) {
    final status = BudgetCalculator.status(
      budget: context.input.budget,
      spending: context.monthlyTotal,
      converter: context.converter,
    );
    final kind = switch (status.level) {
      BudgetLevel.over => InsightKind.budgetExceeded,
      BudgetLevel.nearLimit ||
      BudgetLevel.atLimit => InsightKind.budgetNearLimit,
      BudgetLevel.none || BudgetLevel.incomplete || BudgetLevel.under => null,
    };
    if (kind == null) return const [];
    final budget = status.budget!;
    return [
      InsightDraft(
        kind: kind,
        evidence: BudgetEvidence(status),
        subscriptions: const [],
        scope: 'budget',
        extraFingerprint: [
          'budget=${budget.amount.minorUnits}${budget.amount.currencyCode}',
          'spending=${status.spending.total.minorUnits}',
          'used=${status.usedBasisPoints}',
        ],
      ),
    ];
  }
}
