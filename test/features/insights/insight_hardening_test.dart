import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/insights/data/insight_state_repository.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_state.dart';
import 'package:billfern/features/insights/presentation/providers/insight_providers.dart';
import 'package:billfern/features/insights/presentation/screens/budget_editor_screen.dart';
import 'package:billfern/features/insights/presentation/screens/insight_detail_screen.dart';
import 'package:billfern/features/insights/presentation/screens/insights_screen.dart';
import 'package:billfern/features/insights/presentation/widgets/insight_tile.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/widgets/buttons/primary_button.dart';
import 'package:billfern/shared/widgets/subscription_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import 'insight_fixtures.dart' as fx;

/// Phase 6A A6 regressions: the recommendation rows' key figure, related
/// subscription logos on the detail screen, and non-blocking storage
/// failures (specification sections 12 and 14).

// Renewals three weeks away, so the overlap is the only (and top) insight:
// no high-cost renewal within 14 days, no cluster.
final DateTime _anchor = DateTime(2026, 12, 15);

final Subscription _netflix = fx.sub(
  'netflix',
  1549,
  name: 'Netflix',
  catalogId: 'netflix',
  category: SubscriptionCategory.entertainment,
  anchor: _anchor,
);
final Subscription _disney = fx.sub(
  'disney',
  999,
  name: 'Disney+',
  catalogId: 'disney-plus',
  category: SubscriptionCategory.entertainment,
  anchor: _anchor,
);

const String _saveFailed = "Couldn't save that change. Try again.";

/// Insight state storage that can't write (a full disk, a closed file).
class _FailingInsightState implements InsightStateRepository {
  @override
  InsightState get state => InsightState.empty;

  Future<void> _fail() async => throw StateError('storage unavailable');

  @override
  Future<void> saveBudget(SubscriptionBudget budget) => _fail();

  @override
  Future<void> removeBudget() => _fail();

  @override
  Future<void> markForReview(String subscriptionId, DateTime now) => _fail();

  @override
  Future<void> clearReview(String subscriptionId) => _fail();

  @override
  Future<void> dismiss(Insight insight, DateTime now) => _fail();

  @override
  Future<void> restore(String insightId) => _fail();

  @override
  Future<void> reconcile(
    List<Insight> generated,
    DateTime today, {
    required Set<String> currentSubscriptionIds,
  }) => _fail();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

Future<void> _go(WidgetTester tester, String location) async {
  _container(tester).read(appRouterProvider).go(location);
  await tester.pumpAndSettle();
}

Future<void> _scrollIn(WidgetTester tester, Type screen, Finder finder) async {
  final list = find
      .descendant(of: find.byType(screen), matching: find.byType(Scrollable))
      .first;
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    await tester.drag(list, const Offset(0, -300));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<String> _openTopInsight(WidgetTester tester) async {
  final top = _container(tester).read(insightFeedProvider).visible.first;
  expect(top.kind, InsightKind.overlappingServices);
  final id = top.id;
  await _go(tester, AppRoutes.insightDetails(id));
  expect(find.byType(InsightDetailScreen), findsOneWidget);
  return id;
}

void main() {
  testWidgets('recommendation rows show the key figure from the evidence', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpBillfern(tester, seed: [_netflix, _disney]);
    await _go(tester, AppRoutes.insights);
    final tile = find.byType(InsightTile).first;
    expect(
      find.descendant(of: tile, matching: find.text('Potential savings')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.text('\$119.88 a year')),
      findsOneWidget,
    );
    // Screen readers hear the figure too.
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^2 video streaming services\. Worth reviewing\. '
          r'Potential savings: \$119\.88 a year\. ',
        ),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('related subscriptions show their logo and original price', (
    tester,
  ) async {
    await pumpBillfern(tester, seed: [_netflix, _disney]);
    await _openTopInsight(tester);
    await _scrollIn(
      tester,
      InsightDetailScreen,
      find.text('Related subscriptions'),
    );
    await _scrollIn(tester, InsightDetailScreen, find.text('Disney+'));
    final logos = find.descendant(
      of: find.byType(InsightDetailScreen),
      matching: find.byType(UserSubscriptionLogo),
    );
    expect(logos, findsNWidgets(2));
    expect(find.text('\$9.99/mo'), findsOneWidget);
  });

  group('storage failures never block the screens', () {
    testWidgets('a failed budget save keeps the editor open with an error', (
      tester,
    ) async {
      await pumpBillfern(
        tester,
        seed: [_netflix],
        overrides: [
          insightStateRepositoryProvider.overrideWithValue(
            _FailingInsightState(),
          ),
        ],
      );
      await _go(tester, AppRoutes.insights);
      // Housekeeping failed in the background; insights still render.
      expect(find.byType(InsightsScreen), findsOneWidget);

      await _go(tester, AppRoutes.budgetEditor);
      expect(find.byType(BudgetEditorScreen), findsOneWidget);
      await enterField(tester, 'Monthly budget', '50');
      await tapVisible(tester, find.text('Save budget'));

      expect(find.byType(BudgetEditorScreen), findsOneWidget);
      expect(find.text(_saveFailed), findsOneWidget);
      expect(_container(tester).read(subscriptionBudgetProvider), isNull);
      // The user can try again: the button is enabled, not stuck loading.
      final save = tester.widget<PrimaryButton>(
        find.widgetWithText(PrimaryButton, 'Save budget'),
      );
      expect(save.isLoading, isFalse);
      expect(save.onPressed, isNotNull);
    });

    testWidgets('a failed dismissal shows a message and keeps the insight', (
      tester,
    ) async {
      await pumpBillfern(
        tester,
        seed: [_netflix, _disney],
        overrides: [
          insightStateRepositoryProvider.overrideWithValue(
            _FailingInsightState(),
          ),
        ],
      );
      final id = await _openTopInsight(tester);
      await _scrollIn(
        tester,
        InsightDetailScreen,
        find.text('Dismiss insight'),
      );
      await tapVisible(tester, find.text('Dismiss insight'));

      expect(find.text(_saveFailed), findsOneWidget);
      expect(find.text('Dismiss insight'), findsOneWidget);
      expect(
        _container(tester).read(insightFeedProvider).visible.map((i) => i.id),
        contains(id),
      );
    });
  });
}
