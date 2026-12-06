import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_destination.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/account/presentation/screens/import_guest_data_screen.dart';
import 'package:billfern/features/account/presentation/screens/sign_in_screen.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/presentation/membership_copy.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/membership/presentation/screens/membership_screen.dart';
import 'package:billfern/features/membership/presentation/screens/paywall_screen.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/providers/catalog_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';
import '../notifications/notification_fixtures.dart' show rsub;
import 'fake_purchase_provider.dart';

const double _dpr = 3;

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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }
}

/// The app wired like `main` with accounts and an account-bound provider.
Future<({ProviderContainer container, FakePurchaseProvider purchases})> _pump(
  WidgetTester tester, {
  bool guestData = false,
}) async {
  const size = Size(393, 1400);
  tester.view
    ..physicalSize = size * _dpr
    ..devicePixelRatio = _dpr
    ..padding = const FakeViewPadding(top: 59 * _dpr, bottom: 34 * _dpr)
    ..viewPadding = const FakeViewPadding(top: 59 * _dpr, bottom: 34 * _dpr);
  addTearDown(tester.view.reset);
  final opener = memoryOpener(clock: () => fixedNow);
  final guest = (await tester.runAsync(
    () => opener.open(LocalIdentity.guest),
  ))!;
  if (guestData) {
    await tester.runAsync(
      () => guest.subscriptions.save(rsub(1, anchor: DateTime(2026, 12, 1))),
    );
  }
  final purchases = FakePurchaseProvider()
    ..accountRequired = true
    ..offerList = const [_monthly, _yearly];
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
        purchaseProviderProvider.overrideWithValue(purchases),
      ],
      child: const BillfernApp(),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(BillfernApp)),
  );
  await tester.runAsync(
    () => container.read(subscriptionCatalogProvider.future),
  );
  await _settle(tester);
  return (container: container, purchases: purchases);
}

Future<void> _openPlans(WidgetTester tester) async {
  await openTab(tester, AppDestination.settings);
  await tapVisible(tester, find.textContaining('My membership'));
  expect(find.byType(MembershipScreen), findsOneWidget);
  await tapVisible(tester, find.text('See Billfern Pro plans'));
  await _settle(tester);
  expect(find.byType(PaywallScreen), findsOneWidget);
}

Future<void> _signInFromSheet(WidgetTester tester) async {
  await tapVisible(tester, find.text(MembershipCopy.signInOrCreate));
  await _settle(tester);
  expect(find.byType(SignInScreen), findsOneWidget);
  await tester.enterText(find.byType(TextField), 'alex@example.test');
  await tapVisible(tester, find.text('Email me a code'));
  await _settle(tester);
  await tester.enterText(find.byType(TextField), '123456');
  await tapVisible(tester, find.text('Verify and continue'));
  await _settle(tester);
}

void main() {
  testWidgets('a guest sees prices, is asked to sign in, and returns to the '
      'plans with the same plan selected; nothing is bought', (tester) async {
    final (:container, :purchases) = await _pump(tester);
    await _openPlans(tester);
    expect(find.textContaining('€19.99'), findsWidgets);
    expect(find.text(MembershipCopy.signInToContinue), findsOneWidget);

    // Choose monthly, then continue.
    await tapVisible(tester, find.bySemanticsLabel(RegExp('^Monthly, ')));
    await tapVisible(tester, find.text(MembershipCopy.signInToContinue));
    await tester.pumpAndSettle();
    expect(find.text(MembershipCopy.accountTitle), findsOneWidget);
    expect(find.textContaining(MembershipCopy.accountReason), findsOneWidget);

    await _signInFromSheet(tester);
    expect(find.byType(PaywallScreen), findsOneWidget);
    expect(
      find.text(MembershipCopy.continueLabel(BillingPeriod.monthly)),
      findsOneWidget,
      reason: 'the selected plan is kept',
    );
    expect(purchases.calls('purchase'), 0, reason: 'never automatic');
    expect(container.read(membershipProvider).requiresSignIn, isFalse);
  });

  testWidgets('"Not now" keeps the guest on the plans screen', (tester) async {
    await _pump(tester);
    await _openPlans(tester);
    await tapVisible(tester, find.text(MembershipCopy.signInToContinue));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text(MembershipCopy.notNow));
    expect(find.byType(PaywallScreen), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
  });

  testWidgets('restore asks a guest to sign in first', (tester) async {
    final (:container, :purchases) = await _pump(tester);
    await _openPlans(tester);
    await tapVisible(tester, find.text(MembershipCopy.restore));
    await tester.pumpAndSettle();
    expect(find.text(MembershipCopy.accountTitle), findsOneWidget);
    expect(purchases.calls('restore'), 0);
  });

  testWidgets('guest subscriptions go through the usual consent, then the '
      'plans screen returns', (tester) async {
    final (:container, :purchases) = await _pump(tester, guestData: true);
    await _openPlans(tester);
    await tapVisible(tester, find.text(MembershipCopy.signInToContinue));
    await tester.pumpAndSettle();
    await _signInFromSheet(tester);
    expect(find.byType(ImportGuestDataScreen), findsOneWidget);
    await tapVisible(tester, find.text('Keep them on this device only'));
    await _settle(tester);
    expect(find.byType(PaywallScreen), findsOneWidget);
    expect(
      find.text(MembershipCopy.continueLabel(BillingPeriod.yearly)),
      findsOneWidget,
    );
    expect(purchases.calls('purchase'), 0);
    // The guest's records are untouched on this device.
    final guestFile = (await tester.runAsync(
      () => container.read(localStoreOpenerProvider)!.open(LocalIdentity.guest),
    ))!;
    expect(guestFile.subscriptions.fetchAll(), hasLength(1));
    await tester.runAsync(guestFile.close);
  });

  testWidgets('My membership tells a guest why Pro needs an account', (
    tester,
  ) async {
    await _pump(tester);
    await openTab(tester, AppDestination.settings);
    await tapVisible(tester, find.textContaining('My membership'));
    expect(
      find.text(
        MembershipCopy.status(const FreeMembership(FreeReason.accountRequired)),
      ),
      findsOneWidget,
    );
    await tapVisible(tester, find.text(MembershipCopy.restore));
    await tester.pumpAndSettle();
    expect(find.text(MembershipCopy.accountTitle), findsOneWidget);
  });
}
