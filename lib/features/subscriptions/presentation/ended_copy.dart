import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_labels.dart';
import '../domain/subscription_history_summary.dart';

/// Wording for ended subscriptions.
abstract final class EndedCopy {
  static const explanation =
      'Ended subscriptions stay here so earlier months keep the spending '
      'that counted then. They no longer renew, count towards your totals '
      'or need reminders.';

  static const estimateNote =
      'Estimated from the billing terms you entered. Billfern doesn\'t '
      'record actual payments.';

  static const removeFailed = "Couldn't remove it. Try again.";

  static String countedMonths(SubscriptionHistorySummary summary) {
    final range = monthRange(summary);
    if (range == null) return 'No months of spending';
    return '${months(summary.countedMonths)} · $range';
  }

  static String months(int count) => count == 1 ? '1 month' : '$count months';

  /// "Jan 2025 – Feb 2026", or one month; `null` without history.
  static String? monthRange(SubscriptionHistorySummary summary) {
    final first = summary.firstMonth;
    final last = summary.lastMonth;
    if (first == null || last == null) return null;
    return first == last
        ? DateLabels.monthYear(first)
        : '${DateLabels.monthYear(first)} – ${DateLabels.monthYear(last)}';
  }

  static String estimatedTotal(SubscriptionHistorySummary summary) => summary
      .estimatedTotals
      .map((total) => '≈ ${CurrencyFormatter.format(total)}')
      .join(' + ');

  static String removeConsequences(
    SubscriptionHistorySummary summary, {
    required bool sample,
    required bool signedIn,
  }) {
    final what = summary.hasHistory
        ? 'Its ${months(summary.countedMonths)} of estimated spending '
              '(${monthRange(summary)}) will no longer count in your '
              'dashboard, Analytics and Insights history.'
        : 'It will no longer appear in your history.';
    final where = sample
        ? 'Sample data changes are discarded when you leave sample data.'
        : signedIn
        ? 'It is also removed from your account, so your other devices '
              'remove it when they sync.'
        : 'It is removed from this device.';
    return '$what $where This can\'t be undone.';
  }
}
