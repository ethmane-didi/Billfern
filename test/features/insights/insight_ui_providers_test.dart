import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/savings_scenario.dart';
import 'package:billfern/features/insights/presentation/providers/insight_providers.dart';
import 'package:billfern/features/insights/presentation/providers/insight_ui_providers.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../account/account_test.dart' show alex, app, signIn;
import 'insight_fixtures.dart' as fx;

void main() {
  test('scenario requests compare by value', () {
    final a = ScenarioRequest(const [
      ScenarioSelection.cancel('x'),
      ScenarioSelection.pause('y', 3),
    ]);
    final b = ScenarioRequest(const [
      ScenarioSelection.cancel('x'),
      ScenarioSelection.pause('y', 3),
    ]);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(ScenarioRequest(const [ScenarioSelection.cancel('x')])));
  });

  test('scenarios start from what the evidence assumes', () {
    final overlap = fx
        .generate([
          fx.sub(
            'netflix',
            1549,
            catalogId: 'netflix',
            category: SubscriptionCategory.entertainment,
          ),
          fx.sub(
            'disney',
            999,
            catalogId: 'disney-plus',
            category: SubscriptionCategory.entertainment,
          ),
        ])
        .firstWhere((i) => i.kind == InsightKind.overlappingServices);
    expect(scenarioSelectionsFor(overlap), const [
      ScenarioSelection.cancel('disney'),
    ]);
    final growthOnly = fx
        .generate([
          fx.sub('a', 1000, startedOn: DateTime(2025, 11, 1)),
          fx.sub('b', 2000, startedOn: DateTime(2026, 8, 15)),
        ])
        .firstWhere((i) => i.kind == InsightKind.spendingGrowth);
    expect(offersScenario(growthOnly), isFalse);
  });

  test('an insight is found by id, dismissed or not, only for the current '
      'identity', () async {
    final c = (await app()).container;
    await c
        .read(subscriptionsProvider.notifier)
        .add(
          fx.sub(
            'stream',
            1599,
            priceHistory: [
              PriceRevision(
                until: DateTime(2026, 11, 10),
                priceMinor: 1299,
                currencyCode: 'USD',
                billingCycle: BillingCycle.monthly,
              ),
            ],
          ),
        );
    final insight = c
        .read(generatedInsightsProvider)
        .firstWhere((i) => i.kind == InsightKind.priceChange);
    expect(
      c.read(insightByIdProvider(insight.id))!.visibility,
      InsightVisibility.visible,
    );
    await c.read(insightStateControllerProvider.notifier).dismiss(insight);
    expect(
      c.read(insightByIdProvider(insight.id))!.visibility,
      InsightVisibility.dismissed,
    );

    await signIn(c, alex);
    expect(c.read(insightByIdProvider(insight.id)), isNull);
    await c.read(authControllerProvider.notifier).signOut();
    expect(c.read(insightByIdProvider(insight.id)), isNotNull);
  });

  test('the featured scenario follows the top savings insight', () async {
    final c = (await app()).container;
    expect(c.read(featuredSavingsProvider), isNull);
    final notifier = c.read(subscriptionsProvider.notifier);
    await notifier.add(
      fx.sub(
        'netflix',
        1549,
        catalogId: 'netflix',
        category: SubscriptionCategory.entertainment,
      ),
    );
    await notifier.add(
      fx.sub(
        'disney',
        999,
        catalogId: 'disney-plus',
        category: SubscriptionCategory.entertainment,
      ),
    );
    final featured = c.read(featuredSavingsProvider)!;
    expect(featured.insight.kind, InsightKind.overlappingServices);
    expect(
      featured.scenario.annualizedSavings.total,
      const Money(11988, 'USD'),
    );
  });

  test('the dashboard preview follows the current identity', () async {
    final c = (await app()).container;
    expect(c.read(insightPreviewProvider).top, isNull);
    final notifier = c.read(subscriptionsProvider.notifier);
    await notifier.add(
      fx.sub(
        'netflix',
        1549,
        catalogId: 'netflix',
        category: SubscriptionCategory.entertainment,
      ),
    );
    await notifier.add(
      fx.sub(
        'disney',
        999,
        catalogId: 'disney-plus',
        category: SubscriptionCategory.entertainment,
      ),
    );
    final guestTop = c.read(insightPreviewProvider).top;
    expect(guestTop, isNotNull);
    expect(guestTop, c.read(insightFeedProvider).visible.first);

    // Another identity never sees the guest's insight.
    await signIn(c, alex);
    expect(c.read(insightPreviewProvider).top, isNull);
    expect(c.read(insightPreviewProvider).visibleCount, 0);

    // Signing out shows the guest's own insight again.
    await c.read(authControllerProvider.notifier).signOut();
    expect(c.read(insightPreviewProvider).top, guestTop);
  });
}
