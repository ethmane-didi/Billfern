import 'package:purchases_flutter/purchases_flutter.dart' as rc;

import '../../domain/membership.dart';
import '../purchase_provider.dart';
import 'revenuecat_config.dart';

/// Pure translation from RevenueCat's types to Billfern's. RevenueCat
/// types never leave the data layer.
abstract final class RevenueCatMapping {
  /// The `pro` entitlement as Billfern's verified snapshot.
  ///
  /// Throws [PurchaseProviderException] with
  /// [PurchaseFailure.verificationFailed] when RevenueCat reports a failed
  /// signature check (nothing is unlocked from such an answer).
  ///
  /// RevenueCat's Flutter `EntitlementInfo` doesn't tell a refund from an
  /// ordinary expiry, so an inactive entitlement that once existed maps to
  /// [InactiveReason.expired]; either way it is Free and is never
  /// overridden by Billfern's offline grace.
  static EntitlementSnapshot snapshot(rc.CustomerInfo info) {
    if (info.entitlements.verification == rc.VerificationResult.failed) {
      throw const PurchaseProviderException(PurchaseFailure.verificationFailed);
    }
    final pro = info.entitlements.all[RevenueCatProducts.entitlement];
    if (pro == null) return EntitlementSnapshot.none;
    if (pro.verification == rc.VerificationResult.failed) {
      throw const PurchaseProviderException(PurchaseFailure.verificationFailed);
    }
    final expiresAt = date(pro.expirationDate);
    if (!pro.isActive) {
      return EntitlementSnapshot.inactive(
        InactiveReason.expired,
        expiresAt: expiresAt,
      );
    }
    return EntitlementSnapshot.active(
      period: period(pro.productIdentifier, pro.productPlanIdentifier),
      store: store(pro.store),
      expiresAt: expiresAt,
      willRenew: pro.willRenew,
      // Still active with a billing problem: the store's grace period.
      billingIssue: pro.billingIssueDetectedAt == null
          ? BillingIssue.none
          : BillingIssue.storeGracePeriod,
      isSandbox: pro.isSandbox || pro.store == rc.Store.testStore,
    );
  }

  /// The plan of a known Billfern product, or `null` (left out, never
  /// guessed).
  static BillingPeriod? period(String productId, String? planId) {
    switch (productId) {
      case RevenueCatProducts.appleMonthly:
        return BillingPeriod.monthly;
      case RevenueCatProducts.appleYearly:
        return BillingPeriod.yearly;
    }
    // Google reports the subscription id, sometimes as "id:basePlan".
    final parts = productId.split(':');
    if (parts.first != RevenueCatProducts.googleSubscription) return null;
    final plan = planId ?? (parts.length == 2 ? parts[1] : null);
    return switch (plan) {
      RevenueCatProducts.googleMonthlyPlan => BillingPeriod.monthly,
      RevenueCatProducts.googleYearlyPlan => BillingPeriod.yearly,
      _ => null,
    };
  }

  static PurchaseStore store(rc.Store store) => switch (store) {
    rc.Store.appStore || rc.Store.macAppStore => PurchaseStore.appStore,
    rc.Store.playStore => PurchaseStore.playStore,
    rc.Store.testStore => PurchaseStore.testStore,
    _ => PurchaseStore.unknown,
  };

  static DateTime? date(String? raw) =>
      raw == null ? null : DateTime.tryParse(raw)?.toUtc();

  /// The monthly and yearly plans of the current offering, exactly as the
  /// store priced them. Packages without a usable price or currency are
  /// skipped (never shown with an invented price).
  static List<(MembershipOffer, rc.Package)> offers(rc.Offerings offerings) {
    final offering = offerings.current;
    if (offering == null) return const [];
    return [
      for (final (package, period) in [
        (offering.monthly, BillingPeriod.monthly),
        (offering.annual, BillingPeriod.yearly),
      ])
        if (package != null)
          if (offer(package, period) case final offer?) (offer, package),
    ];
  }

  /// [package] as an offer, or `null` when its product can't be shown
  /// honestly.
  static MembershipOffer? offer(rc.Package package, BillingPeriod period) {
    final product = package.storeProduct;
    final micros = (product.price * 1000000).round();
    final code = product.currencyCode.toUpperCase();
    if (micros <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(code)) return null;
    if (product.priceString.trim().isEmpty) return null;
    if (product.productCategory == rc.ProductCategory.nonSubscription) {
      return null;
    }
    return MembershipOffer(
      id: package.identifier,
      period: period,
      priceLabel: product.priceString,
      priceMicros: micros,
      currencyCode: code,
    );
  }

  /// RevenueCat's error code as Billfern's failure.
  static PurchaseFailure failure(rc.PurchasesErrorCode code) => switch (code) {
    rc.PurchasesErrorCode.networkError ||
    rc.PurchasesErrorCode.offlineConnectionError ||
    rc.PurchasesErrorCode.productRequestTimeout => PurchaseFailure.network,
    rc.PurchasesErrorCode.storeProblemError ||
    rc.PurchasesErrorCode.unexpectedBackendResponseError ||
    rc.PurchasesErrorCode.unknownBackendError ||
    rc.PurchasesErrorCode.apiEndpointBlocked ||
    rc.PurchasesErrorCode.customerInfoError ||
    rc.PurchasesErrorCode.testStoreSimulatedPurchaseError =>
      PurchaseFailure.storeUnavailable,
    rc.PurchasesErrorCode.purchaseNotAllowedError ||
    rc.PurchasesErrorCode.insufficientPermissionsError =>
      PurchaseFailure.notAllowed,
    rc.PurchasesErrorCode.productNotAvailableForPurchaseError ||
    rc.PurchasesErrorCode.purchaseInvalidError ||
    rc.PurchasesErrorCode.ineligibleError => PurchaseFailure.productUnavailable,
    rc.PurchasesErrorCode.productAlreadyPurchasedError =>
      PurchaseFailure.alreadyOwned,
    rc.PurchasesErrorCode.receiptAlreadyInUseError ||
    rc.PurchasesErrorCode.receiptInUseByOtherSubscriberError ||
    rc.PurchasesErrorCode.purchaseBelongsToOtherUser =>
      PurchaseFailure.ownedByAnotherAccount,
    rc.PurchasesErrorCode.configurationError ||
    rc.PurchasesErrorCode.invalidCredentialsError ||
    rc.PurchasesErrorCode.unsupportedError =>
      PurchaseFailure.purchasesUnavailable,
    rc.PurchasesErrorCode.signatureVerificationFailed =>
      PurchaseFailure.verificationFailed,
    _ => PurchaseFailure.unknown,
  };
}
