import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/insights/data/insight_state_repository.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_evidence.dart';
import 'package:billfern/features/insights/domain/insight_feed.dart';
import 'package:billfern/features/insights/domain/insight_state.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:flutter_test/flutter_test.dart';

import 'insight_fixtures.dart';

Insight _insight(
  String id, {
  String fingerprint = 'f1',
  InsightPriority priority = InsightPriority.low,
  DateTime? validUntil,
}) => Insight(
  id: id,
  kind: InsightKind.termsChange,
  priority: priority,
  evidence: TermsChangeEvidence(
    subscription: sub('s', 1000),
    effectiveOn: DateTime(2026, 11, 1),
    previousPrice: const Money(900, 'USD'),
    previousCycle: BillingCycle.monthly,
    reason: TermsChangeReason.billingCycle,
  ),
  subscriptionIds: const ['s'],
  fingerprint: fingerprint,
  validUntil: validUntil,
);

InsightDismissal _dismissal(
  String id, {
  String fingerprint = 'f1',
  InsightPriority priority = InsightPriority.low,
  DateTime? lastSeenOn,
  DateTime? validUntil,
}) => InsightDismissal(
  insightId: id,
  fingerprint: fingerprint,
  priority: priority,
  dismissedAt: DateTime(2026, 11, 1, 9),
  lastSeenOn: lastSeenOn ?? DateTime(2026, 11, 20),
  validUntil: validUntil,
);

InsightState _state({
  List<InsightDismissal> dismissals = const [],
  List<String> reviews = const [],
}) => InsightState(
  dismissals: {for (final d in dismissals) d.insightId: d},
  reviews: {
    for (final id in reviews)
      id: ReviewMark(subscriptionId: id, markedAt: DateTime(2026, 11, 1)),
  },
);

void main() {
  group('budget validation', () {
    test('accepts positive amounts up to one million major units', () {
      expect(SubscriptionBudget.validate(const Money(5000, 'USD')), isNull);
      expect(
        SubscriptionBudget.validate(const Money(100000000, 'USD')),
        isNull,
      );
      expect(SubscriptionBudget.validate(const Money(1000000, 'JPY')), isNull);
    });

    test('refuses zero, negative and too-large amounts', () {
      expect(
        SubscriptionBudget.validate(const Money(0, 'USD')),
        BudgetError.notPositive,
      );
      expect(
        SubscriptionBudget.validate(const Money(-1, 'USD')),
        BudgetError.notPositive,
      );
      expect(
        SubscriptionBudget.validate(const Money(100000001, 'USD')),
        BudgetError.tooLarge,
      );
      expect(
        SubscriptionBudget.validate(const Money(1000001, 'JPY')),
        BudgetError.tooLarge,
      );
    });
  });

  group('dismissal visibility', () {
    test('hides an insight while its evidence is unchanged', () {
      final feed = InsightFeed.compose(
        [_insight('a'), _insight('b')],
        {'a': _dismissal('a')},
      );
      expect(feed.visible.map((i) => i.id), ['b']);
      expect(feed.dismissed.map((i) => i.id), ['a']);
    });

    test('shows it again when the evidence changes', () {
      final feed = InsightFeed.compose(
        [_insight('a', fingerprint: 'f2')],
        {'a': _dismissal('a')},
      );
      expect(feed.visible.map((i) => i.id), ['a']);
    });

    test('never suppresses an insight that became more urgent', () {
      final feed = InsightFeed.compose(
        [_insight('a', priority: InsightPriority.high)],
        {'a': _dismissal('a')},
      );
      expect(feed.visible.map((i) => i.id), ['a']);
      expect(
        InsightFeed.compose(
          [_insight('a', priority: InsightPriority.informational)],
          {'a': _dismissal('a')},
        ).visible,
        isEmpty,
      );
    });
  });

  group('housekeeping', () {
    InsightHousekeeping plan(
      InsightState state, {
      List<Insight> generated = const [],
      Set<String> current = const {},
    }) => InsightHousekeeping.plan(
      generated: generated,
      state: state,
      today: today,
      currentSubscriptionIds: current,
    );

    test('records when a dismissed insight was last generated', () {
      final result = plan(
        _state(dismissals: [_dismissal('a')]),
        generated: [_insight('a')],
      );
      expect(result.touchDismissals.single.lastSeenOn, DateTime(2026, 11, 24));
      expect(result.removeDismissals, isEmpty);
      expect(
        plan(
          _state(dismissals: [_dismissal('a', lastSeenOn: today)]),
          generated: [_insight('a')],
        ).isEmpty,
        isTrue,
      );
    });

    test('drops a dismissal whose evidence changed', () {
      final result = plan(
        _state(dismissals: [_dismissal('a')]),
        generated: [_insight('a', fingerprint: 'f2')],
      );
      expect(result.removeDismissals, ['a']);
    });

    test('drops a dismissal once its insight expired', () {
      expect(
        plan(
          _state(
            dismissals: [_dismissal('a', validUntil: DateTime(2026, 11, 23))],
          ),
        ).removeDismissals,
        ['a'],
      );
      expect(
        plan(_state(dismissals: [_dismissal('a', validUntil: today)])).isEmpty,
        isTrue,
      );
    });

    test('drops dismissals not generated for more than 30 days', () {
      expect(
        plan(
          _state(
            dismissals: [_dismissal('a', lastSeenOn: DateTime(2026, 10, 25))],
          ),
        ).isEmpty,
        isTrue,
      );
      expect(
        plan(
          _state(
            dismissals: [_dismissal('a', lastSeenOn: DateTime(2026, 10, 24))],
          ),
        ).removeDismissals,
        ['a'],
      );
    });

    test('drops review marks of subscriptions that are gone or ended', () {
      final result = plan(_state(reviews: ['kept', 'gone']), current: {'kept'});
      expect(result.removeReviews, ['gone']);
    });
  });

  group('storage format', () {
    test('dismissals round-trip', () {
      final original = _dismissal(
        'priceChange:s:2026-11-10',
        priority: InsightPriority.high,
        validUntil: DateTime(2027, 1, 9),
      );
      final map = InsightStateCodec.dismissalToMap(original);
      expect(InsightStateCodec.dismissalFromMap(map), original);
    });

    test('budgets keep integer minor units and their own currency', () {
      final budget = SubscriptionBudget(
        amount: const Money(200000, 'NOK'),
        updatedAt: DateTime(2026, 11, 24, 9),
      );
      final map = InsightStateCodec.budgetToMap(budget);
      expect(map['amountMinor'], 200000);
      expect(map['currencyCode'], 'NOK');
      expect(InsightStateCodec.budgetFromMap(map), budget);
    });

    test('corrupt or invalid records are rejected, not guessed', () {
      expect(InsightStateCodec.dismissalFromMap({'insightId': 'a'}), isNull);
      expect(
        InsightStateCodec.dismissalFromMap({
          ...InsightStateCodec.dismissalToMap(_dismissal('a')),
          'priority': 'urgent',
        }),
        isNull,
      );
      expect(
        InsightStateCodec.budgetFromMap({
          'amountMinor': 0,
          'currencyCode': 'USD',
          'updatedAt': '2026-11-24T09:00:00.000Z',
        }),
        isNull,
      );
      expect(InsightStateCodec.reviewFromMap({'subscriptionId': ''}), isNull);
    });
  });
}
