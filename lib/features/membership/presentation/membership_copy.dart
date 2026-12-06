import 'package:intl/intl.dart';

import '../domain/feature_access.dart';
import '../domain/membership.dart';
import '../domain/subscription_limit.dart';
import 'providers/membership_providers.dart';

/// One line of the Free / Pro comparison.
class PlanFeature {
  const PlanFeature(this.title, {this.detail});

  final String title;
  final String? detail;
}

/// One row of the paywall's Free / Pro comparison. A `null` cell is "not
/// included"; [ComparisonRow.included] is a check mark.
class ComparisonRow {
  const ComparisonRow(this.title, {required this.free, required this.pro});

  static const String included = 'Included';

  final String title;
  final String? free;
  final String pro;
}

/// Every word the membership screens show (Phase 8 specification,
/// sections 8 and 14). Generated from the M1 policies, so the comparison
/// can't drift from what `FeatureAccess` and `SubscriptionLimit` decide.
///
/// Rules: never promise savings, never claim urgency, never present a
/// pending purchase as Pro, never say cancelling removes access early,
/// never describe future AI features as available.
abstract final class MembershipCopy {
  static const String free = 'Billfern Free';
  static const String pro = 'Billfern Pro';
  static const String membership = 'Billfern membership';

  static const String developmentPreview =
      'Development preview: not a real membership or purchase.';

  // ── Names and summaries ──────────────────────────────────────────────

  static String planName(MembershipState state) => switch (state) {
    ProMembership() => pro,
    FreeMembership() => free,
    UnknownMembership() => membership,
  };

  static String period(BillingPeriod period) => switch (period) {
    BillingPeriod.monthly => 'Monthly',
    BillingPeriod.yearly => 'Yearly',
  };

  /// The Settings row value.
  static String summary(MembershipView view) {
    if (view.activity.kind == PurchaseActivityKind.pending) {
      return 'Purchase pending';
    }
    return switch (view.membership) {
      ProMembership(:final period) =>
        period == null ? pro : '$pro · ${MembershipCopy.period(period)}',
      FreeMembership() => free,
      UnknownMembership(reason: UnknownReason.loading) =>
        'Checking your membership…',
      UnknownMembership(reason: UnknownReason.neverVerified) =>
        "Couldn't check your membership",
      UnknownMembership(reason: UnknownReason.verificationNeeded) =>
        'Connect to confirm Billfern Pro',
    };
  }

  /// The main status sentence under the plan name.
  static String status(MembershipState state, {DateFormat? dates}) {
    final format = dates ?? DateFormat.yMMMd();
    String on(DateTime? date) =>
        date == null ? '' : ' on ${format.format(date.toLocal())}';
    return switch (state) {
      ProMembership(:final source, :final graceEndsAt)
          when source == MembershipSource.offlineGrace =>
        "You're offline. Billfern Pro stays on until "
            '${graceEndsAt == null ? 'we can check it' : format.format(graceEndsAt.toLocal())}'
            ' while we confirm your membership.',
      ProMembership(:final willRenew, :final expiresAt) when !willRenew =>
        expiresAt == null
            ? 'Automatic renewal is off. You keep Billfern Pro until the end '
                  'of the period you paid for.'
            : 'Automatic renewal is off. You keep Billfern Pro until '
                  '${format.format(expiresAt.toLocal())}.',
      ProMembership(:final expiresAt) =>
        expiresAt == null
            ? 'Billfern Pro is active.'
            : 'Billfern Pro is active. It renews${on(expiresAt)}.',
      FreeMembership(reason: FreeReason.purchasesUnavailable) =>
        "You're on Billfern Free. Purchases aren't available in this "
            'version of Billfern.',
      FreeMembership(reason: FreeReason.neverPurchased) =>
        "You're on Billfern Free.",
      FreeMembership(reason: FreeReason.expired, :final endedAt) =>
        'Your Billfern Pro membership ended${on(endedAt)}. '
            "You're on Billfern Free.",
      FreeMembership(reason: FreeReason.revoked) =>
        'Your Billfern Pro purchase was refunded or revoked by the store. '
            "You're on Billfern Free.",
      UnknownMembership(reason: UnknownReason.loading) =>
        'Checking your membership…',
      UnknownMembership(reason: UnknownReason.neverVerified) =>
        "We couldn't check your membership. Your data and free features "
            'work as usual.',
      UnknownMembership(reason: UnknownReason.verificationNeeded) =>
        'Connect to the internet to confirm Billfern Pro. Your data and '
            'free features work as usual.',
    };
  }

  /// Where the shown Pro state comes from (never shown for Free).
  static String? source(MembershipState state) => switch (state) {
    ProMembership(source: MembershipSource.confirmed) =>
      'Confirmed by the store',
    ProMembership(source: MembershipSource.cached) =>
      "Confirmed earlier · we'll check again when you're online",
    ProMembership(source: MembershipSource.offlineGrace) =>
      'Offline · not confirmed since the last renewal date',
    _ => null,
  };

  /// A payment problem the store reported (Pro stays on meanwhile).
  static String? billingIssue(MembershipState state) => switch (state) {
    ProMembership(billingIssue: BillingIssue.storeGracePeriod) ||
    ProMembership(billingIssue: BillingIssue.billingRetry) =>
      "There's a problem with your payment. Update it in your store "
          'account to keep Billfern Pro.',
    _ => null,
  };

  static String? store(PurchaseStore store) => switch (store) {
    PurchaseStore.appStore => 'App Store',
    PurchaseStore.playStore => 'Google Play',
    PurchaseStore.unknown => null,
  };

  /// Label–value facts for a Pro membership; anything unknown is left out
  /// (never invented).
  static List<(String, String)> proDetails(
    ProMembership pro, {
    DateFormat? dates,
  }) {
    final format = dates ?? DateFormat.yMMMd();
    final period = pro.period;
    final expiresAt = pro.expiresAt;
    final store = MembershipCopy.store(pro.store);
    return [
      if (period != null) ('Plan', MembershipCopy.period(period)),
      if (expiresAt != null)
        (
          pro.willRenew ? 'Renews on' : 'Ends on',
          format.format(expiresAt.toLocal()),
        ),
      ('Automatic renewal', pro.willRenew ? 'On' : 'Off'),
      if (store != null) ('Purchased through', store),
    ];
  }

  // ── Purchase activity ────────────────────────────────────────────────

  /// What the current purchase or restore is doing, if anything to say.
  static String? activity(PurchaseActivity activity) => switch (activity.kind) {
    PurchaseActivityKind.purchasing => 'Waiting for the store…',
    PurchaseActivityKind.restoring => 'Restoring purchases…',
    PurchaseActivityKind.pending =>
      "Purchase pending. You'll get Billfern Pro when the store "
          'approves it.',
    PurchaseActivityKind.failed => failure(
      activity.failure ?? PurchaseFailure.unknown,
    ),
    PurchaseActivityKind.idle => switch (activity.lastRestore) {
      RestoreOutcome.restored => 'Billfern Pro restored.',
      RestoreOutcome.nothingToRestore =>
        'No Billfern Pro purchase found for this store account.',
      null => null,
    },
  };

  static String failure(PurchaseFailure failure) => switch (failure) {
    PurchaseFailure.network =>
      "Couldn't reach the store. Check your connection and try again.",
    PurchaseFailure.storeUnavailable =>
      "The store isn't available right now. Try again later.",
    PurchaseFailure.notAllowed => "Purchases aren't allowed on this device.",
    PurchaseFailure.productUnavailable =>
      "This plan isn't available right now.",
    PurchaseFailure.alreadyOwned =>
      'This store account already has Billfern Pro. Try Restore purchases.',
    PurchaseFailure.purchasesUnavailable =>
      "Purchases aren't available in this version of Billfern.",
    PurchaseFailure.unknown => 'Something went wrong. Try again.',
  };

  // ── Usage and ownership ──────────────────────────────────────────────

  /// "3 of 5 active subscriptions".
  static String usage(int active) =>
      '$active of ${SubscriptionLimit.freeMaxActive} active subscriptions';

  /// Explains the proposed allowance without claiming it is enforced.
  static String usageNote(int active) {
    const max = SubscriptionLimit.freeMaxActive;
    if (active > max) {
      return 'Billfern Free is planned to include $max active '
          "subscriptions. You're above that: nothing is removed, and you "
          'can keep using everything you track.';
    }
    return 'Billfern Free is planned to include $max active subscriptions. '
        "Paused and ended subscriptions don't count.";
  }

  static const String ownership =
      'Your subscriptions and history are always yours. Nothing is '
      'deleted, hidden or locked if your membership changes: you can '
      'still view, edit, pause, delete and export everything.';

  // ── Plans ────────────────────────────────────────────────────────────

  /// What Billfern Free includes (specification section 4.1).
  static List<PlanFeature> get freeFeatures => [
    PlanFeature(
      'Up to ${SubscriptionLimit.freeMaxActive} active subscriptions',
      detail: "Paused and ended subscriptions don't count",
    ),
    const PlanFeature('Dashboard and spending summary'),
    PlanFeature('${_months(FeatureAccess.freeTrendMonths)} spending trends'),
    const PlanFeature('Spending by category'),
    PlanFeature(
      'Payments due in the next ${_days(FeatureAccess.freeUpcomingWindows)}',
    ),
    const PlanFeature('Top insight on the dashboard'),
    const PlanFeature('Renewal reminders and the notification centre'),
    const PlanFeature('Cloud backup and sync with a free account'),
    const PlanFeature('Multiple currencies'),
    const PlanFeature('Export and delete your data at any time'),
  ];

  /// What Billfern Pro adds, one line per [ProFeature].
  static PlanFeature proFeature(ProFeature feature) => switch (feature) {
    ProFeature.unlimitedSubscriptions => const PlanFeature(
      'Unlimited active subscriptions',
    ),
    ProFeature.twelveMonthTrend => const PlanFeature('12-month spending trend'),
    ProFeature.yearlySummaries => const PlanFeature(
      'Yearly summaries',
      detail: 'Year to date and the next 12 months',
    ),
    ProFeature.categoryDetails => const PlanFeature(
      'The subscriptions in each category',
    ),
    ProFeature.ninetyDayUpcoming => const PlanFeature(
      'Payments due in the next 90 days',
    ),
    ProFeature.fullSuggestions => const PlanFeature('Every smart suggestion'),
    ProFeature.insightsOverview => const PlanFeature('All Smart Insights'),
    ProFeature.insightDetails => const PlanFeature(
      'Insight details and evidence',
    ),
    ProFeature.insightReview => const PlanFeature(
      'Mark subscriptions to review',
    ),
    ProFeature.savingsScenarios => const PlanFeature(
      'Savings scenarios',
      detail: 'See what cancelling or pausing would change',
    ),
    ProFeature.budget => const PlanFeature('Monthly budget'),
  };

  static List<PlanFeature> get proFeatures => [
    for (final feature in ProFeature.values) proFeature(feature),
  ];

  /// {3, 6} → "3- and 6-month".
  static String _months(Set<int> months) {
    final sorted = months.toList()..sort();
    return '${sorted.join('- and ')}-month';
  }

  static String _days(Set<int> days) {
    final sorted = days.toList()..sort();
    return '${sorted.join(' or ')} days';
  }

  /// The paywall comparison, from the M1 policies.
  static List<ComparisonRow> get comparison => [
    const ComparisonRow(
      'Active subscriptions',
      free: 'Up to ${SubscriptionLimit.freeMaxActive}',
      pro: 'Unlimited',
    ),
    ComparisonRow(
      'Spending trends',
      free: _monthsShort(FeatureAccess.freeTrendMonths),
      pro: 'Up to 12 months',
    ),
    ComparisonRow(
      'Upcoming payments',
      free: _days(FeatureAccess.freeUpcomingWindows),
      pro: 'Up to 90 days',
    ),
    const ComparisonRow(
      'Smart Insights',
      free: 'Top insight',
      pro: 'All, with details',
    ),
    const ComparisonRow(
      'Yearly summaries',
      free: null,
      pro: ComparisonRow.included,
    ),
    const ComparisonRow(
      'Category details',
      free: null,
      pro: ComparisonRow.included,
    ),
    const ComparisonRow(
      'Savings scenarios',
      free: null,
      pro: ComparisonRow.included,
    ),
    const ComparisonRow(
      'Monthly budget',
      free: null,
      pro: ComparisonRow.included,
    ),
    const ComparisonRow(
      'Renewal reminders',
      free: ComparisonRow.included,
      pro: ComparisonRow.included,
    ),
    const ComparisonRow(
      'Sync, export and data controls',
      free: ComparisonRow.included,
      pro: ComparisonRow.included,
    ),
  ];

  /// {3, 6} → "3 and 6 months".
  static String _monthsShort(Set<int> months) {
    final sorted = months.toList()..sort();
    return '${sorted.join(' and ')} months';
  }

  // ── Paywall ──────────────────────────────────────────────────────────

  static const String paywallTitle = 'Billfern Pro';
  static const String paywallValue =
      'See further ahead: longer trends, every insight, savings scenarios '
      'and a monthly budget, with as many subscriptions as you track.';
  static const String continueWithFree = 'Continue with Free';
  static const String restore = 'Restore purchases';
  static const String manage = 'Manage membership';
  static const String purchasesUnavailable =
      "Billfern Pro can't be bought in this version yet. You can keep "
      'using Billfern Free.';
  static const String noPlans =
      'No Billfern Pro plans are available right now. Try again later.';
  static const String loadingPlans = 'Loading plans…';
  static const String manageFallback =
      'Manage Billfern Pro in your App Store or Google Play subscription '
      'settings.';

  static String perPeriod(BillingPeriod period) => switch (period) {
    BillingPeriod.monthly => 'per month',
    BillingPeriod.yearly => 'per year',
  };

  static String perMonthEquivalent(String perMonth) =>
      '$perMonth a month, billed yearly';

  static String saving(int percent) => 'Save $percent%';

  static String savingDetail(int percent) =>
      '$percent% less than paying monthly for a year';

  static String continueLabel(BillingPeriod period) =>
      'Continue with ${period == BillingPeriod.yearly ? 'yearly' : 'monthly'}';

  /// Auto-renewal disclosure for the selected plan.
  static String renewalDisclosure(String price, BillingPeriod period) =>
      'Billfern Pro renews automatically at $price '
      '${perPeriod(period)} until you cancel. Cancel at any time in your '
      'App Store or Google Play subscription settings, at least 24 hours '
      'before the renewal date. No free trial.';

  static const String proWelcome = 'Welcome to Billfern Pro.';

  /// Shown in the account deletion sheet while Pro is active (spec 12.2).
  static const String deletionNotice =
      "Deleting your account doesn't cancel Billfern Pro. Cancel it in your "
      'App Store or Google Play subscription settings.';
}
