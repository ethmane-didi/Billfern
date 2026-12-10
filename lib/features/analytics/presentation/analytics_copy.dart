import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_labels.dart';
import '../../../core/utils/plural.dart';
import '../domain/analytics_models.dart';

/// User-facing wording for analytics figures. Kept out of widgets so the
/// rules (no percentages against zero, no claims about usage) are testable.
abstract final class AnalyticsCopy {
  /// Short badge text, e.g. "+12.0% vs last month", "New vs last month",
  /// "No earlier data".
  static String comparisonBadge(
    PeriodComparison comparison, {
    String baseline = 'last month',
  }) => switch (comparison.kind) {
    ComparisonKind.noBaseline => 'No earlier data',
    ComparisonKind.fromZero => 'New vs $baseline',
    ComparisonKind.unchanged => 'Same as $baseline',
    ComparisonKind.increase || ComparisonKind.decrease =>
      '${CurrencyFormatter.signedPercent(comparison.percent!)} vs $baseline',
  };

  /// Screen-reader version of [comparisonBadge].
  static String comparisonSemantics(
    PeriodComparison comparison, {
    String baseline = 'last month',
  }) {
    final change = comparison.change;
    return switch (comparison.kind) {
      ComparisonKind.noBaseline => 'No earlier data to compare with',
      ComparisonKind.fromZero =>
        'Up ${CurrencyFormatter.format(change!)} from nothing $baseline',
      ComparisonKind.unchanged => 'Unchanged from $baseline',
      ComparisonKind.increase =>
        'Up ${comparison.percent!.abs().toStringAsFixed(1)} percent, '
            '${CurrencyFormatter.format(change!)} more than $baseline',
      ComparisonKind.decrease =>
        'Down ${comparison.percent!.abs().toStringAsFixed(1)} percent, '
            '${CurrencyFormatter.format(change!.abs())} less than $baseline',
    };
  }

  /// "≈ " for converted (estimated) amounts.
  static String approx(bool isEstimate) => isEstimate ? '≈ ' : '';

  /// Month label for the trend: "This month" or "October".
  static String monthTitle(TrendPoint point) =>
      point.isCurrent ? 'This month' : DateLabels.month(point.month);

  /// Accessible description of the whole chart.
  static String trendSemantics(SpendingTrend trend) {
    final months = [
      for (final point in trend.points)
        '${DateLabels.month(point.month)} '
            '${point.estimated == null ? 'no data' : CurrencyFormatter.format(point.estimated!)}',
    ].join(', ');
    return 'Estimated monthly spending, last ${trend.period.label}: $months';
  }

  /// "5 payments" / "1 payment".
  static String paymentCount(int count) => Plural.count(count, 'payment');
}
