import 'package:flutter/foundation.dart';

/// How a Billfern Pro membership is billed.
enum BillingPeriod { monthly, yearly }

/// Where a membership was bought. `unknown` when the provider doesn't say.
enum PurchaseStore {
  appStore,
  playStore,

  /// RevenueCat's Test Store: simulated purchases, no store, no payment.
  testStore,
  unknown,
}

/// The store that sells Billfern Pro on this platform: the App Store on
/// Apple platforms, Google Play on Android. The wording names only this one.
enum StoreFamily {
  appStore,
  googlePlay;

  static StoreFamily forPlatform(TargetPlatform platform) =>
      platform == TargetPlatform.android ? googlePlay : appStore;
}

/// A payment problem the store reports for a membership that is still
/// active (the store's own billing grace period or billing retry). Not the
/// same as Billfern's offline grace period ([MembershipSource.offlineGrace]).
enum BillingIssue { none, storeGracePeriod, billingRetry }

/// Why a membership isn't active, as far as the provider told us.
enum InactiveReason {
  /// No Pro purchase was ever found for this identity.
  neverPurchased,

  /// The paid period ended without renewal.
  expired,

  /// The store refunded or revoked the purchase.
  revoked,
}

/// What the purchase provider **verified** about the `pro` entitlement at
/// one moment. Provider types never leave the data layer: adapters map
/// them to this.
@immutable
class EntitlementSnapshot {
  const EntitlementSnapshot.active({
    required this.period,
    this.store = PurchaseStore.unknown,
    required this.expiresAt,
    required this.willRenew,
    this.billingIssue = BillingIssue.none,
    this.isSandbox = false,
  }) : isActive = true,
       inactiveReason = null;

  const EntitlementSnapshot.inactive(InactiveReason reason, {this.expiresAt})
    : isActive = false,
      inactiveReason = reason,
      period = null,
      store = PurchaseStore.unknown,
      willRenew = false,
      billingIssue = BillingIssue.none,
      isSandbox = false;

  /// No `pro` entitlement has ever been bought.
  static const EntitlementSnapshot none = EntitlementSnapshot.inactive(
    InactiveReason.neverPurchased,
  );

  final bool isActive;
  final InactiveReason? inactiveReason;
  final BillingPeriod? period;
  final PurchaseStore store;

  /// When the paid period ends (UTC). Subscriptions always have one; when a
  /// provider gives none for an active entitlement, Billfern treats it as
  /// already due for re-verification (never as lifetime access).
  final DateTime? expiresAt;

  /// False once the customer turned off automatic renewal (cancelled, still
  /// paid until [expiresAt]).
  final bool willRenew;
  final BillingIssue billingIssue;

  /// True when the provider reports a sandbox (test) purchase: no real
  /// payment was made. Shown as such; never a production purchase.
  final bool isSandbox;

  @override
  bool operator ==(Object other) =>
      other is EntitlementSnapshot &&
      other.isSandbox == isSandbox &&
      other.isActive == isActive &&
      other.inactiveReason == inactiveReason &&
      other.period == period &&
      other.store == store &&
      other.expiresAt == expiresAt &&
      other.willRenew == willRenew &&
      other.billingIssue == billingIssue;

  @override
  int get hashCode => Object.hash(
    isActive,
    inactiveReason,
    period,
    store,
    expiresAt,
    willRenew,
    billingIssue,
    isSandbox,
  );

  @override
  String toString() => isActive
      ? 'EntitlementSnapshot.active($period, renews: $willRenew, '
            'issue: $billingIssue)'
      : 'EntitlementSnapshot.inactive($inactiveReason)';
}

/// Where the current Pro state comes from.
enum MembershipSource {
  /// Verified by the provider during this session.
  confirmed,

  /// The identity's last verification, still inside its paid period.
  cached,

  /// Billfern's own offline policy: the last verified paid period has
  /// ended, the provider couldn't be reached since, and fewer than seven
  /// days have passed (section 9.4 of the Phase 8 specification). Not the
  /// store's billing grace period.
  offlineGrace,
}

/// Why the membership state is unknown.
enum UnknownReason {
  /// Not loaded yet for this identity.
  loading,

  /// Never verified for this identity and the provider can't be reached.
  neverVerified,

  /// The last verified paid period (plus the offline grace) has ended and
  /// the provider couldn't confirm a renewal.
  verificationNeeded,
}

/// Why the active identity is on Free.
enum FreeReason {
  /// Verified: no Pro purchase.
  neverPurchased,

  /// Verified: the paid period ended.
  expired,

  /// Verified: refunded or revoked.
  revoked,

  /// This build can't make purchases (no provider configured).
  purchasesUnavailable,

  /// Using Billfern without an account: Billfern Pro belongs to a Billfern
  /// account, so a guest is on Free and is never looked up with the
  /// purchase provider (Phase 8 M3, the purchase-account requirement).
  accountRequired,
}

/// The one membership state of the active identity. Purchase activity
/// (purchasing, pending, restoring) is separate ([PurchaseActivity]) and
/// never changes this by itself.
@immutable
sealed class MembershipState {
  const MembershipState();

  /// Whether Pro features are available.
  bool get isPro;
}

/// Billfern Pro is active.
final class ProMembership extends MembershipState {
  const ProMembership({
    required this.source,
    required this.period,
    this.store = PurchaseStore.unknown,
    required this.expiresAt,
    required this.willRenew,
    this.billingIssue = BillingIssue.none,
    this.graceEndsAt,
    this.isSandbox = false,
  });

  final MembershipSource source;
  final BillingPeriod? period;
  final PurchaseStore store;
  final DateTime? expiresAt;

  /// False: cancelled, still active until [expiresAt].
  final bool willRenew;
  final BillingIssue billingIssue;

  /// End of Billfern's offline grace; only for [MembershipSource.offlineGrace].
  final DateTime? graceEndsAt;

  /// A sandbox or Test Store purchase (no real payment); labelled in the UI.
  final bool isSandbox;

  bool get isCancelled => !willRenew;

  @override
  bool get isPro => true;

  @override
  bool operator ==(Object other) =>
      other is ProMembership &&
      other.source == source &&
      other.period == period &&
      other.store == store &&
      other.expiresAt == expiresAt &&
      other.willRenew == willRenew &&
      other.billingIssue == billingIssue &&
      other.graceEndsAt == graceEndsAt &&
      other.isSandbox == isSandbox;

  @override
  int get hashCode => Object.hash(
    source,
    period,
    store,
    expiresAt,
    willRenew,
    billingIssue,
    graceEndsAt,
    isSandbox,
  );

  @override
  String toString() => 'ProMembership($source, $period)';
}

/// Billfern Free.
final class FreeMembership extends MembershipState {
  const FreeMembership(this.reason, {this.endedAt});

  final FreeReason reason;

  /// When a previous paid period ended, if known.
  final DateTime? endedAt;

  @override
  bool get isPro => false;

  @override
  bool operator ==(Object other) =>
      other is FreeMembership &&
      other.reason == reason &&
      other.endedAt == endedAt;

  @override
  int get hashCode => Object.hash(reason, endedAt);

  @override
  String toString() => 'FreeMembership($reason)';
}

/// Not known: free features work, Pro-only actions wait for verification.
final class UnknownMembership extends MembershipState {
  const UnknownMembership(this.reason);

  final UnknownReason reason;

  @override
  bool get isPro => false;

  @override
  bool operator ==(Object other) =>
      other is UnknownMembership && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'UnknownMembership($reason)';
}

/// Why a purchase or restore didn't complete.
enum PurchaseFailure {
  network,
  storeUnavailable,
  notAllowed,
  productUnavailable,
  alreadyOwned,
  purchasesUnavailable,

  /// The action needs a signed-in Billfern account (guests).
  accountRequired,

  /// The store purchase is already linked to a different Billfern account
  /// and is never transferred silently (case 7 of section 9.5).
  ownedByAnotherAccount,

  /// The provider's answer failed its signature check; nothing is
  /// unlocked from it.
  verificationFailed,
  unknown,
}

/// What a purchase operation is doing. Never a source of Pro access.
enum PurchaseActivityKind { idle, purchasing, pending, restoring, failed }

/// The latest purchase or restore operation for the active identity.
@immutable
class PurchaseActivity {
  const PurchaseActivity._(this.kind, {this.failure, this.lastRestore});

  static const PurchaseActivity idle = PurchaseActivity._(
    PurchaseActivityKind.idle,
  );
  static const PurchaseActivity purchasing = PurchaseActivity._(
    PurchaseActivityKind.purchasing,
  );
  static const PurchaseActivity restoring = PurchaseActivity._(
    PurchaseActivityKind.restoring,
  );

  /// The store accepted the purchase but it isn't paid yet (Ask to Buy,
  /// slow payment methods). Pro isn't unlocked.
  static const PurchaseActivity pending = PurchaseActivity._(
    PurchaseActivityKind.pending,
  );

  const PurchaseActivity.failed(PurchaseFailure failure)
    : this._(PurchaseActivityKind.failed, failure: failure);

  const PurchaseActivity.restored(RestoreOutcome outcome)
    : this._(PurchaseActivityKind.idle, lastRestore: outcome);

  final PurchaseActivityKind kind;
  final PurchaseFailure? failure;

  /// The result of the last finished restore, for the membership screen.
  final RestoreOutcome? lastRestore;

  bool get isBusy =>
      kind == PurchaseActivityKind.purchasing ||
      kind == PurchaseActivityKind.restoring;

  @override
  bool operator ==(Object other) =>
      other is PurchaseActivity &&
      other.kind == kind &&
      other.failure == failure &&
      other.lastRestore == lastRestore;

  @override
  int get hashCode => Object.hash(kind, failure, lastRestore);

  @override
  String toString() => 'PurchaseActivity($kind, $failure, $lastRestore)';
}

/// What a finished restore found.
enum RestoreOutcome { restored, nothingToRestore }

/// Whether the provider could be reached on the last attempt.
enum VerificationStatus { idle, refreshing, failed }
