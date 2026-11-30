import 'package:billfern/core/money/money.dart';
import 'package:billfern/core/utils/currency_formatter.dart';
import 'package:billfern/features/insights/domain/budget_status.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_evidence.dart';
import 'package:billfern/features/insights/domain/insight_feed.dart';
import 'package:billfern/features/insights/domain/insight_state.dart';
import 'package:billfern/features/insights/presentation/insight_copy.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

import 'insight_fixtures.dart';

Iterable<Insight> _budgetInsights(List<Insight> insights) => insights.where(
  (i) =>
      i.kind == InsightKind.budgetNearLimit ||
      i.kind == InsightKind.budgetExceeded,
);

PriceRevision _revision(int priceMinor) => PriceRevision(
  until: DateTime(2026, 11, 10),
  priceMinor: priceMinor,
  currencyCode: 'USD',
  billingCycle: BillingCycle.monthly,
);

void main() {
  setUp(CurrencyFormatter.reset);

  group('budget insights', () {
    test('from 90% of the budget: near the limit, medium priority', () {
      final insight = _budgetInsights(
        generate([sub('a', 9500)], budget: budgetOf(10000)),
      ).single;
      expect(insight.kind, InsightKind.budgetNearLimit);
      expect(insight.id, 'budgetNearLimit::budget');
      expect(insight.priority, InsightPriority.medium);
      expect(insight.subscriptionIds, isEmpty);
      final status = (insight.evidence as BudgetEvidence).status;
      expect(status.usedBasisPoints, 9500);
      expect(status.remaining, const Money(500, 'USD'));
      expect(
        InsightCopy.message(insight),
        'Your estimated monthly recurring spending is \$95.00, 95% of your '
        '\$100.00 budget. \$5.00 is left.',
      );
    });

    test('exactly the budget is still "near", not "exceeded"', () {
      final insight = _budgetInsights(
        generate([sub('a', 10000)], budget: budgetOf(10000)),
      ).single;
      expect(insight.kind, InsightKind.budgetNearLimit);
      expect(InsightCopy.message(insight), endsWith("That's the full budget."));
    });

    test('above the budget: exceeded, high priority, with the amount over', () {
      final insight = _budgetInsights(
        generate([sub('a', 12000)], budget: budgetOf(10000)),
      ).single;
      expect(insight.kind, InsightKind.budgetExceeded);
      expect(insight.priority, InsightPriority.high);
      final status = (insight.evidence as BudgetEvidence).status;
      expect(status.overBy, const Money(2000, 'USD'));
      expect(InsightCopy.title(insight), 'Over your monthly budget');
      expect(
        InsightCopy.message(insight),
        endsWith("120% of your \$100.00 budget. That's \$20.00 over."),
      );
    });

    test('under 90% or without a budget: no budget insight', () {
      expect(
        _budgetInsights(generate([sub('a', 8999)], budget: budgetOf(10000))),
        isEmpty,
      );
      expect(_budgetInsights(generate([sub('a', 20000)])), isEmpty);
    });

    test('a converted budget is an estimate and shows its own currency', () {
      final insight = _budgetInsights(
        generate([sub('a', 9500)], budget: budgetOf(9200, 'EUR')),
      ).single;
      final status = (insight.evidence as BudgetEvidence).status;
      expect(status.budget!.amount, const Money(9200, 'EUR'));
      expect(status.budgetInDisplay, const Money(10000, 'USD'));
      expect(insight.evidence.isEstimate, isTrue);
      expect(InsightCopy.message(insight), contains('€92.00 (≈ \$100.00)'));
    });

    test('missing exchange rates produce no budget insight', () {
      expect(
        _budgetInsights(
          generate([
            sub('a', 9500),
            sub('b', 500, currency: 'JPY'),
          ], budget: budgetOf(10000)),
        ),
        isEmpty,
      );
      expect(
        _budgetInsights(
          generate([sub('a', 9500)], budget: budgetOf(50000, 'JPY')),
        ),
        isEmpty,
      );
    });

    test('a dismissed "near" insight does not hide an exceeded budget', () {
      final near = _budgetInsights(
        generate([sub('a', 9500)], budget: budgetOf(10000)),
      ).single;
      final over = _budgetInsights(
        generate([sub('a', 12000)], budget: budgetOf(10000)),
      ).single;
      final dismissal = InsightDismissal(
        insightId: near.id,
        fingerprint: near.fingerprint,
        priority: near.priority,
        dismissedAt: DateTime(2026, 11, 24, 9),
        lastSeenOn: today,
      );
      final feed = InsightFeed.compose([over], {near.id: dismissal});
      expect(feed.visible, [over]);
    });

    test('spending changes are new evidence for the same budget insight', () {
      final a = _budgetInsights(
        generate([sub('a', 9500)], budget: budgetOf(10000)),
      ).single;
      final b = _budgetInsights(
        generate([sub('a', 9600)], budget: budgetOf(10000)),
      ).single;
      expect(b.id, a.id);
      expect(b.fingerprint, isNot(a.fingerprint));
    });

    test('budget wording stays neutral', () {
      for (final spent in [9500, 10000, 12000]) {
        final insight = _budgetInsights(
          generate([sub('a', spent)], budget: budgetOf(10000)),
        ).single;
        final text =
            '${InsightCopy.title(insight)} ${InsightCopy.message(insight)}'
                .toLowerCase();
        for (final phrase in [
          'warning',
          'danger',
          'wasting',
          'guarantee',
          'act now',
        ]) {
          expect(text, isNot(contains(phrase)), reason: text);
        }
      }
    });
  });

  group('visible limit and dismissals (A2 follow-ups)', () {
    final many = [
      for (var i = 0; i < 25; i++)
        sub(
          'p${i.toString().padLeft(2, '0')}',
          1000 + i,
          priceHistory: [_revision(900)],
        ),
    ];

    test('the engine can return every eligible insight', () {
      expect(generate(many), hasLength(20));
      expect(generate(many, unlimited: true).length, greaterThan(20));
    });

    test('dismissed insights do not take a visible slot', () {
      final eligible = generate(many, unlimited: true);
      final dismissals = {
        for (final insight in eligible.take(3))
          insight.id: InsightDismissal(
            insightId: insight.id,
            fingerprint: insight.fingerprint,
            priority: insight.priority,
            dismissedAt: DateTime(2026, 11, 24, 9),
            lastSeenOn: today,
          ),
      };
      final feed = InsightFeed.compose(eligible, dismissals);
      expect(feed.visible, hasLength(InsightFeed.maxVisible));
      expect(feed.visible, eligible.skip(3).take(20).toList());
      expect(feed.dismissed, eligible.take(3).toList());
    });

    test('a dismissal ranked outside the visible limit is kept', () {
      final eligible = generate(many, unlimited: true);
      final last = eligible.last;
      expect(eligible.indexOf(last), greaterThanOrEqualTo(20));
      final plan = InsightHousekeeping.plan(
        generated: eligible,
        state: InsightState(
          dismissals: {
            last.id: InsightDismissal(
              insightId: last.id,
              fingerprint: last.fingerprint,
              priority: last.priority,
              dismissedAt: DateTime(2026, 9, 1, 9),
              lastSeenOn: DateTime(2026, 9, 1),
            ),
          },
        ),
        today: today,
        currentSubscriptionIds: {for (final s in many) s.id},
      );
      expect(plan.removeDismissals, isEmpty);
      expect(plan.touchDismissals.single.lastSeenOn, today);
    });
  });

  test('budget status levels are exhaustive for insights', () {
    // Every level maps to either an insight kind or none (compile-time
    // switch in BudgetRule); this guards the near/at/over boundaries.
    for (final (spent, kind) in [
      (8999, null),
      (9000, InsightKind.budgetNearLimit),
      (10000, InsightKind.budgetNearLimit),
      (10001, InsightKind.budgetExceeded),
    ]) {
      final kinds = _budgetInsights(
        generate([sub('a', spent)], budget: budgetOf(10000)),
      ).map((i) => i.kind);
      expect(kinds, kind == null ? isEmpty : [kind], reason: '$spent');
    }
    expect(BudgetLevel.values, hasLength(6));
  });
}
