import '../domain/feature_access.dart';
import '../domain/subscription_limit.dart';

/// Wording for Pro gates and the free-limit sheet (Phase 8 sections 4.4 and
/// 5.2). Calm and factual: no urgency, trials, discounts or AI claims, and
/// existing data is never described as locked.
abstract final class ProGateCopy {
  static const title = 'Included with Billfern Pro';
  static const seePro = 'See Billfern Pro';
  static const notNow = 'Not now';

  static const unverifiedTitle = "Couldn't confirm your membership";
  static const unverifiedMessage =
      'Your subscriptions and figures are safe. Billfern needs to confirm '
      'your plan before showing this. Check your connection and try again.';
  static const tryAgain = 'Try again';

  /// The gate's title, for a figure shown as "—" in place of its value.
  static String shortTitle(RestrictionReason reason) =>
      reason == RestrictionReason.membershipUnverified
      ? unverifiedTitle
      : title;

  /// One sentence on what [feature] adds.
  static String reason(ProFeature feature) => switch (feature) {
    ProFeature.unlimitedSubscriptions =>
      'Track more than ${SubscriptionLimit.freeMaxActive} active '
          'subscriptions.',
    ProFeature.twelveMonthTrend => 'See your spending trend over 12 months.',
    ProFeature.yearlySummaries =>
      'See your spending so far this year and the next 12 months.',
    ProFeature.categoryDetails =>
      'See which subscriptions make up each category.',
    ProFeature.ninetyDayUpcoming =>
      'See every payment expected in the next 90 days.',
    ProFeature.fullSuggestions => 'See every suggestion, not only the first.',
    ProFeature.insightsOverview =>
      'See all your insights, savings ideas and spending patterns.',
    ProFeature.insightDetails =>
      'See the evidence and related subscriptions behind each insight.',
    ProFeature.insightReview => 'Mark subscriptions to review later.',
    ProFeature.savingsScenarios =>
      'Explore what cancelling or pausing subscriptions would save.',
    ProFeature.budget =>
      'Set a monthly budget and see how your spending compares.',
  };

  static const limitTitle =
      'Billfern Free includes ${SubscriptionLimit.freeMaxActive} active '
      'subscriptions';

  /// The free-limit explanation (section 5.2).
  static String limitMessage(int activeCount) =>
      'You have $activeCount. Everything you already track stays here — you '
      'can edit, pause or delete any of it. Billfern Pro removes the limit.';

  static const limitUnverifiedMessage =
      "Billfern couldn't confirm your plan, so it can't add more than "
      '${SubscriptionLimit.freeMaxActive} active subscriptions right now. '
      'Everything you already track stays here. Check your connection and '
      'try again.';
}
