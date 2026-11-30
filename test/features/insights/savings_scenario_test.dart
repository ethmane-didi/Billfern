import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/insights/domain/savings_scenario.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

import 'insight_fixtures.dart';

SavingsScenario _calc(
  List<Subscription> subs,
  List<ScenarioSelection> selections, {
  List<Subscription>? history,
}) => SavingsScenarioCalculator.calculate(
  subscriptions: subs,
  history: history ?? subs,
  selections: selections,
  today: today,
  converter: usd,
);

void main() {
  final netflix = sub('netflix', 1549);
  final disney = sub('disney', 999);

  test('an empty scenario saves nothing', () {
    final scenario = _calc([netflix], const []);
    expect(scenario.isEmpty, isTrue);
    expect(scenario.monthlySavings.total, const Money(0, 'USD'));
    expect(scenario.annualizedSavings.total, const Money(0, 'USD'));
    expect(scenario.avoidablePayments.total, const Money(0, 'USD'));
    expect(scenario.currentMonthly.total, const Money(1549, 'USD'));
    expect(scenario.revisedMonthly, const Money(1549, 'USD'));
  });

  test('cancelling a monthly plan: monthly, annualized and avoidable figures '
      'stay separate', () {
    final scenario = _calc(
      [netflix, disney],
      const [ScenarioSelection.cancel('netflix')],
    );
    final line = scenario.lines.single;
    expect(line.monthly, const Money(1549, 'USD'));
    expect(line.annualized, const Money(18588, 'USD'));
    expect(line.avoidablePayments, hasLength(12)); // Dec 1 … Nov 1
    expect(line.avoidable, const Money(18588, 'USD'));
    expect(line.firstAvoidablePayment, DateTime(2026, 12, 1));
    expect(line.isLongCycle, isFalse);
    expect(scenario.currentMonthly.total, const Money(2548, 'USD'));
    expect(scenario.monthlySavings.total, const Money(1549, 'USD'));
    expect(scenario.revisedMonthly, const Money(999, 'USD'));
  });

  test('a yearly plan saves at its next renewal, not immediately', () {
    final scenario = _calc(
      [
        sub(
          'pro',
          12000,
          cycle: BillingCycle.yearly,
          anchor: DateTime(2026, 3, 1),
        ),
      ],
      const [ScenarioSelection.cancel('pro')],
    );
    final line = scenario.lines.single;
    expect(line.isLongCycle, isTrue);
    expect(line.monthly, const Money(1000, 'USD'));
    expect(line.annualized, const Money(12000, 'USD'));
    expect(line.firstAvoidablePayment, DateTime(2027, 3, 1));
    expect(line.avoidable, const Money(12000, 'USD'));
  });

  test('pausing counts only the months paused', () {
    final scenario = _calc(
      [netflix],
      const [ScenarioSelection.pause('netflix', 3)],
    );
    final line = scenario.lines.single;
    expect(line.annualized, const Money(4647, 'USD')); // 1549 × 3
    expect(line.avoidablePayments.map((p) => p.date), [
      DateTime(2026, 12, 1),
      DateTime(2027, 1, 1),
      DateTime(2027, 2, 1),
    ]);
    expect(line.avoidable, const Money(4647, 'USD'));
  });

  test('billing cycles use the existing single-rounding equivalents', () {
    final scenario = _calc(
      [
        sub('weekly', 500, cycle: BillingCycle.weekly),
        sub('quarterly', 1000, cycle: BillingCycle.quarterly),
        sub('daily', 100, cycle: const BillingCycle.custom(1, BillingUnit.day)),
      ],
      const [
        ScenarioSelection.cancel('weekly'),
        ScenarioSelection.cancel('quarterly'),
        ScenarioSelection.pause('daily', 2),
      ],
    );
    final byId = {for (final l in scenario.lines) l.subscription.id: l};
    expect(byId['weekly']!.monthly, const Money(2167, 'USD')); // 500×52/12
    expect(byId['weekly']!.annualized, const Money(26000, 'USD'));
    expect(byId['quarterly']!.monthly, const Money(333, 'USD')); // 1000×4/12
    expect(byId['quarterly']!.annualized, const Money(4000, 'USD'));
    expect(byId['daily']!.monthly, const Money(3042, 'USD')); // 100×365/12
    expect(byId['daily']!.annualized, const Money(6084, 'USD')); // 3042 × 2
    expect(
      scenario.monthlySavings.total,
      const Money(2167 + 333 + 3042, 'USD'),
    );
  });

  test('each subscription counts once; invalid selections are reported', () {
    final scenario = _calc(
      [netflix, disney, sub('paused', 500, pausedOn: DateTime(2026, 11, 1))],
      const [
        ScenarioSelection.cancel('netflix'),
        ScenarioSelection.pause('netflix', 2),
        ScenarioSelection.cancel('disney'),
        ScenarioSelection.cancel('paused'),
        ScenarioSelection.cancel('missing'),
        ScenarioSelection.pause('disney', 13),
      ],
    );
    expect(scenario.lines.map((l) => l.subscription.id), ['netflix', 'disney']);
    expect(scenario.lines.first.selection.action, ScenarioAction.cancel);
    expect(scenario.monthlySavings.total, const Money(1549 + 999, 'USD'));
    expect(scenario.skipped, {
      'netflix': ScenarioSkipReason.duplicate,
      'paused': ScenarioSkipReason.notActive,
      'missing': ScenarioSkipReason.notFound,
      'disney': ScenarioSkipReason.duplicate,
    });
  });

  test('an invalid pause length is refused', () {
    final scenario = _calc(
      [netflix],
      const [ScenarioSelection.pause('netflix', 0)],
    );
    expect(scenario.isEmpty, isTrue);
    expect(scenario.skipped['netflix'], ScenarioSkipReason.invalidPauseLength);
  });

  test('mixed currencies convert per subscription and keep the originals', () {
    final scenario = _calc(
      [sub('eur', 899, currency: 'EUR'), sub('usd', 1000)],
      const [ScenarioSelection.cancel('eur'), ScenarioSelection.cancel('usd')],
    );
    final eur = scenario.lines.first;
    expect(eur.monthly, const Money(899, 'EUR'));
    expect(eur.convertedMonthly, const Money(977, 'USD'));
    expect(eur.isConverted, isTrue);
    expect(scenario.monthlySavings.total, const Money(1977, 'USD'));
    expect(scenario.isEstimate, isTrue);
    expect(scenario.isComplete, isTrue);
  });

  test('a missing rate is reported, never mixed in or guessed', () {
    final scenario = _calc(
      [sub('jpy', 1000, currency: 'JPY'), netflix],
      const [
        ScenarioSelection.cancel('jpy'),
        ScenarioSelection.cancel('netflix'),
      ],
    );
    final jpy = scenario.lines.first;
    expect(jpy.monthly, const Money(1000, 'JPY'));
    expect(jpy.convertedMonthly, isNull);
    expect(jpy.convertedAvoidable, isNull);
    expect(scenario.monthlySavings.total, const Money(1549, 'USD'));
    expect(scenario.monthlySavings.excludedCount, 1);
    expect(scenario.monthlySavings.missingCurrencies, {'JPY'});
    expect(scenario.isComplete, isFalse);
    expect(scenario.revisedMonthly, isNull);
  });

  test('scenarios never modify subscriptions', () {
    final subs = [netflix, disney];
    final before = [...subs];
    _calc(subs, const [ScenarioSelection.cancel('netflix')]);
    expect(subs, before);
    expect(identical(subs.first, netflix), isTrue);
  });
}
