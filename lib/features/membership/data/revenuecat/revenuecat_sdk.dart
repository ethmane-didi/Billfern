import 'package:purchases_flutter/purchases_flutter.dart' as rc;

/// The part of the RevenueCat SDK Billfern uses. The plugin's API is
/// static; this seam lets tests drive `RevenueCatPurchaseProvider` with a
/// fake. Every method may throw the plugin's `PlatformException`.
abstract interface class RevenueCatSdk {
  /// Configures the SDK once per process. [appUserId] `null` makes the SDK
  /// use its own anonymous id (only ever done to show prices to a guest).
  Future<void> configure(String apiKey, {String? appUserId});

  Future<String> appUserId();

  Future<rc.LogInResult> logIn(String appUserId);

  Future<rc.CustomerInfo> customerInfo();

  Future<void> invalidateCustomerInfoCache();

  Future<rc.Offerings> offerings();

  Future<rc.PurchaseResult> purchasePackage(rc.Package package);

  Future<rc.CustomerInfo> restorePurchases();

  void addCustomerInfoListener(void Function(rc.CustomerInfo info) listener);
}

/// The real SDK (iOS and Android).
class PluginRevenueCatSdk implements RevenueCatSdk {
  const PluginRevenueCatSdk();

  @override
  Future<void> configure(String apiKey, {String? appUserId}) async {
    // Errors only: the SDK's debug logs can include customer ids.
    await rc.Purchases.setLogLevel(rc.LogLevel.error);
    final configuration = rc.PurchasesConfiguration(apiKey)
      ..appUserID = appUserId;
    await rc.Purchases.configure(configuration);
  }

  @override
  Future<String> appUserId() => rc.Purchases.appUserID;

  @override
  Future<rc.LogInResult> logIn(String appUserId) =>
      rc.Purchases.logIn(appUserId);

  @override
  Future<rc.CustomerInfo> customerInfo() => rc.Purchases.getCustomerInfo();

  @override
  Future<void> invalidateCustomerInfoCache() =>
      rc.Purchases.invalidateCustomerInfoCache();

  @override
  Future<rc.Offerings> offerings() => rc.Purchases.getOfferings();

  @override
  Future<rc.PurchaseResult> purchasePackage(rc.Package package) =>
      rc.Purchases.purchase(rc.PurchaseParams.package(package));

  @override
  Future<rc.CustomerInfo> restorePurchases() => rc.Purchases.restorePurchases();

  @override
  void addCustomerInfoListener(void Function(rc.CustomerInfo info) listener) =>
      rc.Purchases.addCustomerInfoUpdateListener(listener);
}
