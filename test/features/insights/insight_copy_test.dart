import 'package:billfern/core/utils/currency_formatter.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_evidence.dart';
import 'package:billfern/features/insights/presentation/insight_copy.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:flutter_test/flutter_test.dart';

import 'insight_fixtures.dart';

/// A scenario that produces every Phase 6A insight kind built so far.
List<Insight> _everything() {
  final subs = [
    sub(
      'netflix',
      1549,
      name: 'Netflix',
      catalogId: 'netflix',
      category: SubscriptionCategory.entertainment,
      startedOn: DateTime(2025, 11, 1),
    ),
    sub(
      'disney',
      999,
      name: 'Disney+',
      catalogId: 'disney-plus',
      category: SubscriptionCategory.entertainment,
      startedOn: DateTime(2025, 11, 1),
      anchor: DateTime(2026, 1, 3),
    ),
    sub(
      'notion-1',
      1000,
      name: 'Notion',
      catalogId: 'notion',
      anchor: DateTime(2026, 1, 5),
    ),
    sub('notion-2', 1000, name: 'Notion', catalogId: 'notion'),
    sub(
      'stream',
      1599,
      name: 'Stream',
      priceHistory: [
        PriceRevision(
          until: DateTime(2026, 11, 10),
          priceMinor: 1299,
          currencyCode: 'USD',
          billingCycle: BillingCycle.monthly,
        ),
      ],
    ),
    sub(
      'nordic',
      1399,
      name: 'Nordic TV',
      priceHistory: [
        PriceRevision(
          until: DateTime(2026, 11, 1),
          priceMinor: 14900,
          currencyCode: 'NOK',
          billingCycle: BillingCycle.monthly,
        ),
      ],
    ),
    sub(
      'pro',
      24000,
      name: 'Pro Suite',
      cycle: BillingCycle.yearly,
      anchor: DateTime(2025, 12, 3),
    ),
    sub('big', 9000, name: 'Big Cloud', anchor: DateTime(2026, 1, 26)),
    sub('review', 500, name: 'Reviewed', anchor: DateTime(2026, 1, 7)),
  ];
  return generate(subs, reviewed: {'review'});
}

void main() {
  setUp(CurrencyFormatter.reset);

  test('the scenario covers the insight kinds built so far', () {
    final kinds = _everything().map((i) => i.kind).toSet();
    expect(
      kinds,
      containsAll([
        InsightKind.duplicateService,
        InsightKind.overlappingServices,
        InsightKind.annualRenewal,
        InsightKind.priceChange,
        InsightKind.termsChange,
        InsightKind.renewalCluster,
        InsightKind.upcomingHighCostRenewal,
        InsightKind.spendingGrowth,
        InsightKind.reviewReminder,
      ]),
    );
  });

  test('wording is neutral: no usage claims, guarantees or pressure', () {
    const banned = [
      'unused',
      "haven't used",
      'not used',
      "don't use",
      'unnecessary',
      'wasting',
      'waste',
      'forgot',
      'guarantee',
      'refund',
      'act now',
      "don't miss",
      'warning',
      'danger',
      'accidental',
      'ai-powered',
      'ai suggests',
    ];
    final insights = _everything();
    expect(insights, isNotEmpty);
    for (final insight in insights) {
      final figure = InsightCopy.keyFigure(insight);
      final text =
          '${InsightCopy.title(insight)} ${InsightCopy.message(insight)} '
                  '${figure?.label ?? ''} ${figure?.value ?? ''}'
              .toLowerCase();
      for (final phrase in banned) {
        expect(text, isNot(contains(phrase)), reason: text);
      }
    }
  });

  test('a price increase states both prices, the change and the annual '
      'impact', () {
    final insight = generate([
      sub(
        'stream',
        1599,
        name: 'Stream',
        priceHistory: [
          PriceRevision(
            until: DateTime(2026, 11, 10),
            priceMinor: 1299,
            currencyCode: 'USD',
            billingCycle: BillingCycle.monthly,
          ),
        ],
      ),
    ]).firstWhere((i) => i.kind == InsightKind.priceChange);
    expect(InsightCopy.title(insight), 'Stream price went up');
    expect(
      InsightCopy.message(insight),
      'Stream changed from \$12.99/mo to \$15.99/mo on Nov 10. That\'s 23.1% '
      'more, an additional \$36.00 in annualized recurring costs.',
    );
  });

  test('a currency change never shows a percentage', () {
    final insight = generate([
      sub(
        'nordic',
        1399,
        name: 'Nordic TV',
        priceHistory: [
          PriceRevision(
            until: DateTime(2026, 11, 1),
            priceMinor: 14900,
            currencyCode: 'NOK',
            billingCycle: BillingCycle.monthly,
          ),
        ],
      ),
    ]).firstWhere((i) => i.kind == InsightKind.termsChange);
    final message = InsightCopy.message(insight);
    expect(message, isNot(contains('%')));
    expect(message, contains("aren't compared directly"));
  });

  test('overlaps name the shared purpose and stay hypothetical', () {
    final insight = generate([
      sub(
        'netflix',
        1549,
        name: 'Netflix',
        catalogId: 'netflix',
        category: SubscriptionCategory.entertainment,
      ),
      sub(
        'disney',
        999,
        name: 'Disney+',
        catalogId: 'disney-plus',
        category: SubscriptionCategory.entertainment,
      ),
    ]).firstWhere((i) => i.kind == InsightKind.overlappingServices);
    expect(InsightCopy.title(insight), '2 video streaming services');
    expect(
      InsightCopy.message(insight),
      'You have Netflix and Disney+. They may serve a similar purpose. Review '
      'whether both are still useful to you. Keeping only Netflix would '
      'reduce recurring costs by at least \$9.99 a month (\$119.88 a year).',
    );
  });

  test('duplicates respect separate accounts', () {
    final insight = generate([
      sub('n1', 1000, name: 'Notion', catalogId: 'notion'),
      sub('n2', 1000, name: 'Notion', catalogId: 'notion'),
    ]).firstWhere((i) => i.kind == InsightKind.duplicateService);
    expect(InsightCopy.title(insight), 'You have 2 subscriptions to Notion');
    expect(
      InsightCopy.message(insight),
      startsWith('You may have separate accounts on purpose.'),
    );
  });

  test('converted amounts are marked as estimates', () {
    final insight = generate([
      sub(
        'netflix',
        1549,
        name: 'Netflix',
        catalogId: 'netflix',
        category: SubscriptionCategory.entertainment,
      ),
      // Cheaper once converted, so it's the one the savings assume cancelled.
      sub(
        'disney',
        899,
        name: 'Disney+',
        currency: 'EUR',
        catalogId: 'disney-plus',
        category: SubscriptionCategory.entertainment,
      ),
    ]).firstWhere((i) => i.kind == InsightKind.overlappingServices);
    expect(InsightCopy.message(insight), contains('≈ '));
  });

  group('key figures (dashboard preview)', () {
    test('every insight kind in the scenario has a figure from its '
        'evidence, an estimate only when the evidence is', () {
      final insights = _everything();
      for (final insight in insights) {
        final figure = InsightCopy.keyFigure(insight);
        expect(figure, isNotNull, reason: insight.id);
        expect(figure!.label, isNotEmpty);
        expect(figure.isEstimate, insight.evidence.isEstimate);
        if (!figure.isEstimate) {
          expect(figure.value, isNot(contains('≈')), reason: insight.id);
        } else {
          expect(figure.value, contains('≈'), reason: insight.id);
        }
      }
      // Nordic TV's NOK history makes the growth comparison an estimate.
      expect(
        insights
            .where((i) => i.kind == InsightKind.spendingGrowth)
            .map((i) => InsightCopy.keyFigure(i)!.isEstimate),
        everyElement(isTrue),
      );
    });

    test('overlaps show the annualized potential savings', () {
      final insight = generate([
        sub(
          'netflix',
          1549,
          name: 'Netflix',
          catalogId: 'netflix',
          category: SubscriptionCategory.entertainment,
        ),
        sub(
          'disney',
          999,
          name: 'Disney+',
          catalogId: 'disney-plus',
          category: SubscriptionCategory.entertainment,
        ),
      ]).firstWhere((i) => i.kind == InsightKind.overlappingServices);
      final figure = InsightCopy.keyFigure(insight)!;
      expect(figure.label, 'Potential savings');
      expect(figure.value, '\$119.88 a year');
    });

    test('price changes show the signed annualized change', () {
      final insight = generate([
        sub(
          'stream',
          1599,
          name: 'Stream',
          priceHistory: [
            PriceRevision(
              until: DateTime(2026, 11, 10),
              priceMinor: 1299,
              currencyCode: 'USD',
              billingCycle: BillingCycle.monthly,
            ),
          ],
        ),
      ]).firstWhere((i) => i.kind == InsightKind.priceChange);
      final figure = InsightCopy.keyFigure(insight)!;
      expect(figure.label, 'Change in annualized cost');
      expect(figure.value, '+\$36.00');
    });

    test('converted figures are marked as estimates', () {
      final insight = generate([
        sub(
          'netflix',
          1549,
          name: 'Netflix',
          catalogId: 'netflix',
          category: SubscriptionCategory.entertainment,
        ),
        sub(
          'disney',
          899,
          name: 'Disney+',
          currency: 'EUR',
          catalogId: 'disney-plus',
          category: SubscriptionCategory.entertainment,
        ),
      ]).firstWhere((i) => i.kind == InsightKind.overlappingServices);
      final figure = InsightCopy.keyFigure(insight)!;
      expect(figure.isEstimate, isTrue);
      expect(figure.value, startsWith('≈ '));
    });

    test('a budget shows the share used', () {
      final insight = generate(
        [sub('a', 9500)],
        budget: budgetOf(10000),
      ).firstWhere((i) => i.kind == InsightKind.budgetNearLimit);
      final figure = InsightCopy.keyFigure(insight)!;
      expect(figure.label, 'Budget used');
      expect(figure.value, '95%');
    });

    test('no figure when a total has unconvertible amounts', () {
      final cluster = generate(
        [
          sub('a', 1000, name: 'A', anchor: DateTime(2026, 12, 1)),
          sub('b', 1000, name: 'B', anchor: DateTime(2026, 12, 2)),
          sub(
            'y',
            1000,
            name: 'Y',
            currency: 'JPY',
            anchor: DateTime(2026, 12, 3),
          ),
        ],
        unlimited: true,
      ).singleWhere((i) => i.kind == InsightKind.renewalCluster);
      final evidence = cluster.evidence as RenewalClusterEvidence;
      expect(evidence.total.excludedCount, 1);
      expect(InsightCopy.keyFigure(cluster), isNull);
    });
  });

  group('percentages from converted amounts are marked as estimates', () {
    test('spending growth', () {
      final insight = generate([
        sub('a', 1000, startedOn: DateTime(2025, 11, 1)),
        sub('b', 2000, currency: 'EUR', startedOn: DateTime(2026, 8, 15)),
      ]).singleWhere((i) => i.kind == InsightKind.spendingGrowth);
      final evidence = insight.evidence as SpendingGrowthEvidence;
      expect(evidence.isEstimate, isTrue);
      expect(evidence.changeBasisPoints, isNotNull);
      final percent = InsightCopy.percent(evidence.changeBasisPoints!.abs());
      expect(InsightCopy.keyFigure(insight)!.value, 'Up ≈ $percent');
      expect(InsightCopy.message(insight), contains('≈ $percent more'));
    });

    test('spending growth without conversion stays exact', () {
      final insight = generate([
        sub('a', 1000, startedOn: DateTime(2025, 11, 1)),
        sub('b', 2000, startedOn: DateTime(2026, 8, 15)),
      ]).singleWhere((i) => i.kind == InsightKind.spendingGrowth);
      expect(InsightCopy.keyFigure(insight)!.value, startsWith('Up '));
      expect(InsightCopy.keyFigure(insight)!.value, isNot(contains('≈')));
    });

    test('share of monthly spending', () {
      final insight = generate([
        sub('a', 1000, name: 'A'),
        sub('b', 1000, name: 'B'),
        sub('big', 9000, name: 'Big', currency: 'EUR'),
      ]).singleWhere((i) => i.kind == InsightKind.largestSubscription);
      expect(insight.evidence.isEstimate, isTrue);
      expect(InsightCopy.keyFigure(insight)!.value, startsWith('≈ '));
      expect(InsightCopy.message(insight), contains('represents ≈ '));
    });

    test('budget used', () {
      final insight = generate(
        [sub('a', 20000)],
        budget: budgetOf(10000, 'EUR'),
      ).singleWhere((i) => i.kind == InsightKind.budgetExceeded);
      final figure = InsightCopy.keyFigure(insight)!;
      expect(figure.isEstimate, isTrue);
      expect(figure.value, startsWith('≈ '));
      expect(InsightCopy.message(insight), contains(', ≈ '));
    });

    test('estimatedPercent marks only estimates', () {
      expect(InsightCopy.estimatedPercent(2800, isEstimate: false), '28%');
      expect(InsightCopy.estimatedPercent(2800, isEstimate: true), '≈ 28%');
    });
  });

  test('percentages come from basis points', () {
    expect(InsightCopy.percent(2800), '28%');
    expect(InsightCopy.percent(1250), '12.5%');
    expect(InsightCopy.percent(2309), '23.1%');
    expect(InsightCopy.percent(5), '0.1%');
    expect(InsightCopy.percent(4), '0%');
    expect(InsightCopy.percent(-1250), '-12.5%');
  });
}
