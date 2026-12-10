import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/utils/currency_formatter.dart';
import '../domain/membership.dart';
import '../domain/membership_savings.dart';
import 'purchase_provider.dart';

/// What the development preview does when "Continue" is tapped.
enum PurchasePreviewScenario { success, pending, cancel, error }

/// A **development-only** purchase provider for reviewing the membership
/// screens before real billing exists (Phase 8 M2).
///
/// - Enabled only by `--dart-define=BILLFERN_PURCHASE_PREVIEW=success|
///   pending|cancel|error`, and **never in release builds**
///   ([fromEnvironment] returns `null` when `kReleaseMode`).
/// - Its plans use the proposed launch prices (€2.99 a month, €19.99 a
///   year) as fixtures; the UI labels everything "Development preview".
/// - Nothing is charged, no receipt exists, and its state is held in
///   memory per identity for the running session only.
class PreviewPurchaseProvider implements PurchaseProvider {
  PreviewPurchaseProvider(
    this.scenario, {
    this.clock = DateTime.now,
    this.requiresAccount = false,
  });

  final PurchasePreviewScenario scenario;
  final DateTime Function() clock;
  final Map<PurchaseIdentity, EntitlementSnapshot> _customers = {};
  final StreamController<CustomerInfo> _updates = StreamController.broadcast();
  PurchaseIdentity _identity = PurchaseIdentity.anonymous;

  /// Fixture prices in micros (development only).
  static const int monthlyMicros = 2990000;
  static const int yearlyMicros = 19990000;
  static const String currencyCode = 'EUR';

  /// The configured preview, or `null` (always `null` in release builds).
  static PreviewPurchaseProvider? fromEnvironment() => kReleaseMode
      ? null
      : parse(
          const String.fromEnvironment('BILLFERN_PURCHASE_PREVIEW'),
          requiresAccount: const bool.fromEnvironment(
            'BILLFERN_PURCHASE_PREVIEW_ACCOUNT',
          ),
        );

  /// [raw] as a preview, or `null` when empty or unknown.
  static PreviewPurchaseProvider? parse(
    String raw, {
    DateTime Function() clock = DateTime.now,
    bool requiresAccount = false,
  }) {
    for (final scenario in PurchasePreviewScenario.values) {
      if (scenario.name == raw) {
        return PreviewPurchaseProvider(
          scenario,
          clock: clock,
          requiresAccount: requiresAccount,
        );
      }
    }
    return null;
  }

  @override
  bool get isAvailable => true;

  @override
  bool get isDevelopmentPreview => true;

  @override
  BillingEnvironment get environment => BillingEnvironment.developmentPreview;

  /// The preview simulates the account requirement too, so the guest
  /// sign-in flow can be reviewed (`BILLFERN_PURCHASE_PREVIEW_ACCOUNT=true`).
  @override
  final bool requiresAccount;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> identify(PurchaseIdentity identity) async =>
      _identity = identity;

  @override
  Future<CustomerInfo> customerInfo({bool refresh = false}) async =>
      CustomerInfo(pro: _customers[_identity] ?? EntitlementSnapshot.none);

  @override
  Future<List<MembershipOffer>> offers() async => [
    _offer('preview_monthly', BillingPeriod.monthly, monthlyMicros),
    _offer('preview_yearly', BillingPeriod.yearly, yearlyMicros),
  ];

  static MembershipOffer _offer(String id, BillingPeriod period, int micros) =>
      MembershipOffer(
        id: id,
        period: period,
        priceLabel: CurrencyFormatter.format(
          MembershipPricing.fromMicros(micros, currencyCode)!,
        ),
        priceMicros: micros,
        currencyCode: currencyCode,
      );

  @override
  Future<PurchaseResult> purchase(String offerId) async {
    switch (scenario) {
      case PurchasePreviewScenario.cancel:
        return const PurchaseCancelled();
      case PurchasePreviewScenario.pending:
        return const PurchasePending();
      case PurchasePreviewScenario.error:
        throw const PurchaseProviderException(PurchaseFailure.storeUnavailable);
      case PurchasePreviewScenario.success:
        final yearly = offerId == 'preview_yearly';
        final now = clock().toUtc();
        final snapshot = EntitlementSnapshot.active(
          period: yearly ? BillingPeriod.yearly : BillingPeriod.monthly,
          expiresAt: yearly
              ? DateTime.utc(now.year + 1, now.month, now.day)
              : DateTime.utc(now.year, now.month + 1, now.day),
          willRenew: true,
        );
        _customers[_identity] = snapshot;
        return PurchaseCompleted(CustomerInfo(pro: snapshot));
    }
  }

  @override
  Future<CustomerInfo> restore() => customerInfo();

  @override
  Stream<CustomerInfo> get updates => _updates.stream;

  @override
  Future<Uri?> managementUrl() async => null;
}
