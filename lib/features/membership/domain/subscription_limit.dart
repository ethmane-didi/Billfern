import 'package:flutter/foundation.dart';

import '../../../shared/models/subscription.dart';
import 'feature_access.dart';
import 'membership.dart';

/// What the user is trying to do with a subscription.
enum LimitAction {
  /// Add a new subscription (active from the start).
  add,

  /// Resume a paused subscription.
  resume,

  /// Bring back an ended (archived) subscription. Not offered by the app
  /// today; if it is added later it counts like [add].
  reactivate,

  /// Edit an existing subscription (any field, active or not).
  edit,

  /// Pause an active subscription.
  pause,

  /// Delete or archive a subscription.
  delete,

  /// A record arriving from another device (sync pull), the guest import,
  /// or a conflict resolved with "keep this device".
  incoming,
}

/// The answer for one [LimitAction].
@immutable
class LimitDecision {
  const LimitDecision._({required this.access, required this.activeCount});

  /// Allowed, with [activeCount] active subscriptions.
  const LimitDecision.allowed(int activeCount)
    : this._(access: AccessDecision.allowed, activeCount: activeCount);

  /// The access decision; restricted only for add, resume and reactivate.
  final AccessDecision access;

  /// Active subscriptions counted for the decision.
  final int activeCount;

  bool get isAllowed => access.isAllowed;

  @override
  bool operator ==(Object other) =>
      other is LimitDecision &&
      other.access == access &&
      other.activeCount == activeCount;

  @override
  int get hashCode => Object.hash(access, activeCount);

  @override
  String toString() => 'LimitDecision($access, active: $activeCount)';
}

/// Billfern Free's limit of five **active** subscriptions (Phase 8
/// specification, section 5). Pure; not enforced in any app flow until its
/// milestone is approved.
///
/// - Counted: the identity's personal subscriptions that are neither
///   paused nor ended. Paused and ended records, history and sample data
///   never count.
/// - Restricted on Free (and while the membership is unverified): adding,
///   resuming or reactivating when five or more are active.
/// - Never restricted: viewing, editing, pausing, deleting, export, and
///   records arriving by sync, guest import or conflict resolution.
///   Nothing is ever hidden, locked or deleted, including above the limit
///   (existing data, or after Pro ends).
/// - Callers must evaluate against the **latest** list inside the
///   serialized write (for example `SubscriptionsNotifier`), so two quick
///   adds can't both pass on the same stale snapshot.
abstract final class SubscriptionLimit {
  static const int freeMaxActive = 5;

  /// Active subscriptions in [subscriptions].
  static int activeCount(Iterable<Subscription> subscriptions) =>
      subscriptions.where((s) => !s.isPaused && !s.isEnded).length;

  /// Whether [action] is allowed for the identity's [subscriptions].
  static LimitDecision check(
    LimitAction action, {
    required Iterable<Subscription> subscriptions,
    required MembershipState membership,
    bool sampleMode = false,
  }) {
    final active = activeCount(subscriptions);
    final counted = switch (action) {
      LimitAction.add || LimitAction.resume || LimitAction.reactivate => true,
      _ => false,
    };
    if (!counted || sampleMode || active < freeMaxActive) {
      return LimitDecision.allowed(active);
    }
    return LimitDecision._(
      access: FeatureAccess.check(
        ProFeature.unlimitedSubscriptions,
        membership,
      ),
      activeCount: active,
    );
  }
}
