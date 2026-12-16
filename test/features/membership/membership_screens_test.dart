import 'dart:async';

import 'package:billfern/core/router/app_destination.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/presentation/membership_copy.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/membership/presentation/providers/pro_access_providers.dart';
import 'package:billfern/features/membership/presentation/screens/membership_screen.dart';
import 'package:billfern/features/membership/presentation/screens/paywall_screen.dart';
import 'package:billfern/features/support/data/link_opener.dart';
import 'package:billfern/features/support/domain/support_links.dart';
import 'package:billfern/features/support/presentation/providers/support_providers.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/app_harness.dart';
import '../notifications/notification_fixtures.dart' show rsub;
import 'fake_purchase_provider.dart';

final DateTime _renews = DateTime.utc(2026, 12, 24, 9);

const MembershipOffer _monthly = MembershipOffer(
  id: 'monthly',
  period: BillingPeriod.monthly,
  priceLabel: '€2.99',
  priceMicros: 2990000,
  currencyCode: 'EUR',
);
const MembershipOffer _yearly = MembershipOffer(
  id: 'yearly',
  period: BillingPeriod.yearly,
  priceLabel: '€19.99',
  priceMicros: 19990000,
  currencyCode: 'EUR',
);

class _Links implements LinkOpener {
  final List<Uri> opened = [];
  bool succeed = true;

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return succeed;
  }
}

List<Subscription> _mixed() => [
  for (var i = 1; i <= 3; i++) rsub(i, anchor: DateTime(2026, 12, i)),
  rsub(4, anchor: DateTime(2026, 12, 4), pausedOn: DateTime(2026, 11, 1)),
];

Future<void> _openMembership(WidgetTester tester) async {
  await openTab(tester, AppDestination.settings);
  await tapVisible(tester, find.textContaining('My membership'));
  expect(find.byType(MembershipScreen), findsOneWidget);
}

/// Scrolls the membership screen's lazy list until [finder] is built.
Future<void> _scrollMembershipTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find
        .descendant(
          of: find.byType(MembershipScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

Future<void> _openPaywall(WidgetTester tester) async {
  final router = GoRouter.of(tester.element(find.byType(Navigator).first));
  unawaited(router.push(AppRoutes.upgrade));
  await tester.pumpAndSettle();
  expect(find.byType(PaywallScreen), findsOneWidget);
}

Future<_Links> _pump(
  WidgetTester tester, {
  FakePurchaseProvider? purchases,
  List<Subscription> seed = const [],
  List<Override> overrides = const [],
  Size size = const Size(393, 1400),
  double textScale = 1,
  StoreFamily store = StoreFamily.appStore,
}) async {
  final links = _Links();
  await pumpBillfern(
    tester,
    seed: seed,
    size: size,
    textScale: textScale,
    overrides: [
      linkOpenerProvider.overrideWithValue(links),
      storeFamilyProvider.overrideWithValue(store),
      if (purchases != null)
        purchaseProviderProvider.overrideWithValue(purchases),
      ...overrides,
    ],
  );
  return links;
}

void main() {
  for (final enforced in [false, true]) {
    testWidgets('My membership describes restrictions as they are: '
        '${enforced ? 'on' : 'off'}', (tester) async {
      await _pump(
        tester,
        purchases: FakePurchaseProvider(),
        seed: _mixed(),
        overrides: [proEnforcementProvider.overrideWithValue(enforced)],
      );
      await _openMembership(tester);
      final note = find.text(MembershipCopy.usageNote(3, enforced: enforced));
      await _scrollMembershipTo(tester, note);
      expect(note, findsOneWidget);
      await _scrollMembershipTo(tester, find.text(MembershipCopy.ownership));
      await tester.drag(
        find
            .descendant(
              of: find.byType(MembershipScreen),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(MembershipCopy.nothingRestricted),
        enforced ? findsNothing : findsOneWidget,
      );
      expect(find.textContaining('in development'), findsNothing);
    });
  }

  group('production default (no purchase provider)', () {
    testWidgets('Settings shows Free and the screen explains that purchases '
        "aren't available", (tester) async {
      await _pump(tester, seed: _mixed());
      await openTab(tester, AppDestination.settings);
      expect(
        find.bySemanticsLabel('My membership, Billfern Free'),
        findsOneWidget,
      );
      await _openMembership(tester);
      expect(find.text(MembershipCopy.free), findsOneWidget);
      expect(
        find.text(
          "You're on Billfern Free. Purchases aren't available in this "
          'version of Billfern.',
        ),
        findsOneWidget,
      );
      expect(find.text('Compare plans'), findsOneWidget);
      expect(find.text(MembershipCopy.restore), findsNothing);
      expect(find.text(MembershipCopy.manage), findsNothing);
      expect(find.text(MembershipCopy.developmentPreview), findsNothing);
      // Paused subscriptions don't count.
      expect(find.text('3 of 5 active subscriptions'), findsOneWidget);
      await _scrollMembershipTo(tester, find.text('Billfern Pro adds'));
      expect(find.text('Billfern Pro adds'), findsOneWidget);
      await _scrollMembershipTo(tester, find.text(MembershipCopy.ownership));
      expect(find.text(MembershipCopy.ownership), findsOneWidget);
    });

    testWidgets('the paywall shows no price and nothing can be bought', (
      tester,
    ) async {
      await _pump(tester);
      await _openMembership(tester);
      await tapVisible(tester, find.text('Compare plans'));
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.text(MembershipCopy.purchasesUnavailable), findsOneWidget);
      expect(find.textContaining('€'), findsNothing);
      expect(find.textContaining('Save '), findsNothing);
      expect(find.text(MembershipCopy.restore), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Continue')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      expect(find.text('Compare plans'), findsWidgets);

      await tapVisible(tester, find.text(MembershipCopy.continueWithFree));
      expect(find.byType(PaywallScreen), findsNothing);
      expect(find.byType(MembershipScreen), findsOneWidget);
    });

    testWidgets('above the allowance nothing is removed', (tester) async {
      await _pump(
        tester,
        seed: [
          for (var i = 1; i <= 7; i++) rsub(i, anchor: DateTime(2026, 12, i)),
        ],
      );
      await _openMembership(tester);
      expect(find.text('7 of 5 active subscriptions'), findsOneWidget);
      expect(find.textContaining('nothing is removed'), findsOneWidget);
    });
  });

  group('paywall with offers', () {
    testWidgets('yearly is selected by default with a computed saving', (
      tester,
    ) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly];
      await _pump(tester, purchases: purchases);
      await _openPaywall(tester);
      expect(find.text('Save 44%'), findsOneWidget);
      expect(find.textContaining('a month, billed yearly'), findsOneWidget);
      expect(find.text('Continue with yearly'), findsOneWidget);
      expect(
        find.textContaining('renews automatically at €19.99 per year'),
        findsOneWidget,
      );
      expect(find.textContaining('No free trial'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^Yearly, '))),
        isSemantics(
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          isInMutuallyExclusiveGroup: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );

      await tapVisible(tester, find.bySemanticsLabel(RegExp('^Monthly, ')));
      expect(find.text('Continue with monthly'), findsOneWidget);
      expect(
        find.textContaining('renews automatically at €2.99 per month'),
        findsOneWidget,
      );
    });

    for (final (store, named, other) in [
      (StoreFamily.appStore, 'App Store', 'Google Play'),
      (StoreFamily.googlePlay, 'Google Play', 'App Store'),
    ]) {
      testWidgets('the renewal terms name only the $named', (tester) async {
        final purchases = FakePurchaseProvider()
          ..offerList = const [_monthly, _yearly];
        await _pump(tester, purchases: purchases, store: store);
        await _openPaywall(tester);
        expect(
          find.text(
            MembershipCopy.renewalDisclosure(
              '€19.99',
              BillingPeriod.yearly,
              store,
            ),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('$named subscription settings'), findsOne);
        expect(find.textContaining(other), findsNothing);
      });
    }

    // App Review guideline 3.1.2.
    testWidgets('both plans show their price and period, with working terms, '
        'privacy and restore', (tester) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly];
      final links = await _pump(
        tester,
        purchases: purchases,
        overrides: [
          supportLinksProvider.overrideWithValue(
            SupportLinks.parse(
              termsUrl: 'https://billfern.example/terms',
              privacyUrl: 'https://billfern.example/privacy',
            ),
          ),
        ],
      );
      await _openPaywall(tester);
      for (final offer in [_yearly, _monthly]) {
        await tapVisible(
          tester,
          find.text(
            '${offer.priceLabel} ${MembershipCopy.perPeriod(offer.period)}',
          ),
        );
        expect(
          find.text(
            MembershipCopy.renewalDisclosure(
              offer.priceLabel,
              offer.period,
              StoreFamily.appStore,
            ),
          ),
          findsOneWidget,
        );
      }
      expect(find.text(MembershipCopy.restore), findsOneWidget);
      await tapVisible(tester, find.text('Terms of Use (EULA)'));
      await tapVisible(tester, find.text('Privacy Policy'));
      expect(links.opened.map((uri) => uri.path), ['/terms', '/privacy']);
      await tapVisible(tester, find.text(MembershipCopy.restore));
      expect(purchases.log, contains('restore'));
    });

    testWidgets('no saving is shown across different currencies', (
      tester,
    ) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [
          _monthly,
          MembershipOffer(
            id: 'yearly',
            period: BillingPeriod.yearly,
            priceLabel: r'$19.99',
            priceMicros: 19990000,
            currencyCode: 'USD',
          ),
        ];
      await _pump(tester, purchases: purchases);
      await _openPaywall(tester);
      expect(find.textContaining('Save '), findsNothing);
    });

    testWidgets('no plans and a failed load are explained with a retry', (
      tester,
    ) async {
      final purchases = FakePurchaseProvider();
      await _pump(tester, purchases: purchases);
      await _openPaywall(tester);
      expect(find.text(MembershipCopy.noPlans), findsOneWidget);
      purchases.offerList = const [_monthly, _yearly];
      await tapVisible(tester, find.text('Try again'));
      expect(find.text('Continue with yearly'), findsOneWidget);
    });

    testWidgets('a pending purchase is never shown as Pro', (tester) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly]
        ..onPurchase = (_) => const PurchasePending();
      await _pump(tester, purchases: purchases);
      await _openPaywall(tester);
      await tapVisible(tester, find.text('Continue with yearly'));
      expect(find.textContaining('Purchase pending'), findsOneWidget);
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.text(MembershipCopy.proWelcome), findsNothing);
    });

    testWidgets('a pending purchase can be tried again, and its message goes '
        'away once Pro is verified', (tester) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly]
        ..onPurchase = (_) => const PurchasePending();
      await _pump(tester, purchases: purchases);
      await _openPaywall(tester);
      await tapVisible(tester, find.text('Continue with yearly'));
      await tapVisible(tester, find.text('Continue with yearly'));
      expect(purchases.calls('purchase'), 2);
      purchases.push(activePro(expiresAt: _renews));
      await tester.pumpAndSettle();
      expect(find.text('You have Billfern Pro.'), findsOneWidget);
      expect(find.textContaining('Purchase pending'), findsNothing);
    });

    testWidgets('a cancelled store sheet changes nothing', (tester) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly];
      await _pump(tester, purchases: purchases);
      await _openPaywall(tester);
      await tapVisible(tester, find.text('Continue with yearly'));
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(purchases.calls('purchase'), 1);
      expect(find.text(MembershipCopy.proWelcome), findsNothing);
    });

    testWidgets('a store error is shown and can be retried', (tester) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly]
        ..failPurchase = PurchaseFailure.network;
      await _pump(tester, purchases: purchases);
      await _openPaywall(tester);
      await tapVisible(tester, find.text('Continue with yearly'));
      expect(
        find.text(MembershipCopy.failure(PurchaseFailure.network)),
        findsOneWidget,
      );
      expect(find.text('Continue with yearly'), findsOneWidget);
    });

    testWidgets('a verified purchase closes the paywall and Settings shows '
        'Pro', (tester) async {
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly];
      purchases.onPurchase = (who) {
        purchases.customers[who] = activePro(
          period: BillingPeriod.yearly,
          expiresAt: _renews,
        );
        return PurchaseCompleted(purchases.infoFor(who));
      };
      await _pump(tester, purchases: purchases);
      await openTab(tester, AppDestination.settings);
      await _openPaywall(tester);
      await tapVisible(tester, find.text('Continue with yearly'));
      expect(find.byType(PaywallScreen), findsNothing);
      expect(find.text(MembershipCopy.proWelcome), findsOneWidget);
      expect(
        find.bySemanticsLabel('My membership, Billfern Pro · Yearly'),
        findsOneWidget,
      );
    });
  });

  group('membership screen states', () {
    testWidgets('Pro shows only the facts the provider verified', (
      tester,
    ) async {
      final purchases = FakePurchaseProvider()
        ..customers[PurchaseIdentity.anonymous] = activePro(
          period: BillingPeriod.yearly,
          expiresAt: _renews,
        );
      await _pump(tester, purchases: purchases);
      await _openMembership(tester);
      expect(find.text(MembershipCopy.pro), findsOneWidget);
      expect(find.textContaining('It renews on'), findsOneWidget);
      expect(find.text('Confirmed by the store'), findsOneWidget);
      expect(find.bySemanticsLabel('Plan, Yearly'), findsOneWidget);
      expect(find.bySemanticsLabel('Automatic renewal, On'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Purchased through, App Store'),
        findsOneWidget,
      );
      expect(find.text('Included with Billfern Pro'), findsOneWidget);
      expect(find.text('3 of 5 active subscriptions'), findsNothing);
      expect(find.text(MembershipCopy.manage), findsOneWidget);
      expect(find.text(MembershipCopy.restore), findsOneWidget);
    });

    testWidgets('cancelled Pro keeps access until the end date', (
      tester,
    ) async {
      final purchases = FakePurchaseProvider()
        ..customers[PurchaseIdentity.anonymous] = activePro(
          expiresAt: _renews,
          willRenew: false,
          store: PurchaseStore.unknown,
        );
      await _pump(tester, purchases: purchases);
      await _openMembership(tester);
      expect(
        find.textContaining(
          'Automatic renewal is off. You keep Billfern Pro '
          'until',
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('^Ends on, ')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Purchased through')),
        findsNothing,
        reason: 'an unknown store is never invented',
      );
    });

    testWidgets('a billing problem is explained while Pro stays on', (
      tester,
    ) async {
      final purchases = FakePurchaseProvider()
        ..customers[PurchaseIdentity.anonymous] = activePro(
          expiresAt: _renews,
          billingIssue: BillingIssue.billingRetry,
        );
      await _pump(tester, purchases: purchases);
      await _openMembership(tester);
      expect(find.text(MembershipCopy.pro), findsOneWidget);
      expect(
        find.textContaining("There's a problem with your payment"),
        findsOneWidget,
      );
    });

    testWidgets('Manage opens the store link, or explains where it is', (
      tester,
    ) async {
      final management = Uri.parse(
        'https://apps.apple.com/account/subscriptions',
      );
      final purchases = FakePurchaseProvider()
        ..management = management
        ..customers[PurchaseIdentity.anonymous] = activePro(expiresAt: _renews);
      final links = await _pump(tester, purchases: purchases);
      await _openMembership(tester);
      await tapVisible(tester, find.text(MembershipCopy.manage));
      expect(links.opened, [management]);

      purchases.management = null;
      await tapVisible(tester, find.text(MembershipCopy.manage));
      expect(
        find.text(MembershipCopy.manageFallback(StoreFamily.appStore)),
        findsOneWidget,
      );
      expect(links.opened, hasLength(1));
    });

    testWidgets('restore reports what it found', (tester) async {
      final purchases = FakePurchaseProvider();
      await _pump(tester, purchases: purchases);
      await _openMembership(tester);
      await tapVisible(tester, find.text(MembershipCopy.restore));
      expect(
        find.text('No Billfern Pro purchase found for this store account.'),
        findsOneWidget,
      );

      purchases.customers[PurchaseIdentity.anonymous] = activePro(
        expiresAt: _renews,
      );
      await tapVisible(tester, find.text(MembershipCopy.restore));
      expect(find.text('Billfern Pro restored.'), findsOneWidget);
      expect(find.text(MembershipCopy.pro), findsOneWidget);
    });

    testWidgets('an unverified membership offers a check, never Pro', (
      tester,
    ) async {
      final purchases = FakePurchaseProvider()
        ..failCustomerInfo = PurchaseFailure.network
        ..customers[PurchaseIdentity.anonymous] = activePro(expiresAt: _renews);
      await _pump(tester, purchases: purchases);
      await _openMembership(tester);
      expect(find.text(MembershipCopy.membership), findsOneWidget);
      expect(find.textContaining("We couldn't check"), findsOneWidget);
      expect(find.text(MembershipCopy.pro), findsNothing);
      expect(find.text('Check again'), findsOneWidget);
      purchases.failCustomerInfo = null;
      await tapVisible(tester, find.text('Check again'));
      expect(find.text(MembershipCopy.pro), findsOneWidget);
    });

    testWidgets('a simulated membership is labelled as a development '
        'preview and is never purchasable', (tester) async {
      await _pump(
        tester,
        overrides: [
          membershipDebugOverrideProvider.overrideWithValue(
            ProMembership(
              source: MembershipSource.confirmed,
              period: BillingPeriod.monthly,
              expiresAt: _renews,
              willRenew: true,
            ),
          ),
        ],
      );
      await _openMembership(tester);
      expect(find.text(MembershipCopy.developmentPreview), findsOneWidget);
      expect(find.text(MembershipCopy.manage), findsNothing);
      expect(find.text(MembershipCopy.restore), findsNothing);
    });
  });

  group('layout and accessibility', () {
    for (final (name, size) in [
      ('iPhone SE', const Size(320, 568)),
      ('iPhone 16', const Size(393, 852)),
    ]) {
      testWidgets('membership and paywall fit $name at large text', (
        tester,
      ) async {
        final purchases = FakePurchaseProvider()
          ..offerList = const [_monthly, _yearly];
        await _pump(
          tester,
          purchases: purchases,
          seed: _mixed(),
          size: size,
          textScale: 1.35,
        );
        await _openMembership(tester);
        expect(tester.takeException(), isNull);
        await _openPaywall(tester);
        expect(tester.takeException(), isNull);
        await tapVisible(tester, find.text('Compare plans'));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('tap targets and labels meet the guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      final purchases = FakePurchaseProvider()
        ..offerList = const [_monthly, _yearly];
      await _pump(tester, purchases: purchases);
      await _openMembership(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await _openPaywall(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });
}
