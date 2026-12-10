// M5a: the Pro gates and the free-limit sheet in the app, with the flag on
// and off.
import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_destination.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/core/theme/theme.dart';
import 'package:billfern/features/analytics/presentation/screens/analytics_screen.dart';
import 'package:billfern/features/analytics/presentation/widgets/analytics_parts.dart';
import 'package:billfern/features/insights/presentation/screens/insights_screen.dart';
import 'package:billfern/features/membership/domain/feature_access.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/presentation/pro_gate_copy.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/membership/presentation/providers/pro_access_providers.dart';
import 'package:billfern/features/membership/presentation/screens/paywall_screen.dart';
import 'package:billfern/features/membership/presentation/widgets/pro_gate.dart';
import 'package:billfern/features/subscriptions/presentation/screens/add_subscription_screen.dart';
import 'package:billfern/shared/data/mock_subscriptions.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/pump_themed.dart';
import '../notifications/notification_fixtures.dart' show rsub;

const _free = FreeMembership(FreeReason.neverPurchased);
const _pro = ProMembership(
  source: MembershipSource.confirmed,
  period: BillingPeriod.yearly,
  expiresAt: null,
  willRenew: true,
);
const _unknown = UnknownMembership(UnknownReason.verificationNeeded);

final _anchor = DateTime(2026, 12, 1);

/// Realistic personal data: history, several categories and insights.
final List<Subscription> _data = buildMockSubscriptions(DateTime(2026, 11, 24));

Future<void> _pump(
  WidgetTester tester, {
  required bool enforced,
  MembershipState membership = _free,
  DataMode mode = DataMode.personal,
  List<Subscription>? seed,
}) => pumpBillfern(
  tester,
  seed: seed ?? _data,
  mode: mode,
  overrides: [
    proEnforcementProvider.overrideWithValue(enforced),
    membershipDebugOverrideProvider.overrideWithValue(membership),
  ],
);

Future<void> _go(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(BillfernApp)))
      .read(appRouterProvider)
      .go(location);
  await tester.pumpAndSettle();
}

Finder _inAnalytics(Finder finder) =>
    find.descendant(of: find.byType(AnalyticsScreen), matching: finder);

/// Drags the Analytics list from its left gutter (drags that start on the
/// chart are taken by the chart) until [finder] is built.
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  final list = find
      .descendant(
        of: find.byType(AnalyticsScreen),
        matching: find.byType(Scrollable),
      )
      .first;
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    await tester.dragFrom(
      tester.getTopLeft(list) + const Offset(AppSpacing.xs, AppSpacing.huge),
      const Offset(0, -300),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _openAnalytics(WidgetTester tester) =>
    openTab(tester, AppDestination.analytics);

Finder _reason(ProFeature feature) =>
    _inAnalytics(find.text(ProGateCopy.reason(feature)));

void main() {
  testWidgets('flag off: a Free member sees every analytics view and the '
      'Insights screen, as before', (tester) async {
    await _pump(tester, enforced: false);
    await _openAnalytics(tester);
    await tapVisible(tester, _inAnalytics(find.text('12M')));
    expect(find.byType(ProGateCard), findsNothing);
    await _scrollTo(tester, _inAnalytics(find.text('Next 12 months')));
    expect(find.byType(ProGateCard), findsNothing);
    await _scrollTo(tester, _inAnalytics(find.text('90 days')));
    await tapVisible(tester, _inAnalytics(find.text('90 days')));
    expect(find.byType(ProGateCard), findsNothing);
    await _scrollTo(tester, _inAnalytics(find.text('See all insights')));
    expect(find.byType(ProGateCard), findsNothing);

    await tapVisible(tester, _inAnalytics(find.text('See all insights')));
    expect(find.byType(InsightsScreen), findsOneWidget);
    expect(find.byType(PaywallScreen), findsNothing);
  });

  testWidgets('flag on: a Free member sees the Pro card at each Pro view '
      'and the free views unchanged', (tester) async {
    await _pump(tester, enforced: true);
    await _openAnalytics(tester);
    // 3 and 6 months stay free.
    expect(_reason(ProFeature.twelveMonthTrend), findsNothing);
    await tapVisible(tester, _inAnalytics(find.text('12M')));
    expect(_reason(ProFeature.twelveMonthTrend), findsOneWidget);
    await tapVisible(tester, _inAnalytics(find.text('6M')));
    expect(_reason(ProFeature.twelveMonthTrend), findsNothing);

    await _scrollTo(tester, _reason(ProFeature.yearlySummaries));
    expect(_reason(ProFeature.yearlySummaries), findsOneWidget);
    expect(_inAnalytics(find.text('Next 12 months')), findsNothing);

    await _scrollTo(tester, _inAnalytics(find.text('90 days')));
    expect(_reason(ProFeature.ninetyDayUpcoming), findsNothing);
    await tapVisible(tester, _inAnalytics(find.text('90 days')));
    expect(_reason(ProFeature.ninetyDayUpcoming), findsOneWidget);

    await _scrollTo(tester, _reason(ProFeature.fullSuggestions));
    expect(_reason(ProFeature.fullSuggestions), findsOneWidget);

    await tapVisible(tester, _inAnalytics(find.text('See all insights')));
    expect(find.byType(PaywallScreen), findsOneWidget);
  });

  group('the summaries average follows the selected trend period', () {
    AnalyticsMetric average(WidgetTester tester, String period) =>
        tester.widget<AnalyticsMetric>(
          _inAnalytics(
            find.byWidgetPredicate(
              (w) => w is AnalyticsMetric && w.label == 'Average · $period',
            ),
          ),
        );

    Future<void> showAverage(WidgetTester tester, String pill) async {
      await _openAnalytics(tester);
      await tapVisible(tester, _inAnalytics(find.text(pill)));
      await _scrollTo(
        tester,
        _inAnalytics(
          find.text('Average · ${pill == '12M' ? '12 months' : '6 months'}'),
        ),
      );
    }

    testWidgets('flag on, Free: the 12-month average is not shown', (
      tester,
    ) async {
      await _pump(tester, enforced: true);
      await showAverage(tester, '12M');
      final metric = average(tester, '12 months');
      expect(metric.value, '—');
      expect(metric.caption, ProGateCopy.title);
    });

    testWidgets('flag on, Free: the 6-month average stays free', (
      tester,
    ) async {
      await _pump(tester, enforced: true);
      await showAverage(tester, '6M');
      final metric = average(tester, '6 months');
      expect(metric.value, isNot('—'));
      expect(metric.caption, isNot(ProGateCopy.title));
    });

    testWidgets('flag on, unverified: says the membership is unconfirmed', (
      tester,
    ) async {
      await _pump(tester, enforced: true, membership: _unknown);
      await showAverage(tester, '12M');
      expect(average(tester, '12 months').caption, ProGateCopy.unverifiedTitle);
    });

    testWidgets('flag off: the 12-month average is shown', (tester) async {
      await _pump(tester, enforced: false);
      await showAverage(tester, '12M');
      expect(average(tester, '12 months').value, isNot('—'));
    });

    testWidgets('flag on, Pro: the 12-month average is shown', (tester) async {
      await _pump(tester, enforced: true, membership: _pro);
      await showAverage(tester, '12M');
      expect(average(tester, '12 months').value, isNot('—'));
    });
  });

  testWidgets('flag on: a Free member opening a category sees the Pro card '
      'instead of its subscriptions', (tester) async {
    await _pump(tester, enforced: true);
    await _openAnalytics(tester);
    final row = _inAnalytics(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.hint == 'Show subscriptions',
      ),
    );
    await _scrollTo(tester, row);
    await tapVisible(tester, row.first);
    expect(_reason(ProFeature.categoryDetails), findsOneWidget);

    await tapVisible(tester, _inAnalytics(find.text(ProGateCopy.seePro)).first);
    expect(find.byType(PaywallScreen), findsOneWidget);
  });

  testWidgets('flag on: the Insights screens show the Pro page; Pro opens '
      'them', (tester) async {
    await _pump(tester, enforced: true);
    await _go(tester, AppRoutes.insights);
    expect(find.byType(InsightsScreen), findsNothing);
    expect(
      find.text(ProGateCopy.reason(ProFeature.insightsOverview)),
      findsOneWidget,
    );
    await _go(tester, AppRoutes.budgetEditor);
    expect(find.text(ProGateCopy.reason(ProFeature.budget)), findsOneWidget);
  });

  testWidgets('flag on: Pro sees everything', (tester) async {
    await _pump(tester, enforced: true, membership: _pro);
    await _openAnalytics(tester);
    await tapVisible(tester, _inAnalytics(find.text('12M')));
    await _scrollTo(tester, _inAnalytics(find.text('See all insights')));
    expect(find.byType(ProGateCard), findsNothing);
    await tapVisible(tester, _inAnalytics(find.text('See all insights')));
    expect(find.byType(InsightsScreen), findsOneWidget);
  });

  testWidgets('flag on: an unconfirmed membership offers a retry and never '
      'opens the plans', (tester) async {
    await _pump(tester, enforced: true, membership: _unknown);
    await _openAnalytics(tester);
    await _scrollTo(tester, _inAnalytics(find.text('See all insights')));
    await tapVisible(tester, _inAnalytics(find.text('See all insights')));
    expect(find.byType(PaywallScreen), findsNothing);
    Finder onPage(Finder finder) =>
        find.descendant(of: find.byType(ProGatedPage), matching: finder);
    expect(onPage(find.text(ProGateCopy.unverifiedTitle)), findsOneWidget);
    expect(onPage(find.text(ProGateCopy.tryAgain)), findsOneWidget);
  });

  testWidgets('flag on: sample mode demonstrates every view', (tester) async {
    await _pump(tester, enforced: true, mode: DataMode.sample, seed: const []);
    await _openAnalytics(tester);
    await tapVisible(tester, _inAnalytics(find.text('12M')));
    await _scrollTo(tester, _inAnalytics(find.text('See all insights')));
    expect(find.byType(ProGateCard), findsNothing);
  });

  group('flag on: the free limit', () {
    final five = [for (var n = 1; n <= 5; n++) rsub(n, anchor: _anchor)];

    testWidgets('adding a sixth explains the limit before the form opens', (
      tester,
    ) async {
      await _pump(tester, enforced: true, seed: five);
      await tester.tap(find.bySemanticsLabel('Add subscription').first);
      await tester.pumpAndSettle();
      expect(find.byType(AddSubscriptionScreen), findsNothing);
      expect(find.text(ProGateCopy.limitTitle), findsOneWidget);
      expect(find.text(ProGateCopy.limitMessage(5)), findsOneWidget);
      await tester.tap(find.text(ProGateCopy.seePro));
      await tester.pumpAndSettle();
      expect(find.byType(PaywallScreen), findsOneWidget);
    });

    testWidgets('resuming at the limit explains it and changes nothing', (
      tester,
    ) async {
      final paused = rsub(9, anchor: _anchor, pausedOn: DateTime(2026, 10, 1));
      final repository = await pumpBillfern(
        tester,
        seed: [...five, paused],
        overrides: [
          proEnforcementProvider.overrideWithValue(true),
          membershipDebugOverrideProvider.overrideWithValue(_free),
        ],
      );
      await _go(tester, AppRoutes.subscriptionDetails(paused.id));
      await tapVisible(tester, find.text('Resume subscription'));
      expect(find.text(ProGateCopy.limitTitle), findsOneWidget);
      await tester.tap(find.text(ProGateCopy.notNow));
      await tester.pumpAndSettle();
      expect(
        repository.fetchAll().firstWhere((s) => s.id == paused.id).isPaused,
        isTrue,
      );
      expect(find.text('Resume subscription'), findsOneWidget);
    });

    testWidgets('below the limit adding opens the form', (tester) async {
      await _pump(tester, enforced: true, seed: five.take(4).toList());
      await tester.tap(find.bySemanticsLabel('Add subscription').first);
      await tester.pumpAndSettle();
      expect(find.byType(AddSubscriptionScreen), findsOneWidget);
    });
  });

  testWidgets('flag on: no plans at launch, and reminders, the notification '
      'centre, details and Settings are never gated', (tester) async {
    await _pump(tester, enforced: true);
    expect(find.byType(PaywallScreen), findsNothing);
    for (final location in [
      AppRoutes.notificationCentre,
      AppRoutes.notifications,
      AppRoutes.subscriptionDetails(_data.first.id),
      AppDestination.settings.path,
    ]) {
      await _go(tester, location);
      expect(find.byType(ProGateCard), findsNothing, reason: location);
      expect(find.byType(PaywallScreen), findsNothing, reason: location);
    }
  });

  group('ProGateCard', () {
    test('wording stays calm and factual', () {
      final texts = [
        ProGateCopy.title,
        ProGateCopy.seePro,
        ProGateCopy.unverifiedTitle,
        ProGateCopy.unverifiedMessage,
        ProGateCopy.limitTitle,
        ProGateCopy.limitMessage(5),
        ProGateCopy.limitUnverifiedMessage,
        for (final feature in ProFeature.values) ProGateCopy.reason(feature),
      ];
      const banned = [
        'trial',
        'free for',
        'limited time',
        'hurry',
        'today only',
        'discount',
        '% off',
        ' ai ',
        'locked',
        'lose',
        'upgrade now',
        'don\'t miss',
      ];
      for (final text in texts) {
        for (final phrase in banned) {
          expect(
            ' ${text.toLowerCase()} '.contains(phrase),
            isFalse,
            reason: '"$text" contains "$phrase"',
          );
        }
      }
    });

    for (final reason in RestrictionReason.values) {
      testWidgets('is accessible ($reason)', (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpThemed(
          ProviderScope(
            child: ProGateCard(feature: ProFeature.budget, reason: reason),
          ),
        );
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        final title = reason == RestrictionReason.requiresPro
            ? ProGateCopy.title
            : ProGateCopy.unverifiedTitle;
        expect(
          tester.getSemantics(find.text(title)),
          isSemantics(isHeader: true),
        );
        semantics.dispose();
      });
    }
  });
}
