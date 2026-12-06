import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';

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

/// Turns a store price in micros into [Money] (Phase 8 specification,
/// section 14.3). Pure; never parses display strings.
abstract final class MembershipPricing {
  static final RegExp _code = RegExp(r'^[A-Za-z]{3}$');

  /// [micros] (millionths of a unit) in [currencyCode] as exact minor
  /// units, rounded half away from zero. `null` when the price isn't
  /// positive or the code isn't an ISO 4217 shape.
  static Money? fromMicros(int micros, String currencyCode) {
    if (micros <= 0 || !_code.hasMatch(currencyCode)) return null;
    final currency = Currency.of(currencyCode);
    if (currency.decimalDigits > 6) return null;
    return Money(
      micros,
      currency.code,
    ).scaleRounded(currency.minorPerMajor, 1000000);
  }

  /// A yearly price spread over 12 months (rounded once), or `null`.
  static Money? monthlyEquivalent(int yearlyMicros, String currencyCode) {
    if (fromMicros(yearlyMicros, currencyCode) == null) return null;
    final currency = Currency.of(currencyCode);
    return Money(
      yearlyMicros,
      currency.code,
    ).scaleRounded(currency.minorPerMajor, 12 * 1000000);
  }
}
