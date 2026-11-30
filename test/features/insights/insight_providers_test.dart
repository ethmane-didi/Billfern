import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/insights/domain/budget_status.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_feed.dart';
import 'package:billfern/features/insights/domain/insight_state.dart';
import 'package:billfern/features/insights/presentation/providers/insight_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../account/account_test.dart' show alex, alexId, app, blair, signIn;
import 'insight_fixtures.dart' as fx;

InsightStateController _state(ProviderContainer c) =>
    c.read(insightStateControllerProvider.notifier);

Subscription _netflix([int price = 1549]) => fx.sub(
  'netflix',
  price,
  name: 'Netflix',
  catalogId: 'netflix',
  category: SubscriptionCategory.entertainment,
);

Subscription _disney() => fx.sub(
  'disney',
  999,
  name: 'Disney+',
  catalogId: 'disney-plus',
  category: SubscriptionCategory.entertainment,
);

/// Lets scheduled housekeeping and its write finish.
Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Insight _overlap(ProviderContainer c) => c
    .read(generatedInsightsProvider)
    .firstWhere((i) => i.kind == InsightKind.overlappingServices);

void main() {
  group('identity isolation', () {
    test(
      'each identity sees only its own budget; switching refreshes it',
      () async {
        final c = (await app()).container;
        expect(await _state(c).setBudget(const Money(5000, 'USD')), isNull);
        expect(
          c.read(subscriptionBudgetProvider)!.amount,
          const Money(5000, 'USD'),
        );

        await signIn(c, alex);
        expect(c.read(subscriptionBudgetProvider), isNull);
        await _state(c).setBudget(const Money(9000, 'EUR'));

        await c.read(authControllerProvider.notifier).signOut();
        expect(
          c.read(subscriptionBudgetProvider)!.amount,
          const Money(5000, 'USD'),
          reason: 'signing out never shows the previous account\'s state',
        );

        await signIn(c, blair);
        expect(c.read(subscriptionBudgetProvider), isNull);

        await c.read(authControllerProvider.notifier).signOut();
        await signIn(c, alex);
        expect(
          c.read(subscriptionBudgetProvider)!.amount,
          const Money(9000, 'EUR'),
        );
      },
    );

    test('review marks and dismissals stay with their identity', () async {
      final c = (await app()).container;
      await c.read(subscriptionsProvider.notifier).add(_netflix());
      await c.read(subscriptionsProvider.notifier).add(_disney());
      await _state(c).markForReview('netflix');
      await _state(c).dismiss(_overlap(c));
      expect(c.read(reviewedSubscriptionIdsProvider), {'netflix'});

      await signIn(c, alex);
      expect(c.read(reviewedSubscriptionIdsProvider), isEmpty);
      expect(c.read(insightStateControllerProvider).dismissals, isEmpty);

      await c.read(authControllerProvider.notifier).signOut();
      expect(c.read(reviewedSubscriptionIdsProvider), {'netflix'});
      expect(c.read(insightStateControllerProvider).dismissals, hasLength(1));
    });

    test('a write that outlives an identity switch never reaches the new '
        'identity', () async {
      final c = (await app()).container;
      await signIn(c, alex);
      final pending = _state(c).setBudget(const Money(7000, 'USD'));
      final switching = c.read(authControllerProvider.notifier).signOut();
      await pending;
      await switching;

      final active = c.read(activeLocalStoreProvider)!;
      expect(active.identity.isGuest, isTrue);
      expect(active.insightState.state.budget, isNull);
      expect(c.read(subscriptionBudgetProvider), isNull);
    });

    test('guest data is not transferred when signing in', () async {
      final c = (await app()).container;
      await _state(c).setBudget(const Money(5000, 'USD'));
      await signIn(c, alex);
      expect(c.read(subscriptionBudgetProvider), isNull);
    });
  });

  group('deletion and erase follow the Phase 5 rules', () {
    test('account deletion removes the account\'s insight state', () async {
      final setup = await app();
      final c = setup.container;
      await signIn(c, alex);
      await _state(c).setBudget(const Money(9000, 'EUR'));
      await c.read(authControllerProvider.notifier).deleteAccount();

      expect(c.read(activeLocalStoreProvider)!.identity.isGuest, isTrue);
      final reopened = await setup.opener.open(LocalIdentity.account(alexId));
      expect(reopened.insightState.state.budget, isNull);
      await reopened.close();
    });

    test('erasing this device clears the guest\'s insight state', () async {
      final c = (await app()).container;
      await _state(c).setBudget(const Money(5000, 'USD'));
      await c.read(authControllerProvider.notifier).eraseThisDevice();
      expect(c.read(subscriptionBudgetProvider), isNull);
    });
  });

  group('sample mode', () {
    test('nothing done with sample data is persisted or leaks into real '
        'state', () async {
      final c = (await app()).container;
      await c.read(subscriptionsProvider.notifier).add(_netflix());
      await _state(c).markForReview('netflix');
      await _state(c).setBudget(const Money(5000, 'USD'));

      await c.read(dataModeProvider.notifier).set(DataMode.sample);
      expect(c.read(insightStateControllerProvider).budget, isNull);
      expect(c.read(reviewedSubscriptionIdsProvider), isEmpty);
      final sampleInsight = c.read(generatedInsightsProvider).first;
      expect(sampleInsight.isSample, isTrue);
      await _state(c).dismiss(sampleInsight);
      await _state(c).setBudget(const Money(1, 'USD'));
      expect(c.read(insightFeedProvider).dismissed, isNotEmpty);

      await c.read(dataModeProvider.notifier).set(DataMode.personal);
      final real = c.read(activeLocalStoreProvider)!.insightState.state;
      expect(real.dismissals, isEmpty);
      expect(real.budget!.amount, const Money(5000, 'USD'));
      expect(c.read(reviewedSubscriptionIdsProvider), {'netflix'});

      await c.read(dataModeProvider.notifier).set(DataMode.sample);
      expect(
        c.read(insightStateControllerProvider).dismissals,
        isEmpty,
        reason: 'each sample session starts fresh',
      );
    });
  });

  group('recomputation', () {
    test(
      'insights follow subscriptions, dismissals and evidence changes',
      () async {
        final c = (await app()).container;
        final keepAlive = c.listen(insightFeedProvider, (_, _) {});
        addTearDown(keepAlive.close);
        await c.read(subscriptionsProvider.notifier).add(_netflix());
        expect(
          c.read(generatedInsightsProvider).map((i) => i.kind),
          isNot(contains(InsightKind.overlappingServices)),
        );

        await c.read(subscriptionsProvider.notifier).add(_disney());
        final overlap = _overlap(c);
        expect(c.read(insightFeedProvider).visible, contains(overlap));

        await _state(c).dismiss(overlap);
        expect(c.read(insightFeedProvider).visible, isNot(contains(overlap)));
        expect(c.read(insightFeedProvider).dismissed, contains(overlap));

        // New evidence: the same insight id comes back, and housekeeping drops
        // the obsolete dismissal.
        await c.read(subscriptionsProvider.notifier).update(_netflix(1799));
        final changed = _overlap(c);
        expect(changed.id, overlap.id);
        expect(changed.fingerprint, isNot(overlap.fingerprint));
        expect(
          c.read(insightFeedProvider).visible.map((i) => i.id),
          contains(overlap.id),
        );
        await _settle();
        expect(c.read(insightStateControllerProvider).dismissals, isEmpty);
      },
    );

    test('a display-currency change is new evidence', () async {
      final c = (await app()).container;
      await c.read(subscriptionsProvider.notifier).add(_netflix());
      await c.read(subscriptionsProvider.notifier).add(_disney());
      final before = _overlap(c);
      await c.read(preferredCurrencyProvider.notifier).select('EUR');
      final after = _overlap(c);
      expect(after.id, before.id);
      expect(after.fingerprint, isNot(before.fingerprint));
    });

    test('review marks produce reminders and are dropped with their '
        'subscription', () async {
      final c = (await app()).container;
      final keepAlive = c.listen(insightFeedProvider, (_, _) {});
      addTearDown(keepAlive.close);
      final notifier = c.read(subscriptionsProvider.notifier);
      await notifier.add(
        fx.sub('soon', 1000, name: 'Soon', anchor: DateTime(2025, 12, 1)),
      );
      await notifier.add(
        fx.sub('big', 10000, name: 'Big', anchor: DateTime(2026, 1, 20)),
      );
      expect(
        c.read(generatedInsightsProvider).map((i) => i.kind),
        isNot(contains(InsightKind.reviewReminder)),
      );

      await _state(c).markForReview('soon');
      final reminder = c
          .read(generatedInsightsProvider)
          .singleWhere((i) => i.kind == InsightKind.reviewReminder);
      expect(reminder.subscriptionIds, ['soon']);

      await notifier.delete('soon');
      await _settle();
      expect(c.read(reviewedSubscriptionIdsProvider), isEmpty);
    });

    test('marking an unknown subscription is ignored', () async {
      final c = (await app()).container;
      await _state(c).markForReview('does-not-exist');
      expect(c.read(reviewedSubscriptionIdsProvider), isEmpty);
    });

    test('invalid budgets are refused and nothing is stored', () async {
      final c = (await app()).container;
      expect(
        await _state(c).setBudget(const Money(0, 'USD')),
        BudgetError.notPositive,
      );
      expect(c.read(subscriptionBudgetProvider), isNull);
      await _state(c).setBudget(const Money(5000, 'USD'));
      await _state(c).removeBudget();
      expect(c.read(subscriptionBudgetProvider), isNull);
    });
  });

  group('A3: budget status and the visible limit', () {
    test(
      'budget status follows spending, budget and display currency',
      () async {
        final c = (await app()).container;
        expect(c.read(budgetStatusProvider).level, BudgetLevel.none);
        await c.read(subscriptionsProvider.notifier).add(fx.sub('a', 9500));
        await _state(c).setBudget(const Money(10000, 'USD'));
        expect(c.read(budgetStatusProvider).level, BudgetLevel.nearLimit);
        expect(
          c.read(generatedInsightsProvider).map((i) => i.kind),
          contains(InsightKind.budgetNearLimit),
        );

        await c.read(preferredCurrencyProvider.notifier).select('EUR');
        final status = c.read(budgetStatusProvider);
        expect(status.budget!.amount, const Money(10000, 'USD'));
        expect(status.budgetInDisplay!.currencyCode, 'EUR');
        expect(
          c.read(subscriptionBudgetProvider)!.amount,
          const Money(10000, 'USD'),
        );

        await _state(c).removeBudget();
        expect(c.read(budgetStatusProvider).level, BudgetLevel.none);
        expect(
          c.read(generatedInsightsProvider).map((i) => i.kind),
          isNot(contains(InsightKind.budgetNearLimit)),
        );
      },
    );

    test(
      'dismissed insights free their visible slots and are remembered',
      () async {
        final c = (await app()).container;
        final keepAlive = c.listen(insightFeedProvider, (_, _) {});
        addTearDown(keepAlive.close);
        final notifier = c.read(subscriptionsProvider.notifier);
        for (var i = 0; i < 25; i++) {
          await notifier.add(
            fx.sub(
              'p${i.toString().padLeft(2, '0')}',
              1000 + i,
              priceHistory: [
                PriceRevision(
                  until: DateTime(2026, 11, 10),
                  priceMinor: 900,
                  currencyCode: 'USD',
                  billingCycle: BillingCycle.monthly,
                ),
              ],
            ),
          );
        }
        final eligible = c.read(generatedInsightsProvider);
        expect(eligible.length, greaterThan(InsightFeed.maxVisible));
        for (final insight in eligible.take(3)) {
          await _state(c).dismiss(insight);
        }
        await _state(c).dismiss(eligible.last);
        await _settle();

        final feed = c.read(insightFeedProvider);
        expect(feed.visible, hasLength(InsightFeed.maxVisible));
        expect(feed.dismissed, hasLength(4));
        expect(
          c.read(insightStateControllerProvider).dismissals.keys,
          containsAll([eligible.last.id, eligible.first.id]),
          reason: 'housekeeping sees every eligible insight',
        );
      },
    );

    test('a sample-mode budget never becomes the real budget', () async {
      final c = (await app()).container;
      await c.read(dataModeProvider.notifier).set(DataMode.sample);
      await _state(c).setBudget(const Money(5000, 'USD'));
      expect(c.read(budgetStatusProvider).hasBudget, isTrue);

      await c.read(dataModeProvider.notifier).set(DataMode.personal);
      expect(c.read(budgetStatusProvider).hasBudget, isFalse);
      expect(
        c.read(activeLocalStoreProvider)!.insightState.state.budget,
        isNull,
      );
    });
  });
}
