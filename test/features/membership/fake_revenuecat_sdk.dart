import 'dart:async';

import 'package:billfern/features/membership/data/revenuecat/revenuecat_config.dart';
import 'package:billfern/features/membership/data/revenuecat/revenuecat_sdk.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

/// A RevenueCat-shaped error, exactly as the plugin throws it.
PlatformException rcError(rc.PurchasesErrorCode code) =>
    PlatformException(code: '${code.index}', message: 'native text');

/// The `pro` entitlement as RevenueCat reports it.
rc.EntitlementInfo entitlement({
  bool active = true,
  bool willRenew = true,
  String product = RevenueCatProducts.appleYearly,
  String? plan,
  String? expires = '2027-11-24T09:00:00Z',
  rc.Store store = rc.Store.appStore,
  bool sandbox = false,
  String? billingIssue,
  rc.VerificationResult verification = rc.VerificationResult.verified,
}) => rc.EntitlementInfo(
  RevenueCatProducts.entitlement,
  active,
  willRenew,
  '2026-11-24T09:00:00Z',
  '2026-11-24T09:00:00Z',
  product,
  sandbox,
  store: store,
  expirationDate: expires,
  billingIssueDetectedAt: billingIssue,
  productPlanIdentifier: plan,
  verification: verification,
);

rc.CustomerInfo customer(
  rc.EntitlementInfo? pro, {
  String? managementUrl,
  rc.VerificationResult verification = rc.VerificationResult.verified,
  String requestDate = '2026-11-24T09:00:00Z',
}) => rc.CustomerInfo(
  rc.EntitlementInfos(
    {RevenueCatProducts.entitlement: ?pro},
    {if (pro != null && pro.isActive) RevenueCatProducts.entitlement: pro},
    verification: verification,
  ),
  const {},
  const [],
  const [],
  const [],
  '2026-11-01T00:00:00Z',
  'original',
  const {},
  requestDate,
  managementURL: managementUrl,
);

rc.Package package(
  String id,
  rc.PackageType type, {
  double price = 2.99,
  String label = '€2.99',
  String currency = 'EUR',
  String product = RevenueCatProducts.appleMonthly,
  rc.ProductCategory? category = rc.ProductCategory.subscription,
}) => rc.Package(
  id,
  type,
  rc.StoreProduct(
    product,
    'Billfern Pro',
    'Billfern Pro',
    price,
    label,
    currency,
    productCategory: category,
  ),
  const rc.PresentedOfferingContext('default', null, null),
);

rc.Offerings offeringsOf({rc.Package? monthly, rc.Package? annual}) {
  final offering = rc.Offering(
    'default',
    'Standard',
    const {},
    [?monthly, ?annual],
    monthly: monthly,
    annual: annual,
  );
  return rc.Offerings({'default': offering}, current: offering);
}

/// Scriptable [RevenueCatSdk]: per-App-User-ID customers, failure
/// injection, held calls and pushed updates.
class FakeRevenueCatSdk implements RevenueCatSdk {
  final List<String> log = [];
  String? configuredKey;
  String? appUser;
  int anonymousCount = 0;

  final Map<String, rc.CustomerInfo> customers = {};
  rc.Offerings current = offeringsOf();
  rc.PurchaseResult Function(rc.Package package, String appUser)? onPurchase;
  rc.CustomerInfo Function(String appUser)? onRestore;
  PlatformException? failConfigure;
  PlatformException? failCustomerInfo;
  PlatformException? failOfferings;
  PlatformException? failPurchase;
  PlatformException? failRestore;
  Completer<void>? holdCustomerInfo;
  Completer<void>? holdPurchase;

  final List<void Function(rc.CustomerInfo)> _listeners = [];

  int calls(String name) => log.where((e) => e == name).length;

  rc.CustomerInfo infoFor(String user) => customers[user] ?? customer(null);

  void push(rc.CustomerInfo info) {
    for (final listener in _listeners) {
      listener(info);
    }
  }

  @override
  Future<void> configure(String apiKey, {String? appUserId}) async {
    log.add('configure');
    if (failConfigure case final error?) throw error;
    configuredKey = apiKey;
    appUser = appUserId ?? '\$RCAnonymousID:${anonymousCount++}';
  }

  @override
  Future<String> appUserId() async => appUser!;

  @override
  Future<rc.LogInResult> logIn(String appUserId) async {
    log.add('logIn');
    appUser = appUserId;
    return rc.LogInResult(created: false, customerInfo: infoFor(appUserId));
  }

  @override
  Future<rc.CustomerInfo> customerInfo() async {
    log.add('customerInfo');
    final user = appUser!;
    if (holdCustomerInfo case final hold?) await hold.future;
    if (failCustomerInfo case final error?) throw error;
    return infoFor(user);
  }

  @override
  Future<void> invalidateCustomerInfoCache() async =>
      log.add('invalidateCustomerInfoCache');

  @override
  Future<rc.Offerings> offerings() async {
    log.add('offerings');
    if (failOfferings case final error?) throw error;
    return current;
  }

  @override
  Future<rc.PurchaseResult> purchasePackage(rc.Package package) async {
    log.add('purchase:${package.identifier}');
    final user = appUser!;
    if (holdPurchase case final hold?) await hold.future;
    if (failPurchase case final error?) throw error;
    final result = onPurchase?.call(package, user);
    if (result == null) {
      throw rcError(rc.PurchasesErrorCode.purchaseCancelledError);
    }
    return result;
  }

  @override
  Future<rc.CustomerInfo> restorePurchases() async {
    log.add('restore');
    if (failRestore case final error?) throw error;
    return onRestore?.call(appUser!) ?? infoFor(appUser!);
  }

  @override
  void addCustomerInfoListener(void Function(rc.CustomerInfo info) listener) =>
      _listeners.add(listener);
}

rc.PurchaseResult purchased(rc.CustomerInfo info) => rc.PurchaseResult(
  info,
  const rc.StoreTransaction('t1', RevenueCatProducts.appleYearly, ''),
);
