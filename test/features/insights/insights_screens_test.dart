import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_destination.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/core/theme/theme.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/analytics/presentation/screens/analytics_screen.dart';
import 'package:billfern/features/insights/presentation/providers/insight_providers.dart';
import 'package:billfern/features/insights/presentation/screens/budget_editor_screen.dart';
import 'package:billfern/features/insights/presentation/screens/insight_detail_screen.dart';
import 'package:billfern/features/insights/presentation/screens/insights_screen.dart';
import 'package:billfern/features/insights/presentation/widgets/budget_overview_card.dart';
import 'package:billfern/features/insights/presentation/widgets/savings_scenario_sheet.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/catalog_providers.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:billfern/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';
import 'insight_fixtures.dart' as fx;

const double _dpr = 3;

final Subscription _netflix = fx.sub(
  'netflix',
  1549,
  name: 'Netflix',
  catalogId: 'netflix',
  category: SubscriptionCategory.entertainment,
);
final Subscription _disney = fx.sub(
  'disney',
  999,
  name: 'Disney+',
  catalogId: 'disney-plus',
  category: SubscriptionCategory.entertainment,
);
final Subscription _stream = fx.sub(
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
);

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

Future<void> _go(WidgetTester tester, String location) async {
  _container(tester).read(appRouterProvider).go(location);
  await tester.pumpAndSettle();
}

Future<void> _openInsights(
  WidgetTester tester, {
  List<Subscription> seed = const [],
  DataMode mode = DataMode.personal,
  Size size = const Size(393, 1400),
  double textScale = 1,
}) async {
  await pumpBillfern(
    tester,
    seed: seed,
    mode: mode,
    size: size,
    textScale: textScale,
  );
  await _go(tester, AppRoutes.insights);
  expect(find.byType(InsightsScreen), findsOneWidget);
}

/// Scrolls the list of the screen of type [screen] until [finder] exists.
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

Future<void> _tapIn(WidgetTester tester, Type screen, Finder finder) async {
  if (finder.evaluate().isEmpty) await _scrollIn(tester, screen, finder);
  await tapVisible(tester, finder);
}

Future<void> _scrollToEnd(WidgetTester tester, Type screen) async {
  final list = find
      .descendant(of: find.byType(screen), matching: find.byType(Scrollable))
      .first;
  for (var i = 0; i < 25; i++) {
    await tester.drag(list, const Offset(0, -500));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _scrollToStart(WidgetTester tester, Type screen) async {
  final list = find
      .descendant(of: find.byType(screen), matching: find.byType(Scrollable))
      .first;
  for (var i = 0; i < 25; i++) {
    await tester.drag(list, const Offset(0, 500));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _editBudget(WidgetTester tester, String amount) async {
  final open = find.text('Edit budget').evaluate().isNotEmpty
      ? find.text('Edit budget')
      : find.text('Set a monthly budget');
  await _tapIn(tester, InsightsScreen, open);
  expect(find.byType(BudgetEditorScreen), findsOneWidget);
  await enterField(tester, 'Monthly budget', amount);
  await tapVisible(tester, find.text('Save budget'));
}

void main() {
  group('overview', () {
    testWidgets('without subscriptions it offers adding or sample data', (
      tester,
    ) async {
      await _openInsights(tester);
      expect(find.text('Your insights'), findsOneWidget);
      expect(find.text('No insights yet'), findsOneWidget);
      expect(find.text('Explore sample data'), findsOneWidget);
    });

    testWidgets('shows the featured scenario, priorities and the budget', (
      tester,
    ) async {
      await _openInsights(tester, seed: [_netflix, _disney]);
      expect(find.text('Potential savings · hypothetical'), findsOneWidget);
      // Cancelling Disney+ (the overlap's assumption): 999 × 12.
      expect(find.text('\$119.88'), findsOneWidget);
      expect(find.text('Priority recommendations'), findsOneWidget);
      expect(find.text('2 video streaming services'), findsOneWidget);
      await _scrollIn(tester, InsightsScreen, find.text('No budget set'));
      expect(find.text('No budget set'), findsOneWidget);
      expect(find.text('Set a monthly budget'), findsOneWidget);
    });

    testWidgets('Analytics links to the insights', (tester) async {
      await pumpBillfern(tester, seed: [_netflix, _disney]);
      await openTab(tester, AppDestination.analytics);
      final link = find.text('See all insights');
      final list = find
          .descendant(
            of: find.byType(AnalyticsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      for (var i = 0; i < 40 && link.evaluate().isEmpty; i++) {
        // Drag from the left gutter so the chart never takes the gesture.
        await tester.dragFrom(
          tester.getTopLeft(list) +
              const Offset(AppSpacing.xs, AppSpacing.huge),
          const Offset(0, -300),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tapVisible(tester, link);
      expect(find.byType(InsightsScreen), findsOneWidget);
    });
  });

  group('details, dismissal and review', () {
    testWidgets('details explain the evidence without usage claims', (
      tester,
    ) async {
      await _openInsights(tester, seed: [_netflix, _disney]);
      await _tapIn(
        tester,
        InsightsScreen,
        find.text('2 video streaming services'),
      );
      expect(find.byType(InsightDetailScreen), findsOneWidget);
      expect(find.text('Evidence'), findsOneWidget);
      expect(find.text('Kept in this estimate'), findsOneWidget);
      expect(
        find.textContaining("can't see how you use these services"),
        findsOneWidget,
      );
      expect(find.textContaining('unused'), findsNothing);
      expect(find.text('Explore scenario'), findsOneWidget);
      // Nothing was converted, so no exchange-rate note.
      expect(
        find.descendant(
          of: find.byType(InsightDetailScreen),
          matching: find.textContaining('exchange rates'),
        ),
        findsNothing,
      );
    });

    testWidgets('dismissing hides an insight until it is restored', (
      tester,
    ) async {
      await _openInsights(tester, seed: [_netflix, _disney]);
      await _tapIn(
        tester,
        InsightsScreen,
        find.text('2 video streaming services'),
      );
      await _tapIn(tester, InsightDetailScreen, find.text('Dismiss insight'));
      expect(find.textContaining('You dismissed this insight'), findsOneWidget);
      expect(find.text('Restore insight'), findsOneWidget);

      await _scrollToStart(tester, InsightDetailScreen);
      await tapBack(tester);
      expect(find.text('2 video streaming services'), findsNothing);
      await _tapIn(tester, InsightsScreen, find.text('Show dismissed (1)'));
      expect(find.text('2 video streaming services'), findsOneWidget);

      await _tapIn(
        tester,
        InsightsScreen,
        find.text('2 video streaming services'),
      );
      await _tapIn(tester, InsightDetailScreen, find.text('Restore insight'));
      expect(find.text('Dismiss insight'), findsOneWidget);
    });

    testWidgets('a single-subscription insight can be marked for review', (
      tester,
    ) async {
      await _openInsights(tester, seed: [_stream]);
      await _tapIn(tester, InsightsScreen, find.text('Stream price went up'));
      await _tapIn(tester, InsightDetailScreen, find.text('Mark for review'));
      expect(find.text('Clear review mark'), findsOneWidget);
      expect(_container(tester).read(reviewedSubscriptionIdsProvider), {
        'stream',
      });
    });

    testWidgets('an unknown insight id says it is no longer current', (
      tester,
    ) async {
      await pumpBillfern(tester, seed: [_netflix]);
      await _go(
        tester,
        AppRoutes.insightDetails('priceChange:gone:2026-01-01'),
      );
      expect(find.text('This insight is no longer current'), findsOneWidget);
    });
  });

  group('budget editor', () {
    testWidgets('creating, validating, editing and removing a budget', (
      tester,
    ) async {
      await _openInsights(tester, seed: [_netflix, _disney]);

      await _editBudget(tester, '0');
      expect(find.byType(BudgetEditorScreen), findsOneWidget);
      expect(find.text('Amount must be greater than zero'), findsOneWidget);
      await enterField(tester, 'Monthly budget', 'abc');
      await tapVisible(tester, find.text('Save budget'));
      expect(find.text('Use digits only, e.g. 12.99'), findsOneWidget);

      // 2548 of 3000: within budget.
      await enterField(tester, 'Monthly budget', '30');
      await tapVisible(tester, find.text('Save budget'));
      expect(find.byType(BudgetEditorScreen), findsNothing);
      await _scrollIn(tester, InsightsScreen, find.text('Within budget'));
      expect(find.text('\$30.00'), findsOneWidget);
      expect(find.text('84.9% used · \$4.52 left this month'), findsOneWidget);

      await _editBudget(tester, '27'); // 94.4%
      await _scrollIn(tester, InsightsScreen, find.text('Close to the limit'));
      expect(find.text('Close to the limit'), findsOneWidget);

      await _editBudget(tester, '25.48'); // exactly
      await _scrollIn(tester, InsightsScreen, find.text('At the limit'));
      expect(find.text('100% used · the full budget'), findsOneWidget);

      await _editBudget(tester, '25'); // over by 0.48
      await _scrollIn(tester, InsightsScreen, find.text('Over budget'));
      expect(find.text('101.9% used · \$0.48 over'), findsOneWidget);

      await _tapIn(tester, InsightsScreen, find.text('Edit budget'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '25.00',
      );
      await tapVisible(tester, find.text('Remove budget'));
      await tester.tap(find.text('Remove budget').last);
      await tester.pumpAndSettle();
      expect(find.byType(BudgetEditorScreen), findsNothing);
      await _scrollIn(tester, InsightsScreen, find.text('No budget set'));
      expect(find.text('No budget set'), findsOneWidget);
    });

    testWidgets('the budget keeps its currency when the display currency '
        'changes', (tester) async {
      await _openInsights(tester, seed: [_netflix, _disney]);
      await _editBudget(tester, '30');
      await _container(tester)
          .read(preferredCurrencyProvider.notifier)
          .select('EUR');
      await tester.pumpAndSettle();
      await _scrollIn(tester, InsightsScreen, find.text('\$30.00 (≈ €27.60)'));
      expect(find.text('\$30.00 (≈ €27.60)'), findsOneWidget);
    });

    testWidgets('a missing exchange rate shows the comparison is unavailable', (
      tester,
    ) async {
      await _openInsights(
        tester,
        seed: [
          _netflix,
          fx.sub('yen', 1000, name: 'Yen', currency: 'JPY'),
        ],
      );
      await _editBudget(tester, '30');
      await _scrollIn(
        tester,
        InsightsScreen,
        find.text('Comparison unavailable'),
      );
      expect(find.text('Comparison unavailable'), findsOneWidget);
      expect(find.textContaining('Percentages and remaining'), findsOneWidget);
    });
  });

  group('exchange rates are disclosed', () {
    Finder inBudgetCard(Finder finder) =>
        find.descendant(of: find.byType(BudgetOverviewCard), matching: finder);

    testWidgets('a converted budget names the rates, in the overview '
        'and the editor', (tester) async {
      await _openInsights(tester, seed: [_netflix, _disney]);
      await _editBudget(tester, '30');
      await _scrollIn(tester, InsightsScreen, find.text('Within budget'));
      // Same currency: nothing converted, no note.
      expect(inBudgetCard(find.textContaining('Test rates')), findsNothing);

      await _container(tester)
          .read(preferredCurrencyProvider.notifier)
          .select('EUR');
      await tester.pumpAndSettle();
      await _scrollIn(tester, InsightsScreen, find.text('\$30.00 (≈ €27.60)'));
      expect(
        inBudgetCard(find.text('Estimate · Test rates, Nov 24, 2026')),
        findsOneWidget,
      );

      await _tapIn(tester, InsightsScreen, find.text('Edit budget'));
      expect(find.byType(BudgetEditorScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BudgetEditorScreen),
          matching: inBudgetCard(
            find.text('Estimate · Test rates, Nov 24, 2026'),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('converted evidence on the detail screen names the '
        'rates', (tester) async {
      await _openInsights(
        tester,
        seed: [
          _netflix,
          fx.sub(
            'disney',
            899,
            name: 'Disney+',
            currency: 'EUR',
            catalogId: 'disney-plus',
            category: SubscriptionCategory.entertainment,
          ),
        ],
      );
      await _tapIn(
        tester,
        InsightsScreen,
        find.text('2 video streaming services'),
      );
      expect(find.byType(InsightDetailScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(InsightDetailScreen),
          matching: find.text('Estimate · Test rates, Nov 24, 2026'),
        ),
        findsOneWidget,
      );
    });
  });

  group('savings scenario sheet', () {
    testWidgets('pre-selects the overlap and compares choices', (tester) async {
      await _openInsights(tester, seed: [_netflix, _disney]);
      await tapVisible(tester, find.text('Explore scenarios'));
      expect(find.text('Savings scenario'), findsOneWidget);
      expect(find.textContaining('Hypothetical: nothing is'), findsOneWidget);
      expect(find.text('\$119.88'), findsWidgets);

      final netflixCard = find.widgetWithText(AppCard, 'Netflix').last;
      await tapVisible(
        tester,
        find.descendant(of: netflixCard, matching: find.text('Pause')),
      );
      expect(find.text('Pause for 1 month'), findsOneWidget);
      await tapVisible(tester, find.bySemanticsLabel('Longer pause'));
      await tapVisible(tester, find.bySemanticsLabel('Longer pause'));
      expect(find.text('Pause for 3 months'), findsOneWidget);
      // Cancelling Disney+ and pausing Netflix for three months: 999 × 12 +
      // 1549 × 3 a year, and the same 15 payments avoided as cash.
      expect(
        find.bySemanticsLabel('Annualized potential savings: \$166.35'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Scheduled payments avoided (cash, not recurring): \$166.35',
        ),
        findsOneWidget,
      );
      // Nothing was changed.
      expect(_container(tester).read(subscriptionsProvider), [
        _netflix,
        _disney,
      ]);
    });

    testWidgets('warns about prepaid periods and missing rates', (
      tester,
    ) async {
      await _openInsights(
        tester,
        seed: [
          fx.sub(
            'pro',
            12000,
            name: 'Pro',
            cycle: BillingCycle.yearly,
            anchor: DateTime(2026, 3, 1),
          ),
          fx.sub('yen', 1000, name: 'Yen', currency: 'JPY'),
        ],
      );
      await tapVisible(tester, find.text('Explore scenarios'));
      for (final name in ['Pro', 'Yen']) {
        await tapVisible(
          tester,
          find.descendant(
            of: find.widgetWithText(AppCard, name).last,
            matching: find.text('Cancel'),
          ),
        );
      }
      expect(find.textContaining('may already be paid'), findsOneWidget);
      expect(find.textContaining('no exchange rate for JPY'), findsWidgets);
      expect(find.text('Not shown (missing exchange rates)'), findsOneWidget);
      expect(find.text('First avoidable payment: Mar 1.'), findsOneWidget);
    });
  });

  group('sample mode', () {
    testWidgets('is labelled and never changes the real budget', (
      tester,
    ) async {
      await _openInsights(tester, mode: DataMode.sample);
      expect(find.text('Sample data · changes are not saved'), findsOneWidget);
      await _editBudget(tester, '100');
      final container = _container(tester);
      expect(container.read(subscriptionBudgetProvider), isNotNull);
      await container.read(dataModeProvider.notifier).set(DataMode.personal);
      await tester.pumpAndSettle();
      expect(container.read(subscriptionBudgetProvider), isNull);
    });
  });

  group('layout and accessibility', () {
    testWidgets('small screens and large text do not overflow', (tester) async {
      await _openInsights(
        tester,
        seed: [_netflix, _disney, _stream],
        size: const Size(375, 667),
        textScale: 1.35,
      );
      await _scrollToEnd(tester, InsightsScreen);
      expect(tester.takeException(), isNull);

      await _go(tester, AppRoutes.budgetEditor);
      expect(tester.takeException(), isNull);
      await _go(tester, AppRoutes.insights);
      await _scrollToStart(tester, InsightsScreen);
      await _tapIn(tester, InsightsScreen, find.text('Explore scenarios'));
      await _scrollToEnd(tester, SavingsScenarioSheet);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tap targets are large enough and labelled', (tester) async {
      final handle = tester.ensureSemantics();
      await _openInsights(tester, seed: [_netflix, _disney]);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('a dark system setting keeps the light design', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _openInsights(tester, seed: [_netflix, _disney]);
      expect(tester.takeException(), isNull);
      expect(
        Theme.of(tester.element(find.byType(InsightsScreen))).brightness,
        Brightness.light,
      );
    });
  });

  group('identity changes while screens are open', () {
    Future<ProviderContainer> pumpWithAccounts(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(393, 1400) * _dpr
        ..devicePixelRatio = _dpr
        ..padding = const FakeViewPadding(top: 59 * _dpr, bottom: 34 * _dpr)
        ..viewPadding = const FakeViewPadding(
          top: 59 * _dpr,
          bottom: 34 * _dpr,
        );
      addTearDown(tester.view.reset);
      final opener = memoryOpener(clock: () => fixedNow);
      final guest = (await tester.runAsync(() async {
        final store = await opener.open(LocalIdentity.guest);
        await store.subscriptions.save(_netflix);
        await store.subscriptions.save(_disney);
        return store;
      }))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...baseTestOverrides,
            ...preferenceOverrides(),
            authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
            syncRemoteProvider.overrideWithValue(FakeSyncRemote(FakeCloud())),
            localStoreOpenerProvider.overrideWithValue(opener),
            initialLocalStoreProvider.overrideWithValue(guest),
            syncDebounceProvider.overrideWithValue(Duration.zero),
          ],
          child: const BillfernApp(),
        ),
      );
      final container = _container(tester);
      await tester.runAsync(
        () => container.read(subscriptionCatalogProvider.future),
      );
      await tester.pumpAndSettle();
      return container;
    }

    /// Runs [action] in the test zone, as a tap would, letting real I/O
    /// and fake timers progress until it completes. Awaiting it inside
    /// `runAsync` would wait on fake-zone work that never advances.
    Future<void> drive(WidgetTester tester, Future<void> action) async {
      var done = false;
      action.whenComplete(() => done = true).ignore();
      for (var i = 0; i < 20 && !done; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
      }
      expect(done, isTrue, reason: 'the auth action never completed');
      await action;
    }

    Future<void> signInAlex(WidgetTester tester, ProviderContainer c) async {
      final auth = c.read(authControllerProvider.notifier);
      await drive(
        tester,
        auth.requestCode('alex@example.test', createAccount: false),
      );
      await drive(tester, auth.verifyCode('alex@example.test', '123456'));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('an open budget editor never saves into another identity', (
      tester,
    ) async {
      final c = await pumpWithAccounts(tester);
      await _go(tester, AppRoutes.insights);
      await _editBudget(tester, '30');
      await _tapIn(tester, InsightsScreen, find.text('Edit budget'));
      await enterField(tester, 'Monthly budget', '45');

      await signInAlex(tester, c);
      expect(find.textContaining("can't be saved"), findsOneWidget);
      await tapVisible(tester, find.text('Save budget'));
      expect(c.read(subscriptionBudgetProvider), isNull, reason: 'Alex');
      expect(c.read(activeLocalStoreProvider)!.identity.isGuest, isFalse);
    });

    testWidgets('an open detail screen never shows the previous identity', (
      tester,
    ) async {
      final c = await pumpWithAccounts(tester);
      await _go(tester, AppRoutes.insights);
      await _tapIn(
        tester,
        InsightsScreen,
        find.text('2 video streaming services'),
      );
      expect(find.text('Kept in this estimate'), findsOneWidget);

      await signInAlex(tester, c);
      expect(find.text('This insight is no longer current'), findsOneWidget);
      expect(find.text('Kept in this estimate'), findsNothing);
    });
  });
}
