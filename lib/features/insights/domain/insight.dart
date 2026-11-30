import 'package:flutter/foundation.dart';

import 'insight_evidence.dart';

/// What an insight is about.
enum InsightKind {
  // From the Phase 4 rule engine (`RuleBasedSuggestionEngine`).
  duplicateService,
  overlappingServices,
  annualRenewal,
  largestSubscription,

  // Phase 6A rules.
  priceChange,
  termsChange,
  renewalCluster,
  upcomingHighCostRenewal,
  spendingGrowth,
  reviewReminder,

  // Budget insights: the kinds are defined now; the budget rule arrives
  // with the budget calculator (milestone A3).
  budgetNearLimit,
  budgetExceeded,
}

/// How much attention an insight deserves. Declared lowest first, so
/// `index` orders them.
enum InsightPriority { informational, low, medium, high }

/// Where an insight comes from. Phase 6A only produces [local] insights;
/// AI explanations (Phase 6B) are an overlay, never a source of figures.
enum InsightSource { local, aiExplained }

/// One ranked, evidence-based observation about the user's subscriptions.
///
/// Titles and descriptions are **not stored**: `InsightCopy` generates them
/// from [evidence], so every figure comes from typed, validated data.
@immutable
class Insight {
  const Insight({
    required this.id,
    required this.kind,
    required this.priority,
    required this.evidence,
    required this.subscriptionIds,
    required this.fingerprint,
    this.validUntil,
    this.source = InsightSource.local,
    this.isSample = false,
  });

  /// Stable while the evidence identity is unchanged (see `InsightIdentity`).
  final String id;
  final InsightKind kind;
  final InsightPriority priority;

  /// The only source of figures and wording.
  final InsightEvidence evidence;

  /// Subscriptions the insight is about (for details and review actions).
  final List<String> subscriptionIds;

  /// Hash of the evidence; changes whenever the evidence changes.
  final String fingerprint;

  /// Last calendar day the insight is valid, or `null` when it stays valid
  /// while its rule still holds.
  final DateTime? validUntil;

  final InsightSource source;

  /// Derived from sample data (always labelled in the UI).
  final bool isSample;

  @override
  bool operator ==(Object other) =>
      other is Insight &&
      other.id == id &&
      other.fingerprint == fingerprint &&
      other.priority == priority &&
      other.validUntil == validUntil &&
      other.isSample == isSample;

  @override
  int get hashCode => Object.hash(id, fingerprint, priority, validUntil);

  @override
  String toString() => 'Insight($id, ${priority.name})';
}
