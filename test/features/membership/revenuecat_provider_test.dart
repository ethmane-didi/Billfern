import 'dart:async';

import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/data/revenuecat/revenuecat_config.dart';
import 'package:billfern/features/membership/data/revenuecat/revenuecat_mapping.dart';
import 'package:billfern/features/membership/data/revenuecat/revenuecat_purchase_provider.dart';
import 'package:billfern/features/membership/data/revenuecat/revenuecat_setup.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/membership_savings.dart';
import 'package:billfern/core/money/money.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

import 'fake_revenuecat_sdk.dart';

const String _alexId = '0a000000-0000-4000-8000-00000000000a';
const String _blairId = '0b000000-0000-4000-8000-00000000000b';
final PurchaseIdentity _alex = PurchaseIdentity.account(_alexId);
final PurchaseIdentity _blair = PurchaseIdentity.account(_blairId);
final DateTime _now = DateTime.utc(2026, 11, 24, 9);

const String _appleKey = 'appl_AbCdEfGhIjKlMnOpQrSt';
const String _googleKey = 'goog_AbCdEfGhIjKlMnOpQrSt';
const String _testKey = 'test_AbCdEfGhIjKlMnOpQrSt';

RevenueCatSetup _resolve({
  TargetPlatform platform = TargetPlatform.iOS,
  bool debug = true,
  String mode = '',
  String apple = '',
  String google = '',
  String test = '',
}) => RevenueCatConfig.resolve(
  platform: platform,
  debugBuild: debug,
  mode: mode,
  appleKey: apple,
  googleKey: google,
  testStoreKey: test,
);

RevenueCatConfigProblem? _problem(RevenueCatSetup setup) => switch (setup) {
  RevenueCatUnconfigured(:final problem) => problem,
  RevenueCatConfigured() => null,
};

({RevenueCatPurchaseProvider provider, FakeRevenueCatSdk sdk}) _provider({
  RevenueCatKeyKind kind = RevenueCatKeyKind.apple,
  DateTime? now,
}) {
  final sdk = FakeRevenueCatSdk();
  final provider = RevenueCatPurchaseProvider(
    RevenueCatConfigured(
      kind == RevenueCatKeyKind.testStore ? _testKey : _appleKey,
      kind,
    ),
    sdk: sdk,
    clock: () => now ?? _now,
  );
  return (provider: provider, sdk: sdk);
}

Future<void> _expectFailure(Future<Object?> future, PurchaseFailure failure) =>
    expectLater(
      future,
      throwsA(
        isA<PurchaseProviderException>().having(
          (e) => e.failure,
          'failure',
          failure,
        ),
      ),
    );

void main() {
  group('RevenueCatConfig', () {
    test('uses the platform public key by default', () {
      final ios = _resolve(apple: _appleKey, google: _googleKey);
      expect(ios, isA<RevenueCatConfigured>());
      expect((ios as RevenueCatConfigured).kind, RevenueCatKeyKind.apple);
      expect(ios.apiKey, _appleKey);
      final android = _resolve(
        platform: TargetPlatform.android,
        apple: _appleKey,
        google: _googleKey,
        debug: false,
      );
      expect((android as RevenueCatConfigured).kind, RevenueCatKeyKind.google);
    });

    test('missing, placeholder and malformed keys leave billing off', () {
      expect(_problem(_resolve()), RevenueCatConfigProblem.missing);
      expect(
        _problem(_resolve(apple: 'appl_YOUR_APP_STORE_PUBLIC_KEY')),
        RevenueCatConfigProblem.malformed,
      );
      expect(
        _problem(_resolve(apple: 'appl_short')),
        RevenueCatConfigProblem.malformed,
      );
      expect(
        _problem(_resolve(apple: 'hello world')),
        RevenueCatConfigProblem.malformed,
      );
      expect(
        _problem(_resolve(apple: 'appl_AbCdEf GhIjKlMnOp')),
        RevenueCatConfigProblem.malformed,
      );
    });

    test('secret keys are never accepted', () {
      expect(
        _problem(_resolve(apple: 'sk_AbCdEfGhIjKlMnOpQrSt')),
        RevenueCatConfigProblem.secretKey,
      );
      expect(
        _problem(_resolve(mode: 'testStore', test: 'sk_AbCdEfGhIjKlMnOpQrSt')),
        RevenueCatConfigProblem.secretKey,
      );
    });

    test('a key for the other store or a Test Store key in a store slot is '
        'refused', () {
      expect(
        _problem(_resolve(apple: _googleKey)),
        RevenueCatConfigProblem.wrongKind,
      );
      expect(
        _problem(_resolve(apple: _testKey, debug: false)),
        RevenueCatConfigProblem.wrongKind,
      );
      expect(
        _problem(_resolve(platform: TargetPlatform.android, google: _appleKey)),
        RevenueCatConfigProblem.wrongKind,
      );
    });

    test('Test Store works only in debug builds, with a test key', () {
      final debug = _resolve(mode: 'testStore', test: _testKey);
      expect((debug as RevenueCatConfigured).kind, RevenueCatKeyKind.testStore);
      expect(
        _problem(_resolve(mode: 'testStore', test: _testKey, debug: false)),
        RevenueCatConfigProblem.testStoreOutsideDebug,
      );
      expect(
        _problem(_resolve(mode: 'testStore', test: _appleKey)),
        RevenueCatConfigProblem.wrongKind,
      );
      expect(
        _problem(_resolve(mode: 'testStore')),
        RevenueCatConfigProblem.missing,
      );
    });

    test('unknown modes and other platforms leave billing off', () {
      expect(
        _problem(_resolve(mode: 'production', apple: _appleKey)),
        RevenueCatConfigProblem.unknownMode,
      );
      expect(
        _problem(_resolve(platform: TargetPlatform.macOS, apple: _appleKey)),
        RevenueCatConfigProblem.unsupportedPlatform,
      );
      expect(
        _problem(
          _resolve(
            platform: TargetPlatform.linux,
            mode: 'testStore',
            test: _testKey,
          ),
        ),
        RevenueCatConfigProblem.unsupportedPlatform,
      );
    });

    test('this test build has no keys, so there is no store provider', () {
      expect(storePurchaseProvider(platform: TargetPlatform.iOS), isNull);
      expect(storePurchaseProvider(platform: TargetPlatform.android), isNull);
      expect(storePurchaseProvider(isWeb: true), isNull);
    });

    test('identifiers match the approved product structure', () {
      expect(RevenueCatProducts.entitlement, 'pro');
      expect(RevenueCatProducts.appleMonthly, 'com.billfern.app.pro.monthly');
      expect(RevenueCatProducts.appleYearly, 'com.billfern.app.pro.yearly');
      expect(RevenueCatProducts.googleSubscription, 'billfern_pro');
      expect(RevenueCatProducts.googleMonthlyPlan, 'monthly');
      expect(RevenueCatProducts.googleYearlyPlan, 'yearly');
    });
  });

  group('RevenueCatMapping', () {
    test('no pro entitlement is never purchased', () {
      expect(
        RevenueCatMapping.snapshot(customer(null)),
        EntitlementSnapshot.none,
      );
    });

    test('an active entitlement maps every verified fact', () {
      final snapshot = RevenueCatMapping.snapshot(
        customer(entitlement(willRenew: false)),
      );
      expect(snapshot.isActive, isTrue);
      expect(snapshot.period, BillingPeriod.yearly);
      expect(snapshot.store, PurchaseStore.appStore);
      expect(snapshot.expiresAt, DateTime.utc(2027, 11, 24, 9));
      expect(snapshot.willRenew, isFalse);
      expect(snapshot.billingIssue, BillingIssue.none);
      expect(snapshot.isSandbox, isFalse);
    });

    test('Google base plans and unknown products', () {
      expect(
        RevenueCatMapping.period('billfern_pro', 'monthly'),
        BillingPeriod.monthly,
      );
      expect(
        RevenueCatMapping.period('billfern_pro:yearly', null),
        BillingPeriod.yearly,
      );
      expect(
        RevenueCatMapping.period(RevenueCatProducts.appleMonthly, null),
        BillingPeriod.monthly,
      );
      expect(RevenueCatMapping.period('billfern_pro', 'weekly'), isNull);
      expect(RevenueCatMapping.period('other.product', null), isNull);
      final unknownPlan = RevenueCatMapping.snapshot(
        customer(entitlement(product: 'something.else')),
      );
      expect(unknownPlan.period, isNull, reason: 'left out, never guessed');
    });

    test('stores, sandbox and Test Store purchases', () {
      final play = RevenueCatMapping.snapshot(
        customer(
          entitlement(
            store: rc.Store.playStore,
            product: 'billfern_pro',
            plan: 'monthly',
            sandbox: true,
          ),
        ),
      );
      expect(play.store, PurchaseStore.playStore);
      expect(play.period, BillingPeriod.monthly);
      expect(play.isSandbox, isTrue);
      final testStore = RevenueCatMapping.snapshot(
        customer(entitlement(store: rc.Store.testStore)),
      );
      expect(testStore.store, PurchaseStore.testStore);
      expect(testStore.isSandbox, isTrue);
      expect(RevenueCatMapping.store(rc.Store.stripe), PurchaseStore.unknown);
    });

    test('a billing problem on an active entitlement is the store grace', () {
      final snapshot = RevenueCatMapping.snapshot(
        customer(entitlement(billingIssue: '2026-11-20T00:00:00Z')),
      );
      expect(snapshot.isActive, isTrue);
      expect(snapshot.billingIssue, BillingIssue.storeGracePeriod);
    });

    test('expired, refunded or revoked entitlements are inactive', () {
      final ended = RevenueCatMapping.snapshot(
        customer(entitlement(active: false, expires: '2026-10-24T09:00:00Z')),
      );
      expect(ended.isActive, isFalse);
      expect(ended.inactiveReason, InactiveReason.expired);
      expect(ended.expiresAt, DateTime.utc(2026, 10, 24, 9));
    });

    test('a failed signature check unlocks nothing', () {
      expect(
        () => RevenueCatMapping.snapshot(
          customer(entitlement(verification: rc.VerificationResult.failed)),
        ),
        throwsA(isA<PurchaseProviderException>()),
      );
      expect(
        () => RevenueCatMapping.snapshot(
          customer(entitlement(), verification: rc.VerificationResult.failed),
        ),
        throwsA(isA<PurchaseProviderException>()),
      );
    });

    test('offers come from the current offering with the store prices', () {
      final offers = RevenueCatMapping.offers(
        offeringsOf(
          monthly: package(r'$rc_monthly', rc.PackageType.monthly),
          annual: package(
            r'$rc_annual',
            rc.PackageType.annual,
            price: 19.99,
            label: '€19.99',
            product: RevenueCatProducts.appleYearly,
          ),
        ),
      ).map((e) => e.$1).toList();
      expect(offers.map((o) => o.period), [
        BillingPeriod.monthly,
        BillingPeriod.yearly,
      ]);
      expect(offers.first.priceLabel, '€2.99');
      expect(offers.first.priceMicros, 2990000);
      expect(offers.last.priceMicros, 19990000);
      expect(offers.last.currencyCode, 'EUR');
      expect(offers.first.id, r'$rc_monthly');
    });

    test('the Billfern Development Test Store offering (\$9.99 / \$79.99) '
        'maps to its own prices, a 33% saving and \$6.67 a month', () {
      // Exactly as configured in RevenueCat on 2026-12-07 (Test Store
      // prices, deliberately not the proposed launch prices).
      final offers = RevenueCatMapping.offers(
        offeringsOf(
          monthly: package(
            r'$rc_monthly',
            rc.PackageType.monthly,
            price: 9.99,
            label: r'$9.99',
            currency: 'USD',
          ),
          annual: package(
            r'$rc_annual',
            rc.PackageType.annual,
            price: 79.99,
            label: r'$79.99',
            currency: 'USD',
            product: RevenueCatProducts.appleYearly,
          ),
        ),
      ).map((e) => e.$1).toList();
      final monthly = offers.first;
      final yearly = offers.last;
      expect(monthly.priceLabel, r'$9.99');
      expect(yearly.priceLabel, r'$79.99');
      expect(monthly.priceMicros, 9990000);
      expect(yearly.priceMicros, 79990000);
      expect(
        MembershipSavings.yearlyPercent(
          monthlyMicros: monthly.priceMicros,
          monthlyCurrency: monthly.currencyCode,
          yearlyMicros: yearly.priceMicros,
          yearlyCurrency: yearly.currencyCode,
        ),
        33,
        reason: '1 - 79.99 / 119.88 = 33.27%, floored',
      );
      expect(
        MembershipPricing.monthlyEquivalent(yearly.priceMicros, 'USD'),
        const Money(667, 'USD'),
      );
    });

    test('localized prices are shown exactly as the store formats them', () {
      final offers = RevenueCatMapping.offers(
        offeringsOf(
          monthly: package(
            'm',
            rc.PackageType.monthly,
            price: 35,
            label: '35,00 kr',
            currency: 'nok',
          ),
        ),
      );
      expect(offers.single.$1.priceLabel, '35,00 kr');
      expect(offers.single.$1.currencyCode, 'NOK');
      expect(offers.single.$1.priceMicros, 35000000);
    });

    test('missing offerings and unusable products give no offer', () {
      expect(RevenueCatMapping.offers(const rc.Offerings({})), isEmpty);
      expect(RevenueCatMapping.offers(offeringsOf()), isEmpty);
      for (final bad in [
        package('a', rc.PackageType.monthly, price: 0),
        package('b', rc.PackageType.monthly, currency: '€'),
        package('c', rc.PackageType.monthly, label: ' '),
        package(
          'd',
          rc.PackageType.monthly,
          category: rc.ProductCategory.nonSubscription,
        ),
      ]) {
        expect(
          RevenueCatMapping.offers(offeringsOf(monthly: bad)),
          isEmpty,
          reason: bad.identifier,
        );
      }
    });

    test('error codes become typed failures', () {
      final cases = {
        rc.PurchasesErrorCode.networkError: PurchaseFailure.network,
        rc.PurchasesErrorCode.offlineConnectionError: PurchaseFailure.network,
        rc.PurchasesErrorCode.storeProblemError:
            PurchaseFailure.storeUnavailable,
        rc.PurchasesErrorCode.purchaseNotAllowedError:
            PurchaseFailure.notAllowed,
        rc.PurchasesErrorCode.productNotAvailableForPurchaseError:
            PurchaseFailure.productUnavailable,
        rc.PurchasesErrorCode.productAlreadyPurchasedError:
            PurchaseFailure.alreadyOwned,
        rc.PurchasesErrorCode.receiptAlreadyInUseError:
            PurchaseFailure.ownedByAnotherAccount,
        rc.PurchasesErrorCode.purchaseBelongsToOtherUser:
            PurchaseFailure.ownedByAnotherAccount,
        rc.PurchasesErrorCode.configurationError:
            PurchaseFailure.purchasesUnavailable,
        rc.PurchasesErrorCode.invalidCredentialsError:
            PurchaseFailure.purchasesUnavailable,
        rc.PurchasesErrorCode.signatureVerificationFailed:
            PurchaseFailure.verificationFailed,
        rc.PurchasesErrorCode.testStoreSimulatedPurchaseError:
            PurchaseFailure.storeUnavailable,
        rc.PurchasesErrorCode.unknownError: PurchaseFailure.unknown,
      };
      cases.forEach((code, failure) {
        expect(RevenueCatMapping.failure(code), failure, reason: '$code');
      });
    });
  });

  group('RevenueCatPurchaseProvider', () {
    test('describes itself; nothing happens at start-up', () async {
      final (:provider, :sdk) = _provider();
      expect(provider.isAvailable, isTrue);
      expect(provider.requiresAccount, isTrue);
      expect(provider.isDevelopmentPreview, isFalse);
      expect(provider.environment, BillingEnvironment.store);
      expect(
        _provider(kind: RevenueCatKeyKind.testStore).provider.environment,
        BillingEnvironment.testStore,
      );
      await provider.initialize();
      await provider.identify(PurchaseIdentity.anonymous);
      expect(sdk.log, isEmpty, reason: 'guests create no customer record');
    });

    test(
      'guests are never looked up and can neither buy nor restore',
      () async {
        final (:provider, :sdk) = _provider();
        await provider.identify(PurchaseIdentity.anonymous);
        await _expectFailure(
          provider.customerInfo(),
          PurchaseFailure.accountRequired,
        );
        await _expectFailure(
          provider.restore(),
          PurchaseFailure.accountRequired,
        );
        await _expectFailure(
          provider.purchase(r'$rc_annual'),
          PurchaseFailure.accountRequired,
        );
        expect(sdk.log, isEmpty);
      },
    );

    test('an account configures the SDK with its user id, never anything '
        'else', () async {
      final (:provider, :sdk) = _provider();
      await provider.identify(_alex);
      expect(sdk.configuredKey, _appleKey);
      expect(sdk.appUser, _alexId);
      expect(sdk.log, ['configure']);
      await provider.identify(_alex);
      expect(sdk.log, ['configure'], reason: 'already identified');
    });

    test('switching accounts logs in; signing out makes no call', () async {
      final (:provider, :sdk) = _provider();
      await provider.identify(_alex);
      await provider.identify(PurchaseIdentity.anonymous);
      await provider.identify(_blair);
      expect(sdk.log, ['configure', 'logIn']);
      expect(sdk.appUser, _blairId);
      expect(sdk.log, isNot(contains('logOut')));
    });

    test('customer info is the account\'s verified entitlement', () async {
      final (:provider, :sdk) = _provider();
      sdk.customers[_alexId] = customer(entitlement());
      await provider.identify(_alex);
      final info = await provider.customerInfo(refresh: true);
      expect(info.pro.isActive, isTrue);
      expect(info.serverTime, isNull, reason: 'requestDate is not trusted');
      expect(sdk.log, contains('invalidateCustomerInfoCache'));
    });

    test('every answer carries RevenueCat\'s requestDate as observedAt '
        '(ordering only, never trusted time)', () async {
      final (:provider, :sdk) = _provider();
      sdk.customers[_alexId] = customer(
        entitlement(),
        requestDate: '2026-11-20T08:00:00Z',
      );
      await provider.identify(_alex);
      final info = await provider.customerInfo();
      expect(info.observedAt, DateTime.utc(2026, 11, 20, 8));
      expect(info.serverTime, isNull);
      final restored = await provider.restore();
      expect(restored.observedAt, DateTime.utc(2026, 11, 20, 8));
      final pushed = expectLater(
        provider.updates,
        emits(
          isA<CustomerInfo>().having(
            (i) => i.observedAt,
            'observedAt',
            DateTime.utc(2026, 11, 24, 9),
          ),
        ),
      );
      sdk.push(customer(entitlement()));
      await pushed;
    });

    test(
      'a stale "active" answer past its expiry is not verification',
      () async {
        final (:provider, :sdk) = _provider(now: DateTime.utc(2028));
        sdk.customers[_alexId] = customer(entitlement());
        await provider.identify(_alex);
        await _expectFailure(
          provider.customerInfo(),
          PurchaseFailure.storeUnavailable,
        );
      },
    );

    test('an answer that was in flight across an identity change is '
        'dropped', () async {
      final (:provider, :sdk) = _provider();
      sdk.customers[_alexId] = customer(entitlement());
      await provider.identify(_alex);
      sdk.holdCustomerInfo = Completer();
      final pending = provider.customerInfo();
      await pumpEventQueue();
      await provider.identify(_blair);
      sdk.holdCustomerInfo!.complete();
      await _expectFailure(pending, PurchaseFailure.accountRequired);
    });

    test('offers can be shown to a guest (anonymous SDK id, no customer '
        'look-up)', () async {
      final (:provider, :sdk) = _provider();
      sdk.current = offeringsOf(
        monthly: package(r'$rc_monthly', rc.PackageType.monthly),
      );
      await provider.identify(PurchaseIdentity.anonymous);
      final offers = await provider.offers();
      expect(offers.single.id, r'$rc_monthly');
      expect(sdk.log, ['configure', 'offerings']);
      expect(sdk.appUser, startsWith(r'$RCAnonymousID'));
      // Signing in afterwards logs in (RevenueCat aliases the empty
      // anonymous id); nothing was bought anonymously.
      await provider.identify(_alex);
      expect(sdk.appUser, _alexId);
    });

    test('offer failures are typed', () async {
      final (:provider, :sdk) = _provider();
      sdk.failOfferings = rcError(rc.PurchasesErrorCode.networkError);
      await _expectFailure(provider.offers(), PurchaseFailure.network);
      sdk.failOfferings = rcError(rc.PurchasesErrorCode.configurationError);
      await _expectFailure(
        provider.offers(),
        PurchaseFailure.purchasesUnavailable,
      );
    });

    test('initialization failures are typed and retried', () async {
      final (:provider, :sdk) = _provider();
      sdk.failConfigure = rcError(
        rc.PurchasesErrorCode.invalidCredentialsError,
      );
      await _expectFailure(
        provider.identify(_alex),
        PurchaseFailure.purchasesUnavailable,
      );
      sdk.failConfigure = null;
      await provider.identify(_alex);
      expect(sdk.calls('configure'), 2);
      expect(sdk.appUser, _alexId);
    });

    group('purchases', () {
      Future<({RevenueCatPurchaseProvider provider, FakeRevenueCatSdk sdk})>
      ready() async {
        final p = _provider();
        p.sdk.current = offeringsOf(
          monthly: package(r'$rc_monthly', rc.PackageType.monthly),
          annual: package(
            r'$rc_annual',
            rc.PackageType.annual,
            price: 19.99,
            label: '€19.99',
          ),
        );
        await p.provider.identify(_alex);
        await p.provider.offers();
        return p;
      }

      test('a verified purchase returns the active entitlement', () async {
        final (:provider, :sdk) = await ready();
        sdk.onPurchase = (package, user) => purchased(customer(entitlement()));
        final result = await provider.purchase(r'$rc_annual');
        expect(result, isA<PurchaseCompleted>());
        expect((result as PurchaseCompleted).info.pro.isActive, isTrue);
        expect(sdk.log.last, r'purchase:$rc_annual');
      });

      test('a completed purchase without an active entitlement is not '
          'Pro', () async {
        final (:provider, :sdk) = await ready();
        sdk.onPurchase = (package, user) => purchased(customer(null));
        final result = await provider.purchase(r'$rc_monthly');
        expect((result as PurchaseCompleted).info.pro.isActive, isFalse);
      });

      test('cancelled and pending purchases', () async {
        final (:provider, :sdk) = await ready();
        expect(
          await provider.purchase(r'$rc_monthly'),
          isA<PurchaseCancelled>(),
        );
        sdk.failPurchase = rcError(rc.PurchasesErrorCode.paymentPendingError);
        expect(await provider.purchase(r'$rc_monthly'), isA<PurchasePending>());
      });

      test('store errors are typed, never platform text', () async {
        final (:provider, :sdk) = await ready();
        sdk.failPurchase = rcError(
          rc.PurchasesErrorCode.receiptAlreadyInUseError,
        );
        await _expectFailure(
          provider.purchase(r'$rc_monthly'),
          PurchaseFailure.ownedByAnotherAccount,
        );
        sdk.failPurchase = rcError(rc.PurchasesErrorCode.networkError);
        await _expectFailure(
          provider.purchase(r'$rc_monthly'),
          PurchaseFailure.network,
        );
      });

      test('an unknown or unavailable plan is never bought', () async {
        final (:provider, :sdk) = await ready();
        await _expectFailure(
          provider.purchase('nope'),
          PurchaseFailure.productUnavailable,
        );
        expect(sdk.log.where((e) => e.startsWith('purchase')), isEmpty);
      });

      test('a purchase never proceeds for an account the SDK is not '
          'identified as', () async {
        final (:provider, :sdk) = await ready();
        sdk.appUser = _blairId; // e.g. changed underneath
        await _expectFailure(
          provider.purchase(r'$rc_monthly'),
          PurchaseFailure.accountRequired,
        );
        expect(sdk.log.where((e) => e.startsWith('purchase')), isEmpty);
      });

      test('a purchase that outlives an identity change is refused', () async {
        final (:provider, :sdk) = await ready();
        sdk
          ..holdPurchase = Completer()
          ..onPurchase = (package, user) => purchased(customer(entitlement()));
        final pending = provider.purchase(r'$rc_annual');
        await pumpEventQueue();
        await provider.identify(_blair);
        sdk.holdPurchase!.complete();
        await _expectFailure(pending, PurchaseFailure.accountRequired);
      });
    });

    group('restore', () {
      test('restores under the signed-in account', () async {
        final (:provider, :sdk) = _provider();
        await provider.identify(_alex);
        sdk.onRestore = (user) =>
            user == _alexId ? customer(entitlement()) : customer(null);
        expect((await provider.restore()).pro.isActive, isTrue);
      });

      test('nothing to restore', () async {
        final (:provider, :sdk) = _provider();
        await provider.identify(_alex);
        expect((await provider.restore()).pro.isActive, isFalse);
      });

      test(
        'a purchase owned by another account is reported, not moved',
        () async {
          final (:provider, :sdk) = _provider();
          await provider.identify(_alex);
          sdk.failRestore = rcError(
            rc.PurchasesErrorCode.receiptAlreadyInUseError,
          );
          await _expectFailure(
            provider.restore(),
            PurchaseFailure.ownedByAnotherAccount,
          );
        },
      );
    });

    group('updates', () {
      test('verified updates for the current account are passed on', () async {
        final (:provider, :sdk) = _provider();
        final seen = <CustomerInfo>[];
        provider.updates.listen(seen.add);
        await provider.identify(_alex);
        sdk.push(customer(entitlement(willRenew: false)));
        await pumpEventQueue();
        expect(seen.single.pro.willRenew, isFalse);
      });

      test('updates for another SDK identity, guests or unverifiable '
          'answers are ignored', () async {
        final (:provider, :sdk) = _provider();
        final seen = <CustomerInfo>[];
        provider.updates.listen(seen.add);
        await provider.identify(_alex);
        sdk.appUser = _blairId;
        sdk.push(customer(entitlement()));
        await pumpEventQueue();
        sdk.appUser = _alexId;
        sdk.push(
          customer(entitlement(verification: rc.VerificationResult.failed)),
        );
        await pumpEventQueue();
        await provider.identify(PurchaseIdentity.anonymous);
        sdk.push(customer(entitlement()));
        await pumpEventQueue();
        expect(seen, isEmpty);
      });
    });

    group('management', () {
      test('uses RevenueCat\'s https link, else the store page', () async {
        final (:provider, :sdk) = _provider();
        await provider.identify(_alex);
        sdk.customers[_alexId] = customer(
          entitlement(),
          managementUrl: 'https://apps.apple.com/account/subscriptions',
        );
        await provider.customerInfo();
        expect(
          await provider.managementUrl(),
          Uri.parse('https://apps.apple.com/account/subscriptions'),
        );
        sdk.customers[_alexId] = customer(
          entitlement(store: rc.Store.playStore),
          managementUrl: 'javascript:alert(1)',
        );
        await provider.customerInfo();
        expect(
          (await provider.managementUrl())!.host,
          'play.google.com',
          reason: 'unsafe links are never opened',
        );
        sdk.customers[_alexId] = customer(
          entitlement(store: rc.Store.testStore),
        );
        await provider.customerInfo();
        expect(await provider.managementUrl(), isNull);
      });
    });
  });
}
