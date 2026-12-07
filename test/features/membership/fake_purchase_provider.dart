import 'dart:async';

import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';

/// Scriptable [PurchaseProvider] for tests: per-identity customers,
/// failure injection, held (slow) answers, scripted purchases and pushed
/// updates. Answers are always for the identity active when the call
/// started, as a real provider's would be.
class FakePurchaseProvider implements PurchaseProvider {
  FakePurchaseProvider({this.available = true, this.serverTime});

  bool available;

  /// The provider's server time for each answer (`null`: none given).
  DateTime? serverTime;

  /// When the provider's server produced each answer (`null`: not given).
  DateTime? observedAt;

  /// Verified entitlement per identity (missing: never purchased).
  final Map<PurchaseIdentity, EntitlementSnapshot> customers = {};

  PurchaseIdentity identity = PurchaseIdentity.anonymous;

  final List<String> log = [];

  PurchaseFailure? failInitialize;
  PurchaseFailure? failIdentify;
  PurchaseFailure? failCustomerInfo;
  PurchaseFailure? failPurchase;
  PurchaseFailure? failRestore;
  PurchaseFailure? failOffers;

  /// When set, `customerInfo` waits for it before answering.
  Completer<void>? holdCustomerInfo;

  /// When set, `purchase` waits for it before answering.
  Completer<void>? holdPurchase;

  /// What the next `purchase` returns (default: cancelled).
  PurchaseResult Function(PurchaseIdentity identity)? onPurchase;

  List<MembershipOffer> offerList = const [];
  Uri? management;

  final StreamController<CustomerInfo> _updates = StreamController.broadcast();

  int calls(String name) => log.where((entry) => entry == name).length;

  /// Pushes a verified update (renewal, expiry, refund).
  void push(EntitlementSnapshot pro, {DateTime? observedAt}) => _updates.add(
    CustomerInfo(
      pro: pro,
      serverTime: serverTime,
      observedAt: observedAt ?? this.observedAt,
    ),
  );

  CustomerInfo infoFor(PurchaseIdentity who) => CustomerInfo(
    pro: customers[who] ?? EntitlementSnapshot.none,
    serverTime: serverTime,
    observedAt: observedAt,
  );

  Never _throw(PurchaseFailure failure) =>
      throw PurchaseProviderException(failure);

  @override
  bool get isAvailable => available;

  /// Lets tests show the development-preview presentation.
  bool developmentPreview = false;

  @override
  bool get isDevelopmentPreview => developmentPreview;

  /// Simulates RevenueCat's account requirement (guests never looked up).
  bool accountRequired = false;

  @override
  bool get requiresAccount => accountRequired;

  BillingEnvironment billingEnvironment = BillingEnvironment.store;

  @override
  BillingEnvironment get environment => developmentPreview
      ? BillingEnvironment.developmentPreview
      : billingEnvironment;

  @override
  Future<void> initialize() async {
    log.add('initialize');
    if (failInitialize != null) _throw(failInitialize!);
  }

  @override
  Future<void> identify(PurchaseIdentity identity) async {
    log.add('identify');
    if (failIdentify != null) _throw(failIdentify!);
    this.identity = identity;
  }

  @override
  Future<CustomerInfo> customerInfo({bool refresh = false}) async {
    log.add('customerInfo');
    final who = identity;
    final hold = holdCustomerInfo;
    if (hold != null) await hold.future;
    if (failCustomerInfo != null) _throw(failCustomerInfo!);
    return infoFor(who);
  }

  @override
  Future<List<MembershipOffer>> offers() async {
    log.add('offers');
    if (failOffers != null) _throw(failOffers!);
    return offerList;
  }

  @override
  Future<PurchaseResult> purchase(String offerId) async {
    log.add('purchase');
    final hold = holdPurchase;
    if (hold != null) await hold.future;
    if (failPurchase != null) _throw(failPurchase!);
    return onPurchase?.call(identity) ?? const PurchaseCancelled();
  }

  @override
  Future<CustomerInfo> restore() async {
    log.add('restore');
    if (failRestore != null) _throw(failRestore!);
    return infoFor(identity);
  }

  @override
  Stream<CustomerInfo> get updates => _updates.stream;

  @override
  Future<Uri?> managementUrl() async => management;

  Future<void> close() => _updates.close();
}

/// An active `pro` entitlement.
EntitlementSnapshot activePro({
  BillingPeriod period = BillingPeriod.monthly,
  required DateTime expiresAt,
  bool willRenew = true,
  BillingIssue billingIssue = BillingIssue.none,
  PurchaseStore store = PurchaseStore.appStore,
}) => EntitlementSnapshot.active(
  period: period,
  store: store,
  expiresAt: expiresAt,
  willRenew: willRenew,
  billingIssue: billingIssue,
);
