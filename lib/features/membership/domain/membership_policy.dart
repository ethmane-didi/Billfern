import 'package:flutter/foundation.dart';

import 'membership.dart';

/// The last verification the provider gave for one identity, stored in
/// that identity's own file (never shared between identities).
@immutable
class VerificationRecord {
  const VerificationRecord({
    required this.snapshot,
    required this.verifiedAt,
    this.observedAt,
  });

  final EntitlementSnapshot snapshot;

  /// When it was verified (UTC): the provider's server time when it gives
  /// one, otherwise the device time.
  final DateTime verifiedAt;

  /// When the provider's server produced the answer
  /// ([CustomerInfo.observedAt]); `null` for providers that don't say and
  /// for records stored before M4. Orders answers only; never trusted time.
  final DateTime? observedAt;

  @override
  bool operator ==(Object other) =>
      other is VerificationRecord &&
      other.snapshot == snapshot &&
      other.verifiedAt == verifiedAt &&
      other.observedAt == observedAt;

  @override
  int get hashCode => Object.hash(snapshot, verifiedAt, observedAt);
}

/// Everything Billfern keeps about one identity's membership on this
/// device.
@immutable
class MembershipCache {
  const MembershipCache({this.verification, this.clockHighWater});

  static const MembershipCache empty = MembershipCache();

  final VerificationRecord? verification;

  /// The latest time this identity's membership was evaluated at (UTC).
  /// Time is never allowed to run backwards past it (section 9.4).
  final DateTime? clockHighWater;

  MembershipCache copyWith({
    VerificationRecord? verification,
    DateTime? clockHighWater,
  }) => MembershipCache(
    verification: verification ?? this.verification,
    clockHighWater: clockHighWater ?? this.clockHighWater,
  );

  @override
  bool operator ==(Object other) =>
      other is MembershipCache &&
      other.verification == verification &&
      other.clockHighWater == clockHighWater;

  @override
  int get hashCode => Object.hash(verification, clockHighWater);
}

/// Billfern's membership rules (Phase 8 specification, section 9.4). Pure.
///
/// **Limitations:** these checks run on the device. Local storage and the
/// device clock can be tampered with by a determined user (for example by
/// editing the app's files on a rooted or jailbroken device). The policy
/// only makes casual abuse (setting the clock back, restarting the app)
/// ineffective. Verified purchase information always comes from the
/// purchase provider, and nothing secret depends on Pro.
abstract final class MembershipPolicy {
  /// Billfern's own offline grace after the last verified paid period
  /// ends. Not the provider's cache and not the store's billing grace.
  static const Duration offlineGrace = Duration(days: 7);

  /// The state the provider just verified.
  static MembershipState confirmed(EntitlementSnapshot snapshot) =>
      snapshot.isActive
      ? ProMembership(
          source: MembershipSource.confirmed,
          period: snapshot.period,
          store: snapshot.store,
          expiresAt: snapshot.expiresAt,
          willRenew: snapshot.willRenew,
          billingIssue: snapshot.billingIssue,
          isSandbox: snapshot.isSandbox,
        )
      : FreeMembership(
          _freeReason(snapshot.inactiveReason!),
          endedAt: snapshot.expiresAt,
        );

  /// The state from the identity's stored verification, when the provider
  /// can't be reached (offline, failing or not yet answered).
  ///
  /// - nothing verified → unknown (never Pro by being offline)
  /// - verified inactive (expired, refunded, revoked) → Free; the offline
  ///   grace never overrides a known inactive state
  /// - verified active, inside the paid period → Pro (cached)
  /// - verified active, paid period ended less than seven days ago → Pro
  ///   (offline grace); the end is fixed from the stored expiry, so
  ///   restarting the app never restarts it
  /// - later → unknown (verification needed); records are untouched
  static MembershipState fromCache(MembershipCache cache, DateTime now) {
    final verification = cache.verification;
    if (verification == null) {
      return const UnknownMembership(UnknownReason.neverVerified);
    }
    final snapshot = verification.snapshot;
    if (!snapshot.isActive) return confirmedInactive(snapshot);
    final at = effectiveNow(cache, now);
    // An active entitlement without an expiry is due for re-verification
    // from the moment it was verified (never lifetime access).
    final expiresAt = snapshot.expiresAt ?? verification.verifiedAt;
    if (at.isBefore(expiresAt)) {
      return ProMembership(
        source: MembershipSource.cached,
        period: snapshot.period,
        store: snapshot.store,
        expiresAt: snapshot.expiresAt,
        willRenew: snapshot.willRenew,
        billingIssue: snapshot.billingIssue,
        isSandbox: snapshot.isSandbox,
      );
    }
    final graceEndsAt = expiresAt.add(offlineGrace);
    if (at.isBefore(graceEndsAt)) {
      return ProMembership(
        source: MembershipSource.offlineGrace,
        period: snapshot.period,
        store: snapshot.store,
        expiresAt: snapshot.expiresAt,
        willRenew: snapshot.willRenew,
        billingIssue: snapshot.billingIssue,
        isSandbox: snapshot.isSandbox,
        graceEndsAt: graceEndsAt,
      );
    }
    return const UnknownMembership(UnknownReason.verificationNeeded);
  }

  /// Free for a verified inactive snapshot.
  static FreeMembership confirmedInactive(EntitlementSnapshot snapshot) =>
      FreeMembership(
        _freeReason(snapshot.inactiveReason!),
        endedAt: snapshot.expiresAt,
      );

  /// The time used for the offline rules: the device time, but never
  /// earlier than the latest time already seen for this identity or its
  /// last verification. Setting the clock back can't extend Pro.
  static DateTime effectiveNow(MembershipCache cache, DateTime now) {
    var floor = cache.clockHighWater;
    final verifiedAt = cache.verification?.verifiedAt;
    if (verifiedAt != null && (floor == null || verifiedAt.isAfter(floor))) {
      floor = verifiedAt;
    }
    final utc = now.toUtc();
    return floor != null && utc.isBefore(floor) ? floor : utc;
  }

  /// The high-water mark to store after evaluating at [now].
  static DateTime nextHighWater(MembershipCache cache, DateTime now) =>
      effectiveNow(cache, now);

  /// The cache after a successful verification. A provider server time
  /// resets the high-water mark to trusted time (so a clock that was set
  /// far forward and back again doesn't lock Pro out); without one the
  /// mark only moves forward.
  static MembershipCache afterVerification(
    MembershipCache cache,
    EntitlementSnapshot snapshot, {
    required DateTime deviceNow,
    DateTime? serverTime,
    DateTime? observedAt,
  }) {
    final verifiedAt = (serverTime ?? deviceNow).toUtc();
    return MembershipCache(
      verification: VerificationRecord(
        snapshot: snapshot,
        verifiedAt: verifiedAt,
        observedAt: observedAt?.toUtc(),
      ),
      clockHighWater: serverTime != null
          ? verifiedAt
          : nextHighWater(cache, deviceNow),
    );
  }

  /// How far an answer's [CustomerInfo.observedAt] may be from the device
  /// clock (either way) and still count as a fresh confirmation.
  static const Duration freshness = Duration(minutes: 15);

  /// Whether an answer produced at [observedAt] is older than what is
  /// already stored, such as a cached answer replayed after a newer one
  /// (a renewal, a refund or a revocation). Outdated answers are ignored:
  /// they never replace a newer known state.
  static bool isOutdated(MembershipCache cache, DateTime? observedAt) {
    final stored = cache.verification?.observedAt;
    return observedAt != null &&
        stored != null &&
        observedAt.toUtc().isBefore(stored);
  }

  /// Whether an answer produced at [observedAt] counts as a fresh
  /// confirmation at [deviceNow]. Without a timestamp (providers that
  /// don't give one) it does. A cached answer, or any answer while the
  /// device clock is far off, is stored but shown as cached: it can't
  /// extend anything, because grace is fixed by the stored expiry.
  static bool isFresh(DateTime? observedAt, DateTime deviceNow) =>
      observedAt == null ||
      deviceNow.toUtc().difference(observedAt.toUtc()).abs() <= freshness;

  static FreeReason _freeReason(InactiveReason reason) => switch (reason) {
    InactiveReason.neverPurchased => FreeReason.neverPurchased,
    InactiveReason.expired => FreeReason.expired,
    InactiveReason.revoked => FreeReason.revoked,
  };
}
