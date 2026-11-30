import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/insights/data/insight_state_repository.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_evidence.dart';
import 'package:billfern/features/insights/domain/insight_state.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast.dart';

import '../../helpers/fake_cloud.dart';
import 'insight_fixtures.dart' as fx;

const String _alexId = '0a000000-0000-4000-8000-00000000000a';

final Insight _insight = Insight(
  id: 'termsChange:s:2026-11-01',
  kind: InsightKind.termsChange,
  priority: InsightPriority.informational,
  evidence: TermsChangeEvidence(
    subscription: fx.sub('s', 1000),
    effectiveOn: DateTime(2026, 11, 1),
    previousPrice: const Money(900, 'USD'),
    previousCycle: BillingCycle.monthly,
    reason: TermsChangeReason.billingCycle,
  ),
  subscriptionIds: const ['s'],
  fingerprint: 'abc',
  validUntil: DateTime(2026, 12, 31),
);

void main() {
  final now = DateTime(2026, 11, 24, 9);

  test('budget, review marks and dismissals survive reopening', () async {
    final opener = memoryOpener();
    var store = await opener.open(LocalIdentity.guest);
    await store.insightState.saveBudget(
      SubscriptionBudget(amount: const Money(5000, 'USD'), updatedAt: now),
    );
    await store.insightState.markForReview('s', now);
    await store.insightState.dismiss(_insight, now);
    await store.close();

    store = await opener.open(LocalIdentity.guest);
    final state = store.insightState.state;
    expect(state.budget!.amount, const Money(5000, 'USD'));
    expect(state.reviews.keys, ['s']);
    final dismissal = state.dismissals[_insight.id]!;
    expect(dismissal.fingerprint, 'abc');
    expect(dismissal.priority, InsightPriority.informational);
    expect(dismissal.lastSeenOn, DateTime(2026, 11, 24));
    expect(dismissal.validUntil, DateTime(2026, 12, 31));
    await store.close();
  });

  test('removing and restoring are persisted too', () async {
    final opener = memoryOpener();
    var store = await opener.open(LocalIdentity.guest);
    final repo = store.insightState;
    await repo.saveBudget(
      SubscriptionBudget(amount: const Money(5000, 'USD'), updatedAt: now),
    );
    await repo.markForReview('s', now);
    await repo.dismiss(_insight, now);
    await repo.removeBudget();
    await repo.clearReview('s');
    await repo.restore(_insight.id);
    await store.close();

    store = await opener.open(LocalIdentity.guest);
    expect(store.insightState.state.budget, isNull);
    expect(store.insightState.state.reviews, isEmpty);
    expect(store.insightState.state.dismissals, isEmpty);
    await store.close();
  });

  test('each identity has its own insight state', () async {
    final opener = memoryOpener();
    final guest = await opener.open(LocalIdentity.guest);
    await guest.insightState.saveBudget(
      SubscriptionBudget(amount: const Money(5000, 'USD'), updatedAt: now),
    );
    final alex = await opener.open(LocalIdentity.account(_alexId));
    expect(alex.insightState.state.budget, isNull);
    await alex.insightState.markForReview('a1', now);
    expect(guest.insightState.state.reviews, isEmpty);
    await guest.close();
    await alex.close();
  });

  test('destroying an identity erases its insight state', () async {
    final opener = memoryOpener();
    final alexIdentity = LocalIdentity.account(_alexId);
    var store = await opener.open(alexIdentity);
    await store.insightState.saveBudget(
      SubscriptionBudget(amount: const Money(5000, 'USD'), updatedAt: now),
    );
    await store.close();
    await opener.destroy(alexIdentity);

    store = await opener.open(alexIdentity);
    expect(store.insightState.state.budget, isNull);
    await store.close();
  });

  test('corrupt records are skipped and left in place', () async {
    final opener = memoryOpener();
    var store = await opener.open(LocalIdentity.guest);
    await SembastInsightStateRepository.dismissalStore.record('broken').put(
      store.database,
      {'insightId': 'broken'},
    );
    await store.insightState.dismiss(_insight, now);
    await store.close();

    store = await opener.open(LocalIdentity.guest);
    expect(store.insightState.state.dismissals.keys, [_insight.id]);
    expect(
      await SembastInsightStateRepository.dismissalStore
          .record('broken')
          .exists(store.database),
      isTrue,
    );
    await store.close();
  });

  test(
    'a closed database refuses writes instead of redirecting them',
    () async {
      final opener = memoryOpener();
      final store = await opener.open(LocalIdentity.guest);
      await store.close();
      await expectLater(
        store.insightState.saveBudget(
          SubscriptionBudget(amount: const Money(5000, 'USD'), updatedAt: now),
        ),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test('housekeeping only trusts the identity\'s own subscriptions', () async {
    final opener = memoryOpener();
    final store = await opener.open(LocalIdentity.guest);
    await store.subscriptions.save(fx.sub('mine', 1000));
    await store.insightState.markForReview('mine', now);
    await store.insightState.markForReview('gone', now);
    // The caller claims nothing exists; the repository checks its own data.
    await store.insightState.reconcile(
      const [],
      now,
      currentSubscriptionIds: const {},
    );
    expect(store.insightState.state.reviews.keys, ['mine']);
    await store.close();
  });
}
