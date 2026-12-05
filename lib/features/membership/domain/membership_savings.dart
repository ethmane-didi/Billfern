/// The yearly plan's saving against twelve monthly payments (Phase 8
/// specification, section 14.3). Pure integer arithmetic on the stores'
/// own prices in micros; nothing is hard-coded.
abstract final class MembershipSavings {
  /// `1 − yearly / (12 × monthly)`, floored to a whole percent. `null`
  /// (show no saving) when the currencies differ, a price is missing or
  /// not positive, or there is no positive saving.
  static int? yearlyPercent({
    required int? monthlyMicros,
    required String? monthlyCurrency,
    required int? yearlyMicros,
    required String? yearlyCurrency,
  }) {
    if (monthlyMicros == null ||
        yearlyMicros == null ||
        monthlyCurrency == null ||
        yearlyCurrency == null) {
      return null;
    }
    if (monthlyCurrency.toUpperCase() != yearlyCurrency.toUpperCase()) {
      return null;
    }
    if (monthlyMicros <= 0 || yearlyMicros <= 0) return null;
    final twelveMonths = BigInt.from(monthlyMicros) * BigInt.from(12);
    final saved = twelveMonths - BigInt.from(yearlyMicros);
    if (saved <= BigInt.zero) return null;
    final percent = (saved * BigInt.from(100)) ~/ twelveMonths;
    return percent > BigInt.zero ? percent.toInt() : null;
  }
}
