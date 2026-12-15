import 'dart:async';

import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/account/domain/auth_models.dart';
import 'package:billfern/features/account/presentation/erasure_copy.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/account/presentation/providers/email_change_providers.dart';
import 'package:billfern/features/account/presentation/screens/import_guest_data_screen.dart';
import 'package:billfern/features/account/presentation/widgets/apple_sign_in_button.dart';
import 'package:billfern/features/profile/presentation/profile_copy.dart';
import 'package:billfern/features/profile/presentation/providers/profile_providers.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/catalog_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';

/// The App Store version's account flows: Apple only, no email codes.

const _relay = 'x7f3@privaterelay.appleid.com';
const _sam = AccountUser(
  id: '0a000000-0000-4000-8000-00000000000a',
  email: _relay,
  usesApple: true,
);
const _alex = AccountUser(
  id: '0b000000-0000-4000-8000-00000000000b',
  email: _relay,
  usesApple: true,
);

final _netflix = Subscription(
  id: 'sub_netflix',
  name: 'Netflix',
  plan: '',
  priceMinor: 1549,
  currencyCode: 'USD',
  billingCycle: BillingCycle.monthly,
  category: SubscriptionCategory.entertainment,
  startedOn: DateTime(2026, 1, 1),
);

Future<({FakeAuthRepository auth, ProviderContainer container})> _pump(
  WidgetTester tester, {
  bool withGuestData = false,
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = const Size(393, 1400) * 3
    ..devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final auth = FakeAuthRepository()
    ..supportsAppleSignIn = true
    ..appleSignIn = const AppleSignIn(_sam);
  final opener = memoryOpener(clock: () => fixedNow);
  final guest = (await tester.runAsync(() async {
    final store = await opener.open(LocalIdentity.guest);
    if (withGuestData) await store.subscriptions.save(_netflix);
    return store;
  }))!;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...baseTestOverrides,
        ...preferenceOverrides(),
        emailSignInEnabledProvider.overrideWithValue(false),
        authRepositoryProvider.overrideWithValue(auth),
        localStoreOpenerProvider.overrideWithValue(opener),
        initialLocalStoreProvider.overrideWithValue(guest),
        syncDebounceProvider.overrideWithValue(Duration.zero),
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
  await tester.pumpAndSettle();
  return (auth: auth, container: container);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }
}

/// Started in the test zone, never awaited in `runAsync`: the store switch
/// queues behind work that only finishes while pumping.
Future<void> _run(WidgetTester tester, Future<void> Function() action) async {
  var done = false;
  unawaited(action().then((_) => done = true));
  await _settle(tester);
  expect(done, isTrue);
}

Future<void> _continueWithApple(
  WidgetTester tester,
  ProviderContainer container, {
  String returnTo = AppRoutes.profile,
}) async {
  container.read(appRouterProvider).go(AppRoutes.signIn(returnTo: returnTo));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(AppleSignInButton));
  await _settle(tester);
}

String? _identity(ProviderContainer container) =>
    container.read(activeLocalStoreProvider)!.identity.userId;

void main() {
  testWidgets('only Apple is offered, at any text size', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _pump(tester, textScale: 2);
    app.container.read(appRouterProvider).go(AppRoutes.signIn());
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(AppleSignInButton.label), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Email me a code'), findsNothing);
    expect(app.container.read(emailChangeEnabledProvider), isFalse);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('signs in, with a hidden email explained', (tester) async {
    final app = await _pump(tester);
    await _continueWithApple(tester, app.container);
    expect(app.container.read(currentAccountProvider), _sam);
    expect(_identity(app.container), _sam.id);
    expect(find.text(_relay), findsOneWidget);
    expect(find.text(ProfileCopy.hiddenEmailNote), findsOneWidget);
  });

  testWidgets('closing the sheet or a failure keeps the guest', (tester) async {
    final app = await _pump(tester);
    app.auth.appleSignIn = null;
    await _continueWithApple(tester, app.container);
    expect(app.container.read(authControllerProvider), isA<SignedOut>());
    expect(find.byType(AppleSignInButton), findsOneWidget);
    expect(find.textContaining("Couldn't sign in"), findsNothing);

    app.auth.appleFailure = AuthFailureKind.appleFailed;
    await tester.tap(find.byType(AppleSignInButton));
    await _settle(tester);
    expect(find.text(AuthFailureKind.appleFailed.message), findsOneWidget);
    expect(_identity(app.container), isNull);
  });

  testWidgets('guest data still needs consent', (tester) async {
    final app = await _pump(tester, withGuestData: true);
    await _continueWithApple(tester, app.container);
    expect(find.byType(ImportGuestDataScreen), findsOneWidget);
    expect(app.container.read(subscriptionsProvider), isEmpty);
  });

  testWidgets("Apple's name is kept once and never overwrites", (tester) async {
    final app = await _pump(tester);
    app.auth.appleSignIn = const AppleSignIn(_sam, newName: 'Sam Example');
    await _continueWithApple(tester, app.container);
    String? name() => app.container.read(profileProvider).displayName;
    expect(name(), 'Sam Example');

    final accounts = app.container.read(authControllerProvider.notifier);
    // Later sign-ins: no name, then a different one.
    for (final later in [null, 'Other']) {
      await _run(tester, accounts.signOut);
      app.auth.appleSignIn = AppleSignIn(_sam, newName: later);
      await _continueWithApple(tester, app.container);
      expect(name(), 'Sam Example');
    }
  });

  testWidgets('two accounts with one email address stay separate', (
    tester,
  ) async {
    final app = await _pump(tester);
    await _continueWithApple(tester, app.container);
    await _run(
      tester,
      () => app.container.read(subscriptionsProvider.notifier).add(_netflix),
    );
    expect(app.container.read(subscriptionsProvider), hasLength(1));

    final accounts = app.container.read(authControllerProvider.notifier);
    await _run(tester, accounts.signOut);
    app.auth.appleSignIn = const AppleSignIn(_alex);
    await _continueWithApple(tester, app.container);
    expect(_identity(app.container), _alex.id);
    expect(app.container.read(subscriptionsProvider), isEmpty);
  });

  testWidgets('access removed at Apple ends the session, not the data', (
    tester,
  ) async {
    final app = await _pump(tester);
    await _continueWithApple(tester, app.container);
    await _run(
      tester,
      () => app.container.read(subscriptionsProvider.notifier).add(_netflix),
    );
    app.auth.appleAccessRevoked = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(
      app.container.read(authControllerProvider),
      isA<SignedOut>().having((s) => s.sessionExpired, 'expired', isTrue),
    );
    expect(_identity(app.container), isNull);

    app.auth.appleAccessRevoked = false;
    await _continueWithApple(tester, app.container);
    expect(app.container.read(subscriptionsProvider), hasLength(1));
  });

  group('deleting an Apple account', () {
    Future<({FakeAuthRepository auth, ProviderContainer container})> request(
      WidgetTester tester, {
      required bool appleConfirms,
    }) async {
      final app = await _pump(tester);
      await _continueWithApple(tester, app.container, returnTo: '/settings');
      app.auth.appleConfirmsDeletion = appleConfirms;
      await tapVisible(tester, find.text('Delete account').last);
      expect(find.textContaining('Apple asks you to confirm'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'DELETE');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete account permanently'));
      await _settle(tester);
      return app;
    }

    testWidgets('finishes when Apple confirms', (tester) async {
      final app = await request(tester, appleConfirms: true);
      expect(app.auth.deleteCalls, 1);
      expect(find.text(ErasureCopy.accountDeleted), findsOneWidget);
      expect(_identity(app.container), isNull);
    });

    testWidgets('keeps the account if the person stops there', (tester) async {
      final app = await request(tester, appleConfirms: false);
      expect(find.text(ErasureCopy.appleMessage), findsOneWidget);
      await tester.tap(find.text(ErasureCopy.keepAccount));
      await _settle(tester);
      expect(app.auth.deleteCalls, 0);
      expect(_identity(app.container), _sam.id);
    });

    testWidgets('can finish without Apple', (tester) async {
      final app = await request(tester, appleConfirms: false);
      await tester.tap(find.text(ErasureCopy.deleteAnyway));
      await _settle(tester);
      expect(app.auth.deleteCalls, 1);
      expect(find.text(ErasureCopy.accountDeleted), findsOneWidget);
      expect(_identity(app.container), isNull);
    });
  });
}
