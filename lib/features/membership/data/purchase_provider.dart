import 'package:flutter/foundation.dart';

import '../domain/membership.dart';

/// Whose purchases the provider should report. Accounts use the Supabase
/// user id (a random UUID, never an email or a name); guests use the
/// provider's anonymous identity.
@immutable
class PurchaseIdentity {
  const PurchaseIdentity._(this.userId);

  static const PurchaseIdentity anonymous = PurchaseIdentity._(null);

  factory PurchaseIdentity.account(String userId) {
    if (!RegExp(r'^[0-9a-f-]{8,64}$').hasMatch(userId)) {
      throw ArgumentError.value('<hidden>', 'userId', 'Not a user id');
    }
    return PurchaseIdentity._(userId);
  }

  /// The App User ID for accounts; `null` for the anonymous guest.
  final String? userId;

  bool get isAnonymous => userId == null;

  @override
  bool operator ==(Object other) =>
      other is PurchaseIdentity && other.userId == userId;

  @override
  int get hashCode => userId.hashCode;

  /// Never prints the id.
  @override
  String toString() =>
      isAnonymous ? 'PurchaseIdentity.anonymous' : 'PurchaseIdentity(account)';
}

/// What the provider verified for the current identity.
@immutable
class CustomerInfo {
  const CustomerInfo({required this.pro, this.serverTime, this.observedAt});

  /// The `pro` entitlement (inactive when none was ever bought).
  final EntitlementSnapshot pro;

  /// The provider's server time for this answer, when it gives one. Used
  /// as trusted time for the offline policy.
  final DateTime? serverTime;

  /// When the provider's server produced this answer (RevenueCat's
  /// `requestDate`), if known. The answer may have been replayed from the
  /// provider's own cache, so this is **never trusted time**: it only
  /// orders answers (an older one never replaces a newer one) and tells a
  /// fresh answer from a cached one (M4, section 9.4).
  final DateTime? observedAt;

  @override
  bool operator ==(Object other) =>
      other is CustomerInfo &&
      other.pro == pro &&
      other.serverTime == serverTime &&
      other.observedAt == observedAt;

  @override
  int get hashCode => Object.hash(pro, serverTime, observedAt);
}

/// One purchasable plan from the store, exactly as the store describes it.
/// Prices are never hard-coded in Billfern.
@immutable
class MembershipOffer {
  const MembershipOffer({
    required this.id,
    required this.period,
    required this.priceLabel,
    required this.priceMicros,
    required this.currencyCode,
  });

  /// The provider's package identifier.
  final String id;
  final BillingPeriod period;

  /// The store's localized price ("€2.99").
  final String priceLabel;

  /// The price in millionths of the currency's unit.
  final int priceMicros;
  final String currencyCode;

  @override
  bool operator ==(Object other) =>
      other is MembershipOffer &&
      other.id == id &&
      other.period == period &&
      other.priceLabel == priceLabel &&
      other.priceMicros == priceMicros &&
      other.currencyCode == currencyCode;

  @override
  int get hashCode =>
      Object.hash(id, period, priceLabel, priceMicros, currencyCode);
}

/// How a purchase ended.
sealed class PurchaseResult {
  const PurchaseResult();
}

/// The store completed the purchase; [info] is what the provider verified
/// afterwards (Pro only if its `pro` entitlement is active).
final class PurchaseCompleted extends PurchaseResult {
  const PurchaseCompleted(this.info);

  final CustomerInfo info;
}

/// Accepted but not paid yet (Ask to Buy, slow payment methods).
final class PurchasePending extends PurchaseResult {
  const PurchasePending();
}

/// The user closed the store sheet. Not an error.
final class PurchaseCancelled extends PurchaseResult {
  const PurchaseCancelled();
}

/// A provider or store error. Never carries platform messages.
class PurchaseProviderException implements Exception {
  const PurchaseProviderException(this.failure);

  final PurchaseFailure failure;

  @override
  String toString() => 'PurchaseProviderException($failure)';
}

/// Which billing system a provider talks to. The UI labels everything
/// that isn't a real store purchase.
enum BillingEnvironment {
  /// No provider in this build: nothing can be bought.
  unavailable,

  /// `PreviewPurchaseProvider`: simulated in the app (debug and profile
  /// builds only).
  developmentPreview,

  /// RevenueCat Test Store: simulated by RevenueCat (debug builds only).
  testStore,

  /// The App Store or Google Play through RevenueCat. Whether a given
  /// purchase was a sandbox purchase comes from the provider
  /// (`EntitlementSnapshot.isSandbox`), never from the build.
  store,
}

/// The purchase system (RevenueCat in M3). Billfern never trusts a local
/// flag: Pro comes only from [CustomerInfo] this returns. Every method may
/// throw [PurchaseProviderException].
abstract interface class PurchaseProvider {
  /// False when this build can't make purchases (no provider configured).
  bool get isAvailable;

  /// True only for the development preview provider: nothing it reports is
  /// a real purchase, and the UI says so. Always false in release builds.
  bool get isDevelopmentPreview;

  /// The billing system behind this provider.
  BillingEnvironment get environment;

  /// True when purchases and restores belong to a signed-in Billfern
  /// account (RevenueCat in M3): guests are on Free, are never looked up
  /// with the provider, and are asked to sign in before buying.
  bool get requiresAccount;

  /// Prepares the provider. Safe to call more than once.
  Future<void> initialize();

  /// Switches the identity purchases are reported for. Callers serialize
  /// identity changes and ignore any answer that arrives for an earlier
  /// identity.
  Future<void> identify(PurchaseIdentity identity);

  /// The current verified information; [refresh] bypasses the provider's
  /// own cache.
  Future<CustomerInfo> customerInfo({bool refresh = false});

  /// The plans currently offered (the store's real products and prices).
  Future<List<MembershipOffer>> offers();

  /// Starts the store purchase for [offerId]. The store's own sheet is the
  /// confirmation.
  Future<PurchaseResult> purchase(String offerId);

  /// Restores the store account's purchases for the current identity.
  Future<CustomerInfo> restore();

  /// Verified updates pushed by the provider (renewals, expiry, refunds).
  Stream<CustomerInfo> get updates;

  /// Where the customer manages the membership in the store, if known.
  Future<Uri?> managementUrl();
}

/// The default when no purchase system is configured: purchases aren't
/// available, so nobody
/// is ever Pro and no purchase can succeed. Never fabricates a membership.
class UnavailablePurchaseProvider implements PurchaseProvider {
  const UnavailablePurchaseProvider();

  static const PurchaseProviderException _unavailable =
      PurchaseProviderException(PurchaseFailure.purchasesUnavailable);

  @override
  bool get isAvailable => false;

  @override
  bool get isDevelopmentPreview => false;

  @override
  BillingEnvironment get environment => BillingEnvironment.unavailable;

  @override
  bool get requiresAccount => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> identify(PurchaseIdentity identity) async {}

  @override
  Future<CustomerInfo> customerInfo({bool refresh = false}) =>
      Future.error(_unavailable);

  @override
  Future<List<MembershipOffer>> offers() async => const [];

  @override
  Future<PurchaseResult> purchase(String offerId) => Future.error(_unavailable);

  @override
  Future<CustomerInfo> restore() => Future.error(_unavailable);

  @override
  Stream<CustomerInfo> get updates => const Stream.empty();

  @override
  Future<Uri?> managementUrl() async => null;
}
