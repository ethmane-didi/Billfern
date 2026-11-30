import 'package:billfern/core/money/currency_converter.dart';
import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/dashboard/domain/dashboard_models.dart';
import 'package:billfern/features/insights/domain/budget_status.dart';
import 'package:flutter_test/flutter_test.dart';

import 'insight_fixtures.dart';

ConvertedTotal _spending(
  int minorUnits, {
  String currency = 'USD',
  int excluded = 0,
  bool converted = false,
}) => ConvertedTotal(
  total: Money(minorUnits, currency),
  excludedCount: excluded,
  missingCurrencies: excluded > 0 ? const {'JPY'} : const {},
  isConverted: converted,
);

BudgetStatus _status(
  int spent, {
  int budget = 10000,
  String budgetCurrency = 'USD',
  MoneyConverter? converter,
  int excluded = 0,
}) => BudgetCalculator.status(
  budget: budgetOf(budget, budgetCurrency),
  spending: _spending(
    spent,
    currency: (converter ?? usd).targetCurrency,
    excluded: excluded,
  ),
  converter: converter ?? usd,
);

void main() {
  test('no budget means no comparison', () {
    final status = BudgetCalculator.status(
      budget: null,
      spending: _spending(5000),
      converter: usd,
    );
    expect(status.level, BudgetLevel.none);
    expect(status.hasBudget, isFalse);
    expect(status.isComplete, isFalse);
  });

  group('thresholds use exact integer comparisons', () {
    test('below 90% is under budget, with what is left', () {
      final status = _status(8999);
      expect(status.level, BudgetLevel.under);
      expect(status.usedBasisPoints, 8999);
      expect(status.remaining, const Money(1001, 'USD'));
      expect(status.overBy, isNull);
      expect(_status(0).remaining, const Money(10000, 'USD'));
    });

    test('exactly 90% up to just below the budget is near the limit', () {
      expect(_status(9000).level, BudgetLevel.nearLimit);
      expect(_status(9000).usedBasisPoints, 9000);
      expect(_status(9999).level, BudgetLevel.nearLimit);
    });

    test('exactly the budget is at the limit, with nothing left', () {
      final status = _status(10000);
      expect(status.level, BudgetLevel.atLimit);
      expect(status.usedBasisPoints, 10000);
      expect(status.remaining, const Money(0, 'USD'));
      expect(status.overBy, isNull);
    });

    test('one minor unit above is over budget', () {
      final status = _status(10001);
      expect(status.level, BudgetLevel.over);
      expect(status.usedBasisPoints, 10001);
      expect(status.overBy, const Money(1, 'USD'));
      expect(status.remaining, isNull);
    });
  });

  group('budget currency', () {
    test('a budget in another currency is converted for the comparison '
        'only', () {
      final status = _status(17000, budget: 200000, budgetCurrency: 'NOK');
      expect(status.budget!.amount, const Money(200000, 'NOK'));
      expect(status.budgetInDisplay, usd.convert(const Money(200000, 'NOK')));
      expect(status.budgetInDisplay!.minorUnits, 18519);
      expect(status.budgetIsConverted, isTrue);
      expect(status.isEstimate, isTrue);
      expect(status.level, BudgetLevel.nearLimit);
    });

    test('changing the display currency never rewrites the budget', () {
      final eur = MoneyConverter(targetCurrency: 'EUR', rateState: mockRates);
      final status = _status(9000, budget: 10000, converter: eur);
      expect(status.budget!.amount, const Money(10000, 'USD'));
      expect(status.budgetInDisplay!.currencyCode, 'EUR');
      expect(status.budgetInDisplay, eur.convert(const Money(10000, 'USD')));
    });

    test('the same currency is exact, not an estimate', () {
      final status = _status(5000);
      expect(status.budgetIsConverted, isFalse);
      expect(status.isEstimate, isFalse);
    });
  });

  group('incomplete information is stated, never guessed', () {
    test('no exchange rate for the budget', () {
      final status = _status(5000, budget: 50000, budgetCurrency: 'JPY');
      expect(status.level, BudgetLevel.incomplete);
      expect(status.budgetRateMissing, isTrue);
      expect(status.budget!.amount, const Money(50000, 'JPY'));
      expect(status.usedBasisPoints, isNull);
      expect(status.remaining, isNull);
      expect(status.overBy, isNull);
    });

    test('spending that leaves out a subscription', () {
      final status = _status(5000, excluded: 1);
      expect(status.level, BudgetLevel.incomplete);
      expect(status.spendingIncomplete, isTrue);
      expect(status.budgetInDisplay, const Money(10000, 'USD'));
      expect(status.usedBasisPoints, isNull);
    });
  });
}
