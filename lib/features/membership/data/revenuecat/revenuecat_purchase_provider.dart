import 'dart:async';

import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

import '../../domain/membership.dart';
import '../purchase_provider.dart';
import 'revenuecat_config.dart';
import 'revenuecat_mapping.dart';
import 'revenuecat_sdk.dart';

/// Billfern Pro through RevenueCat (Phase 8 M3).
///
/// **Purchase identity** (specification section 9.5, M3 refinement):
/// - Billfern Pro belongs to a signed-in Billfern account. The App User ID
///   is the Supabase user id (a random UUID); never an email, a name, a
///   device identifier or a token. Nothing else is sent to RevenueCat
///   (no attributes).
/// - Guests are never looked up: [identify] with the anonymous identity
///   makes no SDK call, and [customerInfo], [purchase] and [restore]
///   refuse with [PurchaseFailure.accountRequired].
/// - The SDK is configured lazily: with the account's id on the first
///   identification, or (only when a guest opens the plans screen) without
///   one, so prices can be shown. Accounts switch with `logIn`; `logOut`
///   is never called (it would create anonymous customers), so a signed-out
///   device keeps the last account's SDK identity and simply stops asking.
/// - Before every purchase or restore the SDK's current App User ID must
///   equal the expected account, so nothing is bought or restored for the
///   wrong account. Pushed updates are re-checked the same way.
///
/// **Verification:** Pro only ever comes from RevenueCat's `pro`
/// entitlement. A failed signature check unlocks nothing. An entitlement
/// reported active whose expiry has already passed on this device (a
/// stale answer from the SDK's own cache) is treated as "couldn't verify",
/// so Billfern's offline policy (section 9.4) decides instead.
/// RevenueCat's `requestDate` is not used as trusted time, because it can
/// come from that cache; it is passed on as [CustomerInfo.observedAt] so
/// an older (cached) answer never replaces a newer one and a cached answer
/// is shown as cached, not as a fresh confirmation (M4).
class RevenueCatPurchaseProvider implements PurchaseProvider {
  RevenueCatPurchaseProvider(
    this._config, {
    this.sdk = const PluginRevenueCatSdk(),
    this.clock = DateTime.now,
    Uri? Function(PurchaseStore store)? managementFallback,
  }) : _managementFallback = managementFallback ?? defaultManagement;

  final RevenueCatConfigured _config;
  final RevenueCatSdk sdk;
  final DateTime Function() clock;
  final Uri? Function(PurchaseStore store) _managementFallback;

  final StreamController<CustomerInfo> _updates = StreamController.broadcast();
  final Map<String, rc.Package> _packages = {};

  /// The configuration in flight or done (configure runs once per process).
  Future<void>? _configured;
  bool _listening = false;
  PurchaseIdentity _identity = PurchaseIdentity.anonymous;

  /// Bumped on every identification, so an answer that was in flight
  /// across one is dropped.
  int _epoch = 0;
  String? _lastManagementUrl;
  PurchaseStore _lastStore = PurchaseStore.unknown;

  /// The stores' own subscription pages, when RevenueCat gives no link.
  static Uri? defaultManagement(PurchaseStore store) => switch (store) {
    PurchaseStore.appStore => Uri.parse(
      'https://apps.apple.com/account/subscriptions',
    ),
    PurchaseStore.playStore => Uri.parse(
      'https://play.google.com/store/account/subscriptions'
      '?package=com.billfern.app',
    ),
    PurchaseStore.testStore || PurchaseStore.unknown => null,
  };

  @override
  bool get isAvailable => true;

  @override
  bool get isDevelopmentPreview => false;

  @override
  bool get requiresAccount => true;

  @override
  BillingEnvironment get environment =>
      _config.kind == RevenueCatKeyKind.testStore
      ? BillingEnvironment.testStore
      : BillingEnvironment.store;

  /// Nothing happens at start-up: the SDK is configured on first use.
  @override
  Future<void> initialize() async {}

  @override
  Future<void> identify(PurchaseIdentity identity) async {
    _epoch++;
    _identity = identity;
    final userId = identity.userId;
    if (userId == null) return; // Guests are never looked up.
    await _guard(() async {
      final configured = _configured;
      if (configured == null) {
        await _configure(userId);
      } else {
        await configured;
        if (await sdk.appUserId() != userId) await sdk.logIn(userId);
      }
    });
  }

  Future<void> _configure(String? userId) {
    final future = sdk.configure(_config.apiKey, appUserId: userId);
    _configured = future;
    // A failed configuration can be retried on the next call.
    return future.then(
      (_) => _listen(),
      onError: (Object error) {
        _configured = null;
        throw error;
      },
    );
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    sdk.addCustomerInfoListener((info) => unawaited(_onUpdate(info)));
  }

  Future<void> _onUpdate(rc.CustomerInfo info) async {
    final epoch = _epoch;
    final userId = _identity.userId;
    if (userId == null) return;
    try {
      if (await sdk.appUserId() != userId || epoch != _epoch) return;
      final pro = _verified(info);
      if (epoch == _epoch) _updates.add(_info(info, pro));
    } on Object {
      // An unverifiable update is ignored; the next refresh decides.
    }
  }

  /// The account whose purchases may be read, after checking that the SDK
  /// is identified as that account.
  Future<int> _requireAccount() async {
    final userId = _identity.userId;
    if (userId == null) {
      throw const PurchaseProviderException(PurchaseFailure.accountRequired);
    }
    final epoch = _epoch;
    final configured = _configured;
    if (configured == null) {
      // Identification (configuration) failed earlier; it is retried on
      // the next refresh.
      throw const PurchaseProviderException(PurchaseFailure.storeUnavailable);
    }
    await configured;
    if (await sdk.appUserId() != userId || epoch != _epoch) {
      throw const PurchaseProviderException(PurchaseFailure.accountRequired);
    }
    return epoch;
  }

  void _checkEpoch(int epoch) {
    if (epoch != _epoch) {
      throw const PurchaseProviderException(PurchaseFailure.accountRequired);
    }
  }

  @override
  Future<CustomerInfo> customerInfo({bool refresh = false}) => _guard(() async {
    final epoch = await _requireAccount();
    if (refresh) await sdk.invalidateCustomerInfoCache();
    final info = await sdk.customerInfo();
    _checkEpoch(epoch);
    return _info(info, _verified(info));
  });

  /// The answer for Billfern, stamped with RevenueCat's `requestDate`
  /// (when RevenueCat's server produced it; it may come from the SDK's
  /// cache, so it is never used as trusted time).
  static CustomerInfo _info(rc.CustomerInfo info, EntitlementSnapshot pro) =>
      CustomerInfo(
        pro: pro,
        observedAt: RevenueCatMapping.date(info.requestDate),
      );

  /// [info]'s `pro` entitlement, refusing a stale "active" answer.
  EntitlementSnapshot _verified(rc.CustomerInfo info) {
    final pro = RevenueCatMapping.snapshot(info);
    _lastManagementUrl = info.managementURL;
    _lastStore = pro.store;
    final expiresAt = pro.expiresAt;
    if (pro.isActive &&
        expiresAt != null &&
        !clock().toUtc().isBefore(expiresAt)) {
      throw const PurchaseProviderException(PurchaseFailure.storeUnavailable);
    }
    return pro;
  }

  @override
  Future<List<MembershipOffer>> offers() => _guard(() async {
    // Prices may be shown to a guest: configure without an id if nothing
    // configured the SDK yet (this creates RevenueCat's anonymous id, only
    // because the plans screen was opened).
    final configured = _configured ?? _configure(_identity.userId);
    await configured;
    final offers = RevenueCatMapping.offers(await sdk.offerings());
    _packages
      ..clear()
      ..addEntries(offers.map((entry) => MapEntry(entry.$1.id, entry.$2)));
    return [for (final (offer, _) in offers) offer];
  });

  @override
  Future<PurchaseResult> purchase(String offerId) async {
    try {
      final epoch = await _requireAccount();
      var package = _packages[offerId];
      if (package == null) {
        await offers();
        package = _packages[offerId];
      }
      if (package == null) {
        throw const PurchaseProviderException(
          PurchaseFailure.productUnavailable,
        );
      }
      _checkEpoch(epoch);
      final result = await sdk.purchasePackage(package);
      _checkEpoch(epoch);
      // Completed by the store; Pro only if the entitlement says so.
      final info = result.customerInfo;
      return PurchaseCompleted(_info(info, _verified(info)));
    } on PlatformException catch (error) {
      return switch (rc.PurchasesErrorHelper.getErrorCode(error)) {
        rc.PurchasesErrorCode.purchaseCancelledError =>
          const PurchaseCancelled(),
        rc.PurchasesErrorCode.paymentPendingError => const PurchasePending(),
        final code => throw PurchaseProviderException(
          RevenueCatMapping.failure(code),
        ),
      };
    }
  }

  @override
  Future<CustomerInfo> restore() => _guard(() async {
    final epoch = await _requireAccount();
    final info = await sdk.restorePurchases();
    _checkEpoch(epoch);
    return _info(info, _verified(info));
  });

  @override
  Stream<CustomerInfo> get updates => _updates.stream;

  @override
  Future<Uri?> managementUrl() async {
    final raw = _lastManagementUrl;
    final uri = raw == null ? null : Uri.tryParse(raw);
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
      return uri;
    }
    return _managementFallback(_lastStore);
  }

  /// Runs [action], turning plugin errors into [PurchaseProviderException]
  /// (never a platform message).
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PurchaseProviderException {
      rethrow;
    } on PlatformException catch (error) {
      throw PurchaseProviderException(
        RevenueCatMapping.failure(rc.PurchasesErrorHelper.getErrorCode(error)),
      );
    } on Object {
      throw const PurchaseProviderException(PurchaseFailure.unknown);
    }
  }
}
