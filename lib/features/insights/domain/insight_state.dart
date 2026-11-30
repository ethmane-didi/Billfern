import 'package:flutter/foundation.dart';

import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import 'insight.dart';

/// Why a budget amount was refused.
enum BudgetError { notPositive, tooLarge, unknownCurrency }

/// The optional monthly subscription budget (local only in Phase 6).
///
/// Stored as [Money] in the currency the user chose; it is never rewritten
/// when the display currency changes (comparisons convert it with an
/// estimate label, milestone A3).
@immutable
class SubscriptionBudget {
  const SubscriptionBudget({required this.amount, required this.updatedAt});

  /// The largest accepted budget, in major units.
  static const int maxMajorUnits = 1000000;

  final Money amount;
  final DateTime updatedAt;

  /// `null` when [amount] is an acceptable budget.
  static BudgetError? validate(Money amount) {
    final int minorPerMajor;
    try {
      minorPerMajor = Currency.of(amount.currencyCode).minorPerMajor;
    } on Object {
      return BudgetError.unknownCurrency;
    }
    if (amount.minorUnits <= 0) return BudgetError.notPositive;
    if (amount.minorUnits > maxMajorUnits * minorPerMajor) {
      return BudgetError.tooLarge;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is SubscriptionBudget &&
      other.amount == amount &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(amount, updatedAt);
}

/// "Mark for review", kept separate from `Subscription` so it never changes
/// the subscription codec, the sync payload or SQL. No notes are stored.
@immutable
class ReviewMark {
  const ReviewMark({required this.subscriptionId, required this.markedAt});

  final String subscriptionId;
  final DateTime markedAt;

  @override
  bool operator ==(Object other) =>
      other is ReviewMark &&
      other.subscriptionId == subscriptionId &&
      other.markedAt == markedAt;

  @override
  int get hashCode => Object.hash(subscriptionId, markedAt);
}

/// A dismissed insight, tied to the evidence the user saw.
@immutable
class InsightDismissal {
  const InsightDismissal({
    required this.insightId,
    required this.fingerprint,
    required this.priority,
    required this.dismissedAt,
    required this.lastSeenOn,
    this.validUntil,
  });

  final String insightId;

  /// The evidence fingerprint when dismissed. Different evidence brings the
  /// insight back.
  final String fingerprint;

  /// The priority when dismissed. A higher priority later (for example a
  /// renewal that became urgent) brings it back.
  final InsightPriority priority;

  final DateTime dismissedAt;

  /// The last calendar day the insight was still generated.
  final DateTime lastSeenOn;

  /// The insight's own expiry; once past, the dismissal is removed.
  final DateTime? validUntil;

  InsightDismissal seenOn(DateTime day) => InsightDismissal(
    insightId: insightId,
    fingerprint: fingerprint,
    priority: priority,
    dismissedAt: dismissedAt,
    lastSeenOn: day,
    validUntil: validUntil,
  );

  @override
  bool operator ==(Object other) =>
      other is InsightDismissal &&
      other.insightId == insightId &&
      other.fingerprint == fingerprint &&
      other.priority == priority &&
      other.dismissedAt == dismissedAt &&
      other.lastSeenOn == lastSeenOn &&
      other.validUntil == validUntil;

  @override
  int get hashCode => Object.hash(
    insightId,
    fingerprint,
    priority,
    dismissedAt,
    lastSeenOn,
    validUntil,
  );
}

/// Everything the user decided about insights, for one identity.
///
/// The maps are replaced (never mutated), so providers can watch one part
/// (for example only [reviews]) and rebuild only when it changes.
@immutable
class InsightState {
  const InsightState({
    this.budget,
    this.reviews = const {},
    this.dismissals = const {},
  });

  static const InsightState empty = InsightState();

  final SubscriptionBudget? budget;

  /// By subscription id.
  final Map<String, ReviewMark> reviews;

  /// By insight id.
  final Map<String, InsightDismissal> dismissals;

  Set<String> get reviewedSubscriptionIds => reviews.keys.toSet();

  InsightState copyWith({
    SubscriptionBudget? budget,
    bool clearBudget = false,
    Map<String, ReviewMark>? reviews,
    Map<String, InsightDismissal>? dismissals,
  }) => InsightState(
    budget: clearBudget ? null : (budget ?? this.budget),
    reviews: reviews ?? this.reviews,
    dismissals: dismissals ?? this.dismissals,
  );
}
