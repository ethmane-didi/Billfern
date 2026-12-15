import 'package:intl/intl.dart';

import '../domain/feature_access.dart';
import '../data/purchase_provider.dart';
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

  /// RevenueCat Test Store (debug builds only).
  static const String testStore =
      'Test Store: simulated purchases, no real payment.';

  /// A purchase the store reported as a sandbox (test) purchase.
  static const String sandbox = 'Sandbox purchase: no real payment.';

  /// The label for a membership or plans screen, or `null` for real
  /// purchases.
  static String? environmentLabel(MembershipView view) {
    if (view.isDevelopmentPreview) return developmentPreview;
    if (view.environment == BillingEnvironment.testStore) return testStore;
    if (view.membership case ProMembership(isSandbox: true)) return sandbox;
    return null;
  }

  // ── Purchase account (M3) ────────────────────────────────────────────

  static const String accountTitle = 'Billfern Pro needs an account';

  /// Why a guest is asked to sign in before buying or restoring.
  static const String accountReason =
      'Billfern Pro belongs to your Billfern account, so you can use it on '
      'your other devices and get it back after reinstalling. Billfern '
      'Free keeps working without an account.';

  /// What signing in does (and doesn't do) to the guest's records.
  static const String accountDataNote =
      'Your subscriptions on this device stay here. After signing in you '
      'choose whether to copy them to your account. Nothing is charged '
      'until you confirm in the store.';

  static const String signInToContinue = 'Sign in to continue';
  static const String signInOrCreate = 'Sign in or create an account';
  static const String notNow = 'Not now';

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
      FreeMembership(reason: FreeReason.accountRequired) =>
        "You're on Billfern Free. Sign in to upgrade to Billfern Pro or "
            'restore a purchase.',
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
    PurchaseStore.testStore => 'RevenueCat Test Store',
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
      "Purchase pending. You'll get Billfern Pro when it's approved. If it "
          'was declined, you can try again.',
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
    PurchaseFailure.accountRequired =>
      'Sign in to your Billfern account to buy or restore Billfern Pro.',
    PurchaseFailure.ownedByAnotherAccount => ownedElsewhere,
    PurchaseFailure.verificationFailed =>
      "We couldn't verify the store's answer, so nothing was changed. "
          'Try again later.',
    PurchaseFailure.unknown => 'Something went wrong. Try again.',
  };

  /// A store purchase linked to a different Billfern account (case 7).
  static const String ownedElsewhere =
      'This store account\'s Billfern Pro belongs to a different Billfern '
      'account, so it wasn\'t moved to this one. Sign in to the account '
      'that bought it, or contact support if you no longer have access.';

  // ── Usage and ownership ──────────────────────────────────────────────

  /// "3 of 5 active subscriptions".
  static String usage(int active) =>
      '$active of ${SubscriptionLimit.freeMaxActive} active subscriptions';

  /// Explains the free allowance, saying so when it isn't [enforced].
  static String usageNote(int active, {required bool enforced}) {
    const max = SubscriptionLimit.freeMaxActive;
    if (!enforced) {
      const off =
          "The Billfern Free limit of $max active subscriptions isn't "
          'applied right now';
      return active > max
          ? '$off: nothing is removed, and you can keep using everything you '
                'track.'
          : "$off. Paused and ended subscriptions don't count.";
    }
    if (active > max) {
      return 'Billfern Free includes $max active subscriptions. You have '
          'more: nothing is removed, and you can keep using everything you '
          'track. Adding another needs Billfern Pro.';
    }
    return 'Billfern Free includes $max active subscriptions. '
        "Paused and ended subscriptions don't count.";
  }

  /// Shown while Pro restrictions are off, so nobody buys Billfern Pro
  /// expecting it to unlock something today.
  static const String nothingRestricted =
      'Every feature is available right now, with or without Billfern Pro.';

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
  static String storeName(StoreFamily store) => switch (store) {
    StoreFamily.appStore => 'App Store',
    StoreFamily.googlePlay => 'Google Play',
  };

  static String manageFallback(StoreFamily store) =>
      'Manage Billfern Pro in your ${storeName(store)} subscription '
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
  static String renewalDisclosure(
    String price,
    BillingPeriod period,
    StoreFamily store,
  ) =>
      'Billfern Pro renews automatically at $price '
      '${perPeriod(period)} until you cancel. Cancel at any time in your '
      '${storeName(store)} subscription settings, at least 24 hours '
      'before the renewal date. No free trial.';

  static const String proWelcome = 'Welcome to Billfern Pro.';

  /// Shown in the account deletion sheet while Pro is active (spec 12.2).
  static String deletionNotice(StoreFamily store) =>
      "Deleting your account doesn't cancel Billfern Pro. Cancel it in your "
      '${storeName(store)} subscription settings, or you keep being '
      "charged. To use it with another Billfern account, sign in there and "
      'restore your purchase.';
}
