// A1.3: storage failures and missing records never leave a screen stuck or
// claim success.
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/subscriptions/presentation/screens/subscription_details_screen.dart';
import 'package:billfern/features/subscriptions/presentation/screens/subscription_form_screen.dart';
import 'package:billfern/features/subscriptions/presentation/screens/subscriptions_screen.dart';
import 'package:billfern/shared/data/subscription_repository.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';

/// Writes fail while [failing] is true; reads keep working.
class _FailingRepository extends InMemorySubscriptionRepository {
  _FailingRepository(super.seed);

  bool failing = true;

  @override
  Future<void> save(Subscription subscription) async {
    if (failing) throw StateError('disk full');
    await super.save(subscription);
  }

  @override
  Future<void> delete(String id) async {
    if (failing) throw StateError('disk full');
    await super.delete(id);
  }
}

final _netflix = Subscription(
  id: 'netflix-1',
  name: 'Netflix',
  plan: 'Standard',
  priceMinor: 1549,
  currencyCode: 'USD',
  billingCycle: BillingCycle.monthly,
  category: SubscriptionCategory.entertainment,
  startedOn: DateTime(2026, 3, 10),
  billingAnchor: DateTime(2026, 12, 10),
);

Future<_FailingRepository> _pump(WidgetTester tester, String location) async {
  final repository = _FailingRepository([_netflix]);
  await pumpBillfern(
    tester,
    overrides: [
      personalSubscriptionRepositoryProvider.overrideWithValue(repository),
    ],
  );
  ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
      .read(appRouterProvider)
      .go(location);
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  testWidgets('a failed save keeps the form, its input and the button', (
    tester,
  ) async {
    final repository = await _pump(
      tester,
      AppRoutes.editSubscription('netflix-1'),
    );
    await enterField(tester, 'Amount', '17.99');
    await tapVisible(tester, find.text('Save changes'));

    expect(find.byType(SubscriptionFormScreen), findsOneWidget);
    expect(find.text(SubscriptionDraftCopy.saveFailed), findsOneWidget);
    expect(find.text('Changes saved.'), findsNothing);
    expect(repository.fetchAll().single.priceMinor, 1549);

    repository.failing = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Save changes'));
    expect(repository.fetchAll().single.priceMinor, 1799);
    expect(find.text('Changes saved.'), findsOneWidget);
  });

  testWidgets('a failed pause or delete says so and changes nothing', (
    tester,
  ) async {
    final repository = await _pump(
      tester,
      AppRoutes.subscriptionDetails('netflix-1'),
    );
    await tapVisible(tester, find.text('Pause subscription'));
    expect(find.text(DetailsCopy.changeFailed), findsOneWidget);
    expect(repository.fetchAll().single.isActive, isTrue);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Delete subscription'));
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Delete subscription'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(DetailsCopy.changeFailed), findsOneWidget);
    expect(find.text('Netflix moved to Ended.'), findsNothing);
    expect(repository.fetchAll().single.id, 'netflix-1');
    expect(find.byType(SubscriptionDetailsScreen), findsOneWidget);
  });

  testWidgets('a missing subscription offers a way back', (tester) async {
    await _pump(tester, AppRoutes.subscriptionDetails('gone'));
    expect(find.text('Subscription not found'), findsOneWidget);
    await tapVisible(tester, find.text('Back to subscriptions'));
    expect(find.byType(SubscriptionsScreen), findsOneWidget);
  });
}
