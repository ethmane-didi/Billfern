import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/analytics/domain/analytics_models.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_engine.dart';
import 'package:billfern/features/insights/domain/insight_evidence.dart';
import 'package:billfern/features/insights/domain/insight_ranking.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/overlap_group.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:flutter_test/flutter_test.dart';

import 'insight_fixtures.dart';

PriceRevision _revision(
  int priceMinor, {
  DateTime? until,
  String currency = 'USD',
  BillingCycle cycle = BillingCycle.monthly,
}) => PriceRevision(
  until: until ?? DateTime(2026, 11, 10),
  priceMinor: priceMinor,
  currencyCode: currency,
  billingCycle: cycle,
);

void main() {
  group('overlaps use curated groups, not broad categories', () {
    final netflix = sub(
      'netflix',
      1549,
      catalogId: 'netflix',
      category: SubscriptionCategory.entertainment,
    );
    final youtube = sub(
      'yt',
      1399,
      catalogId: 'youtube-premium',
      category: SubscriptionCategory.entertainment,
    );
    final disney = sub(
      'disney',
      999,
      catalogId: 'disney-plus',
      category: SubscriptionCategory.entertainment,
    );

    test('YouTube Premium is not an overlap with Netflix', () {
      final insights = generate([netflix, youtube]);
      expect(ofKind(insights, InsightKind.overlappingServices), isEmpty);
    });

    test('two video streaming services overlap; savings keep the priciest', () {
      final overlap = ofKind(
        generate([netflix, youtube, disney]),
        InsightKind.overlappingServices,
      ).single;
      expect(overlap.id, 'overlappingServices:disney,netflix');
      expect(overlap.subscriptionIds.toSet(), {'netflix', 'disney'});
      expect(overlap.priority, InsightPriority.medium);
      final evidence = overlap.evidence as OverlapEvidence;
      expect(evidence.overlapGroup, OverlapGroup.videoStreaming);
      expect(evidence.keep.id, 'netflix');
      expect(evidence.monthlySavings, const Money(999, 'USD'));
      expect(evidence.annualSavings, const Money(11988, 'USD'));
    });

    test('the id survives edits; the fingerprint follows the evidence', () {
      final before = ofKind(
        generate([netflix, disney]),
        InsightKind.overlappingServices,
      ).single;
      final repriced = ofKind(
        generate([netflix.copyWith(priceMinor: 1799), disney]),
        InsightKind.overlappingServices,
      ).single;
      final renamed = ofKind(
        generate([netflix.copyWith(name: 'Netflix (family)'), disney]),
        InsightKind.overlappingServices,
      ).single;
      expect(repriced.id, before.id);
      expect(repriced.fingerprint, isNot(before.fingerprint));
      expect(renamed.fingerprint, before.fingerprint);
    });
  });

  group('price and terms changes', () {
    test('a recent same-currency increase of 10% or more is high priority', () {
      final insight = ofKind(
        generate([
          sub('stream', 1599, priceHistory: [_revision(1299)]),
        ]),
        InsightKind.priceChange,
      ).single;
      expect(insight.id, 'priceChange:stream:2026-11-10');
      expect(insight.priority, InsightPriority.high);
      expect(insight.validUntil, DateTime(2027, 1, 9));
      final evidence = insight.evidence as PriceChangeEvidence;
      expect(evidence.isIncrease, isTrue);
      expect(evidence.previousMonthly, const Money(1299, 'USD'));
      expect(evidence.monthlyChange, const Money(300, 'USD'));
      expect(evidence.changeBasisPoints, 2309);
      expect(evidence.annualChange, const Money(3600, 'USD'));
      expect(evidence.convertedMonthlyChange, const Money(300, 'USD'));
    });

    test('expires 60 days after the change and loses urgency after 30', () {
      final subs = [
        sub('stream', 1599, priceHistory: [_revision(1299)]),
      ];
      expect(
        ofKind(
          generate(subs, on: DateTime(2027, 1, 9)),
          InsightKind.priceChange,
        ).single.priority,
        InsightPriority.low,
      );
      expect(
        ofKind(
          generate(subs, on: DateTime(2027, 1, 10)),
          InsightKind.priceChange,
        ),
        isEmpty,
      );
    });

    test('a decrease is informational, with a negative change', () {
      final insight = ofKind(
        generate([
          sub('stream', 1599, priceHistory: [_revision(1999)]),
        ]),
        InsightKind.priceChange,
      ).single;
      expect(insight.priority, InsightPriority.informational);
      final evidence = insight.evidence as PriceChangeEvidence;
      expect(evidence.isIncrease, isFalse);
      expect(evidence.changeBasisPoints, -2001);
    });

    test('a currency change is a terms change, never a percentage', () {
      final insights = generate([
        sub('stream', 1399, priceHistory: [_revision(14900, currency: 'NOK')]),
      ]);
      expect(ofKind(insights, InsightKind.priceChange), isEmpty);
      final terms = ofKind(insights, InsightKind.termsChange).single;
      expect(terms.priority, InsightPriority.informational);
      expect(
        (terms.evidence as TermsChangeEvidence).reason,
        TermsChangeReason.currency,
      );
    });

    test(
      'a cycle change with the same monthly equivalent is a terms change',
      () {
        final terms = ofKind(
          generate([
            sub(
              'pro',
              14400,
              cycle: BillingCycle.yearly,
              priceHistory: [_revision(1200)],
            ),
          ]),
          InsightKind.termsChange,
        ).single;
        expect(
          (terms.evidence as TermsChangeEvidence).reason,
          TermsChangeReason.billingCycle,
        );
      },
    );

    test('paused subscriptions produce no price insight', () {
      final insights = generate([
        sub(
          'stream',
          1599,
          pausedOn: DateTime(2026, 11, 15),
          priceHistory: [_revision(1299)],
        ),
      ]);
      expect(ofKind(insights, InsightKind.priceChange), isEmpty);
    });
  });

  group('shares need a complete total', () {
    final reliable = [
      sub('a', 3000, anchor: DateTime(2026, 1, 26)),
      sub('b', 1000),
      sub('c', 1000),
    ];

    test('largest subscription and high-cost renewal use basis points', () {
      final insights = generate(reliable);
      final largest = ofKind(insights, InsightKind.largestSubscription).single;
      expect(largest.priority, InsightPriority.medium);
      expect(
        (largest.evidence as LargestSubscriptionEvidence).shareBasisPoints,
        6000,
      );
      final renewal = ofKind(
        insights,
        InsightKind.upcomingHighCostRenewal,
      ).single;
      expect(renewal.subscriptionIds, ['a']);
      expect(renewal.priority, InsightPriority.high); // in 2 days
      expect((renewal.evidence as RenewalEvidence).shareBasisPoints, 6000);
    });

    test('are suppressed when a subscription has no exchange rate', () {
      final insights = generate([
        ...reliable,
        sub('d', 50000, currency: 'JPY'),
      ]);
      expect(ofKind(insights, InsightKind.largestSubscription), isEmpty);
      expect(ofKind(insights, InsightKind.upcomingHighCostRenewal), isEmpty);
    });
  });

  group('renewal clusters', () {
    test('three payments from different subscriptions within seven days', () {
      final cluster = ofKind(
        generate([
          sub('x', 1000),
          sub('y', 1000, anchor: DateTime(2026, 1, 3)),
          sub('z', 1000, anchor: DateTime(2026, 1, 5)),
        ]),
        InsightKind.renewalCluster,
      ).single;
      expect(cluster.id, 'renewalCluster:x,y,z:2026-12-01');
      expect(cluster.priority, InsightPriority.medium);
      expect(cluster.validUntil, DateTime(2026, 12, 5));
      final evidence = cluster.evidence as RenewalClusterEvidence;
      expect(evidence.payments, hasLength(3));
      expect(evidence.total.total, const Money(3000, 'USD'));
    });

    test('need three payments and at least two subscriptions', () {
      expect(
        ofKind(
          generate([
            sub('x', 1000),
            sub('y', 1000, anchor: DateTime(2026, 1, 3)),
          ]),
          InsightKind.renewalCluster,
        ),
        isEmpty,
      );
      expect(
        ofKind(
          generate([
            sub('daily', 100, cycle: BillingCycle.custom(1, BillingUnit.day)),
          ]),
          InsightKind.renewalCluster,
        ),
        isEmpty,
      );
    });
  });

  group('review reminders', () {
    final subs = [
      sub('y', 500, anchor: DateTime(2026, 1, 3)),
      sub('z', 5000, anchor: DateTime(2026, 1, 15)),
    ];

    test('remind before a marked subscription renews', () {
      final reminder = ofKind(
        generate(subs, reviewed: {'y'}),
        InsightKind.reviewReminder,
      ).single;
      expect(reminder.id, 'reviewReminder:y:2026-12-03');
      expect(reminder.priority, InsightPriority.informational);
    });

    test('only for subscriptions the user marked', () {
      expect(ofKind(generate(subs), InsightKind.reviewReminder), isEmpty);
    });

    test('renewal insights about the same payment are merged', () {
      final insights = generate(
        [
          sub(
            'pro',
            12000,
            cycle: BillingCycle.yearly,
            anchor: DateTime(2025, 12, 3),
          ),
          sub('w', 1000, anchor: DateTime(2026, 1, 20)),
        ],
        reviewed: {'pro'},
      );
      final aboutPro = insights.where(
        (i) =>
            i.evidence is RenewalEvidence && i.subscriptionIds.contains('pro'),
      );
      expect(aboutPro.map((i) => i.kind), [InsightKind.annualRenewal]);
      expect(aboutPro.single.priority, InsightPriority.medium);
    });
  });

  group('spending growth (AnalyticsCalculator, unchanged)', () {
    final longStanding = sub('a', 1000, startedOn: DateTime(2025, 11, 1));

    test('an increase with full history names its drivers', () {
      final growth = ofKind(
        generate([
          longStanding,
          sub('b', 2000, startedOn: DateTime(2026, 8, 15)),
        ]),
        InsightKind.spendingGrowth,
      ).single;
      expect(growth.id, 'spendingGrowth::6m:2026-11');
      expect(growth.priority, InsightPriority.low);
      final evidence = growth.evidence as SpendingGrowthEvidence;
      expect(evidence.comparison.kind, ComparisonKind.increase);
      expect(evidence.comparison.current, const Money(14000, 'USD'));
      expect(evidence.comparison.previous, const Money(6000, 'USD'));
      expect(evidence.changeBasisPoints, 13333);
      expect(evidence.newSubscriptions.map((s) => s.id), ['b']);
    });

    test('no insight without a fully tracked earlier period', () {
      expect(
        ofKind(
          generate([sub('a', 1000, startedOn: DateTime(2026, 3, 1))]),
          InsightKind.spendingGrowth,
        ),
        isEmpty,
      );
    });

    test('ended subscriptions keep counting in earlier months', () {
      final ended = sub(
        'b',
        2000,
        startedOn: DateTime(2025, 11, 1),
        endedOn: DateTime(2026, 3, 1),
      );
      final growth = ofKind(
        generate([longStanding], history: [longStanding, ended]),
        InsightKind.spendingGrowth,
      ).single;
      expect(growth.priority, InsightPriority.informational);
      final evidence = growth.evidence as SpendingGrowthEvidence;
      expect(evidence.comparison.kind, ComparisonKind.decrease);
      expect(evidence.comparison.previous, const Money(12000, 'USD'));
      expect(evidence.changeBasisPoints, -5000);
    });
  });

  group('ranking and limits', () {
    final many = [
      for (var i = 0; i < 25; i++)
        sub(
          'p${i.toString().padLeft(2, '0')}',
          1000 + i,
          priceHistory: [_revision(900)],
        ),
    ];

    test('at most 20 insights, in deterministic ranked order', () {
      final insights = generate(many);
      expect(insights, hasLength(LocalInsightEngine.maxInsights));
      for (var i = 1; i < insights.length; i++) {
        expect(
          InsightRanking.compare(insights[i - 1], insights[i]),
          lessThanOrEqualTo(0),
        );
      }
      expect(insights.first.priority, InsightPriority.high);
      expect(generate(many), insights); // same input, same output
    });

    test(
      'higher priority wins over impact; sooner dates win within a tier',
      () {
        final insights = generate([
          sub('a', 3000, anchor: DateTime(2026, 1, 26)),
          sub('b', 1000),
          sub('c', 1000),
          sub('stream', 1599, priceHistory: [_revision(1299)]),
        ]);
        final priorities = [for (final i in insights) i.priority.index];
        expect(priorities, [...priorities]..sort((x, y) => y.compareTo(x)));
      },
    );

    test('sample insights are marked as sample', () {
      final insights = generate([
        sub(
          'netflix',
          1549,
          catalogId: 'netflix',
          category: SubscriptionCategory.entertainment,
        ),
        sub(
          'disney',
          999,
          catalogId: 'disney-plus',
          category: SubscriptionCategory.entertainment,
        ),
      ], isSample: true);
      expect(insights, isNotEmpty);
      expect(insights.every((i) => i.isSample), isTrue);
    });
  });
}
