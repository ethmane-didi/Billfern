import 'package:billfern/app.dart';
import 'package:billfern/features/analytics/presentation/screens/analytics_screen.dart';
import 'package:billfern/features/insights/presentation/insight_copy.dart';
import 'package:billfern/features/insights/presentation/providers/insight_providers.dart';
import 'package:billfern/features/insights/presentation/screens/insight_detail_screen.dart';
import 'package:billfern/features/insights/presentation/screens/insights_screen.dart';
import 'package:billfern/features/insights/presentation/widgets/insight_preview_card.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import 'insight_fixtures.dart' as fx;

// Renewals three weeks away, so the overlap is the only insight: no
// high-cost renewal (within 14 days), cluster, growth or largest share.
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

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

Finder get _card => find.byType(InsightPreviewCard);

Finder _inCard(Finder finder) => find.descendant(of: _card, matching: finder);

/// Scrolls the dashboard until the preview card is built and visible.
Future<void> _showCard(WidgetTester tester) async {
  await scrollTo(tester, _card);
  await Scrollable.ensureVisible(tester.element(_card), alignment: 0.5);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the top-ranked insight with its key figure', (
    tester,
  ) async {
    await pumpBillfern(tester, seed: [_netflix, _disney]);
    await _showCard(tester);

    final top = _container(tester).read(insightFeedProvider).visible.first;
    expect(InsightCopy.title(top), '2 video streaming services');
    expect(_inCard(find.text('2 video streaming services')), findsOneWidget);
    expect(_inCard(find.text('Top insight')), findsOneWidget);
    expect(_inCard(find.text('Worth reviewing')), findsOneWidget);
    expect(_inCard(find.text('Potential savings')), findsOneWidget);
    expect(_inCard(find.text('\$119.88 a year')), findsOneWidget);
    expect(_inCard(find.text('See all insights')), findsOneWidget);
    // Personal data in the display currency: no sample tag, no estimate.
    expect(_inCard(find.text('Sample data')), findsNothing);
    expect(_inCard(find.textContaining('exchange rates')), findsNothing);
    // The mock "Smart tip" card is gone.
    expect(find.textContaining('Smart tip'), findsNothing);
  });

  testWidgets('opens the insight, and back leads to Insights then Analytics', (
    tester,
  ) async {
    await pumpBillfern(tester, seed: [_netflix, _disney]);
    await _showCard(tester);
    await tapVisible(tester, _inCard(find.text('2 video streaming services')));

    expect(find.byType(InsightDetailScreen), findsOneWidget);
    expect(find.text('Kept in this estimate'), findsOneWidget);

    await tapBack(tester);
    expect(find.byType(InsightsScreen), findsOneWidget);
    expect(find.byType(InsightDetailScreen), findsNothing);
    await tapBack(tester);
    expect(find.byType(AnalyticsScreen), findsOneWidget);
    expect(find.byType(InsightsScreen), findsNothing);
  });

  testWidgets('"See all insights" opens the Insights overview', (tester) async {
    await pumpBillfern(tester, seed: [_netflix, _disney]);
    await _showCard(tester);
    await tapVisible(tester, _inCard(find.text('See all insights')));
    expect(find.byType(InsightsScreen), findsOneWidget);
    expect(find.text('Your insights'), findsOneWidget);
  });

  testWidgets('with nothing to review it shows a quiet line', (tester) async {
    await pumpBillfern(
      tester,
      seed: [fx.sub('calm', 1000, name: 'Calm', anchor: _anchor)],
    );
    expect(_container(tester).read(insightFeedProvider).visible, isEmpty);
    await _showCard(tester);
    expect(_inCard(find.text('No insights right now')), findsOneWidget);
    expect(_inCard(find.text('Top insight')), findsNothing);

    await tapVisible(tester, _inCard(find.text('Open insights')));
    expect(find.byType(InsightsScreen), findsOneWidget);
  });

  testWidgets('is absent without subscriptions', (tester) async {
    await pumpBillfern(tester);
    expect(find.text('Start tracking'), findsOneWidget);
    expect(_card, findsNothing);
  });

  testWidgets('sample insights are tagged as sample data', (tester) async {
    await pumpBillfern(tester, mode: DataMode.sample);
    await _showCard(tester);
    final top = _container(tester).read(insightFeedProvider).visible.first;
    expect(top.isSample, isTrue);
    expect(_inCard(find.text(InsightCopy.title(top))), findsOneWidget);
    expect(_inCard(find.text('Sample data')), findsOneWidget);
  });

  testWidgets('converted figures disclose mock exchange rates', (tester) async {
    await pumpBillfern(
      tester,
      seed: [
        _netflix,
        // Cheaper once converted, so the savings assume it is cancelled.
        fx.sub(
          'disney',
          899,
          name: 'Disney+',
          currency: 'EUR',
          catalogId: 'disney-plus',
          category: SubscriptionCategory.entertainment,
          anchor: _anchor,
        ),
      ],
    );
    await _showCard(tester);
    final top = _container(tester).read(insightFeedProvider).visible.first;
    final figure = InsightCopy.keyFigure(top)!;
    expect(figure.isEstimate, isTrue);
    expect(_inCard(find.text(figure.value)), findsOneWidget);
    expect(figure.value, startsWith('≈ '));
    expect(
      _inCard(find.text('Estimate · mock exchange rates')),
      findsOneWidget,
    );
  });

  testWidgets('dismissing and restoring the top insight updates the card', (
    tester,
  ) async {
    await pumpBillfern(tester, seed: [_netflix, _disney]);
    final container = _container(tester);
    final top = container.read(insightFeedProvider).visible.single;

    await container.read(insightStateControllerProvider.notifier).dismiss(top);
    await tester.pumpAndSettle();
    await _showCard(tester);
    expect(_inCard(find.text('No insights right now')), findsOneWidget);
    expect(_inCard(find.text('2 video streaming services')), findsNothing);

    await container
        .read(insightStateControllerProvider.notifier)
        .restore(top.id);
    await tester.pumpAndSettle();
    expect(_inCard(find.text('2 video streaming services')), findsOneWidget);
  });

  testWidgets('the insight is one labelled button with a tap action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpBillfern(tester, seed: [_netflix, _disney]);
    await _showCard(tester);
    final node = find.bySemanticsLabel(
      RegExp(
        r'^Top insight\. 2 video streaming services\. Worth reviewing\. '
        r'Potential savings: \$119\.88 a year\.',
      ),
    );
    expect(node, findsOneWidget);
    expect(
      tester.getSemantics(node),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSize(node).height,
      greaterThanOrEqualTo(48),
      reason: 'minimum tap target',
    );
    handle.dispose();
  });

  testWidgets('small screens and large text do not overflow', (tester) async {
    await pumpBillfern(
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
          anchor: _anchor,
        ),
      ],
      size: const Size(375, 667),
      textScale: 1.35,
    );
    await _showCard(tester);
    expect(_inCard(find.text('See all insights')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
