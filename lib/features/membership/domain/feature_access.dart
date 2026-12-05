import 'package:flutter/foundation.dart';

import 'membership.dart';

/// Every Billfern Pro capability (Phase 8 specification, section 4.2).
/// Only implemented features are listed; nothing here is enforced until
/// the milestone that introduces its gate is approved.
enum ProFeature {
  /// More than five active subscriptions (section 5).
  unlimitedSubscriptions,

  /// The 12-month spending trend period.
  twelveMonthTrend,

  /// The yearly summaries card (year to date and next 12 months).
  yearlySummaries,

  /// The subscriptions inside each category slice.
  categoryDetails,

  /// Payments due within 90 days.
  ninetyDayUpcoming,

  /// The smart-suggestions list beyond the first suggestion.
  fullSuggestions,

  /// The Insights overview screen.
  insightsOverview,

  /// Insight details with evidence and related subscriptions.
  insightDetails,

  /// Marking subscriptions for review.
  insightReview,

  /// The savings scenario sheet.
  savingsScenarios,

  /// The monthly budget (editor, overview card, levels, budget insights).
  budget,
}

/// Why a feature isn't available right now.
enum RestrictionReason {
  /// Billfern Free doesn't include it.
  requiresPro,

  /// The membership isn't verified (loading, never verified, or the last
  /// verification needs renewing). Free features and existing data are
  /// unaffected.
  membershipUnverified,
}

/// The result of an access check.
@immutable
class AccessDecision {
  const AccessDecision._(this.reason);

  static const AccessDecision allowed = AccessDecision._(null);

  const AccessDecision.restricted(RestrictionReason reason) : this._(reason);

  /// `null` when allowed.
  final RestrictionReason? reason;

  bool get isAllowed => reason == null;

  @override
  bool operator ==(Object other) =>
      other is AccessDecision && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() =>
      isAllowed ? 'AccessDecision.allowed' : 'AccessDecision($reason)';
}

/// The single place that decides Free versus Pro access. Deterministic and
/// pure: the same membership and mode always give the same answer.
///
/// Always free and never checked here (section 4.1): tracking up to five
/// active subscriptions, viewing, editing, pausing and deleting any
/// record, the dashboard, basic analytics (3- and 6-month trends,
/// categories, 7- and 30-day upcoming payments), the top-insight preview,
/// renewal reminders and the notification centre, cloud sync, the
/// personal profile, membership management, multi-currency, export, erase
/// and account deletion.
abstract final class FeatureAccess {
  /// Upcoming-payment windows that are free, in days.
  static const Set<int> freeUpcomingWindows = {7, 30};

  /// Trend periods that are free, in months.
  static const Set<int> freeTrendMonths = {3, 6};

  /// Whether [feature] is available for [membership]. Sample mode is a
  /// demo of every feature (section 4.1), never a purchase.
  static AccessDecision check(
    ProFeature feature,
    MembershipState membership, {
    bool sampleMode = false,
  }) {
    if (sampleMode || membership.isPro) return AccessDecision.allowed;
    return switch (membership) {
      UnknownMembership() => const AccessDecision.restricted(
        RestrictionReason.membershipUnverified,
      ),
      _ => const AccessDecision.restricted(RestrictionReason.requiresPro),
    };
  }

  /// A trend period of [months].
  static AccessDecision trendPeriod(
    int months,
    MembershipState membership, {
    bool sampleMode = false,
  }) => freeTrendMonths.contains(months)
      ? AccessDecision.allowed
      : check(ProFeature.twelveMonthTrend, membership, sampleMode: sampleMode);

  /// An upcoming-payments window of [days].
  static AccessDecision upcomingWindow(
    int days,
    MembershipState membership, {
    bool sampleMode = false,
  }) => freeUpcomingWindows.contains(days)
      ? AccessDecision.allowed
      : check(ProFeature.ninetyDayUpcoming, membership, sampleMode: sampleMode);

  /// How many smart suggestions are visible: all for Pro, the first one on
  /// Free (with the combined potential-savings card, which stays free).
  static int visibleSuggestions(
    int total,
    MembershipState membership, {
    bool sampleMode = false,
  }) =>
      check(
        ProFeature.fullSuggestions,
        membership,
        sampleMode: sampleMode,
      ).isAllowed
      ? total
      : (total < 1 ? total : 1);
}
