import 'dart:math' as math;

import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/insights/domain/savings_scenario.dart';
import 'package:billfern/features/insights/presentation/insight_presentation.dart';
import 'package:billfern/features/insights/presentation/providers/insight_ui_providers.dart';
import 'package:billfern/features/insights/presentation/widgets/savings_scenario_sheet.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:billfern/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import 'insight_fixtures.dart' as fx;

/// Regression coverage for the A6 simulator observation: after choosing
/// Cancel on Spotify, the scenario sheet appeared to show Netflix's savings.
/// The sheet must always compute exactly the selected subscriptions,
/// whichever row is tapped, after option changes and after scrolling.
///
/// The fixtures mirror the observed account: two monthly USD subscriptions
/// renewing on Dec 31, in different overlap groups (so nothing is
/// pre-selected).

final DateTime _anchor = DateTime(2026, 12, 31);

final Subscription _netflix = fx.sub(
  'netflix',
  1599,
  name: 'Netflix',
  catalogId: 'netflix',
  category: SubscriptionCategory.entertainment,
  anchor: _anchor,
);
final Subscription _spotify = fx.sub(
  'spotify',
  1099,
  name: 'Spotify',
  catalogId: 'spotify',
  category: SubscriptionCategory.music,
  anchor: _anchor,
);

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

/// Opens the scenario sheet from the Insights overview.
Future<void> _openSheet(
  WidgetTester tester, {
  Size size = const Size(393, 1400),
  String? displayCurrency,
}) async {
  await pumpBillfern(tester, seed: [_netflix, _spotify], size: size);
  if (displayCurrency != null) {
    await _container(tester)
        .read(preferredCurrencyProvider.notifier)
        .select(displayCurrency);
    await tester.pumpAndSettle();
  }
  _container(tester).read(appRouterProvider).go(AppRoutes.insights);
  await tester.pumpAndSettle();
  await tapVisible(tester, find.text('Explore scenarios'));
  expect(find.byType(SavingsScenarioSheet), findsOneWidget);
}

Finder _cards(String name) => find.descendant(
  of: find.byType(SavingsScenarioSheet),
  matching: find.widgetWithText(AppCard, name),
);

/// [name]'s card. Call [_reveal] first: the sheet's list builds lazily.
Finder _card(String name) => _cards(name).last;

/// Scrolls the sheet until [name]'s card is built and centred.
Future<void> _reveal(WidgetTester tester, String name) async {
  final position = _sheetPosition(tester);
  var offset = 0.0;
  position.jumpTo(0);
  await tester.pump();
  while (_cards(name).evaluate().isEmpty && offset < position.maxScrollExtent) {
    offset = math.min(offset + 120, position.maxScrollExtent);
    position.jumpTo(offset);
    await tester.pump();
  }
  await Scrollable.ensureVisible(
    tester.element(_cards(name).last),
    alignment: 0.5,
  );
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String name, String option) async {
  await _reveal(tester, name);
  await tapVisible(
    tester,
    find.descendant(of: _card(name), matching: find.text(option)),
  );
}

/// Expects [option] to be the selected pill on [name]'s card.
Future<void> _expectSelected(
  WidgetTester tester,
  String name,
  String option,
) async {
  await _reveal(tester, name);
  expect(
    tester.getSemantics(
      find.descendant(of: _card(name), matching: find.bySemanticsLabel(option)),
    ),
    isSemantics(isButton: true, isSelected: true),
    reason: '$name: $option should be selected',
  );
}

/// Expects the summary row "[label]: [value]" (at the top of the sheet).
Future<void> _expectSummary(
  WidgetTester tester,
  String label,
  String value,
  Matcher matcher,
) async {
  _sheetPosition(tester).jumpTo(0);
  await tester.pumpAndSettle();
  expect(find.bySemanticsLabel('$label: $value'), matcher);
}

ScrollPosition _sheetPosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SavingsScenarioSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

void main() {
  testWidgets('selecting Spotify alone calculates only Spotify', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _openSheet(tester);
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      '\$0.00',
      findsOneWidget,
    );

    await _choose(tester, 'Spotify', 'Cancel');

    await _expectSelected(tester, 'Spotify', 'Cancel');
    await _expectSelected(tester, 'Netflix', 'Keep');
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      '\$10.99',
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Hypothetical monthly cost',
      '\$15.99',
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Annualized potential savings',
      '\$131.88',
      findsOneWidget,
    );
    // Never Netflix's figures.
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      '\$15.99',
      findsNothing,
    );
    await _expectSummary(
      tester,
      'Annualized potential savings',
      '\$191.88',
      findsNothing,
    );
    // The per-line detail sits on Spotify's card only.
    expect(
      find.descendant(
        of: _card('Spotify'),
        matching: find.text('Annualized potential savings: \$131.88'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _card('Netflix'),
        matching: find.textContaining('Annualized potential savings'),
      ),
      findsNothing,
    );
    // Hypothetical only: nothing changed.
    expect(_container(tester).read(subscriptionsProvider), [
      _netflix,
      _spotify,
    ]);
    handle.dispose();
  });

  testWidgets('selecting Netflix alone calculates only Netflix', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _openSheet(tester);

    await _choose(tester, 'Netflix', 'Cancel');

    await _expectSelected(tester, 'Netflix', 'Cancel');
    await _expectSelected(tester, 'Spotify', 'Keep');
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      '\$15.99',
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Hypothetical monthly cost',
      '\$10.99',
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Annualized potential savings',
      '\$191.88',
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      '\$10.99',
      findsNothing,
    );
    expect(
      find.descendant(
        of: _card('Spotify'),
        matching: find.textContaining('Annualized potential savings'),
      ),
      findsNothing,
    );
    handle.dispose();
  });

  testWidgets('selections stay with their subscription across option changes '
      'and scrolling', (tester) async {
    final handle = tester.ensureSemantics();
    // A small screen, so the sheet's list has to scroll.
    await _openSheet(tester, size: const Size(375, 667));

    await _choose(tester, 'Spotify', 'Cancel');
    await _choose(tester, 'Spotify', 'Pause');
    await _expectSelected(tester, 'Spotify', 'Pause');
    await _expectSelected(tester, 'Netflix', 'Keep');
    // Pausing Spotify for one month: 1099 × 1.
    await _expectSummary(
      tester,
      'Annualized potential savings',
      '\$10.99',
      findsOneWidget,
    );

    await _choose(tester, 'Netflix', 'Cancel');
    await _expectSelected(tester, 'Netflix', 'Cancel');
    await _expectSelected(tester, 'Spotify', 'Pause');
    // 1099 (one month of Spotify) + 1599 × 12 (Netflix).
    await _expectSummary(
      tester,
      'Annualized potential savings',
      '\$202.87',
      findsOneWidget,
    );

    // Scroll to the end and back: nothing moves between rows.
    final position = _sheetPosition(tester);
    expect(position.maxScrollExtent, greaterThan(0));
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    position.jumpTo(0);
    await tester.pumpAndSettle();
    await _expectSelected(tester, 'Netflix', 'Cancel');
    await _expectSelected(tester, 'Spotify', 'Pause');
    await _expectSummary(
      tester,
      'Annualized potential savings',
      '\$202.87',
      findsOneWidget,
    );

    // Back to Keep on Spotify: Netflix alone remains.
    await _choose(tester, 'Spotify', 'Keep');
    await _expectSelected(tester, 'Spotify', 'Keep');
    await _expectSelected(tester, 'Netflix', 'Cancel');
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      '\$15.99',
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Annualized potential savings',
      '\$191.88',
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('with a converted display currency (as observed), Spotify '
      'alone still shows only Spotify', (tester) async {
    final handle = tester.ensureSemantics();
    await _openSheet(tester, displayCurrency: 'EUR');
    final container = _container(tester);
    final spotifyOnly = container.read(
      savingsScenarioProvider(
        ScenarioRequest(const [ScenarioSelection.cancel('spotify')]),
      ),
    );
    final netflixOnly = container.read(
      savingsScenarioProvider(
        ScenarioRequest(const [ScenarioSelection.cancel('netflix')]),
      ),
    );
    expect(spotifyOnly.lines.single.subscription.id, 'spotify');
    expect(
      spotifyOnly.monthlySavings.total,
      container.read(moneyConverterProvider).convert(_spotify.monthlyCost),
    );
    String money(SavingsScenario s, bool annual) => InsightPresentation.money(
      annual ? s.annualizedSavings.total : s.monthlySavings.total,
      estimate: s.isEstimate,
    );

    await _choose(tester, 'Spotify', 'Cancel');

    await _expectSelected(tester, 'Spotify', 'Cancel');
    await _expectSelected(tester, 'Netflix', 'Keep');
    expect(money(spotifyOnly, false), startsWith('≈ €'));
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      money(spotifyOnly, false),
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Annualized potential savings',
      money(spotifyOnly, true),
      findsOneWidget,
    );
    await _expectSummary(
      tester,
      'Monthly recurring savings',
      money(netflixOnly, false),
      findsNothing,
    );
    handle.dispose();
  });
}
