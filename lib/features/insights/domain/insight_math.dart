import '../../../core/money/money.dart';

/// Integer helpers for insight figures. No floating point is used for any
/// figure that is compared or shown.
abstract final class InsightMath {
  /// `numerator / denominator` in basis points (1% = 100), rounded half
  /// away from zero, or `null` when [denominator] is zero.
  static int? basisPoints(int numerator, int denominator) {
    if (denominator == 0) return null;
    final product = BigInt.from(numerator) * BigInt.from(10000);
    final d = BigInt.from(denominator).abs();
    final rounded = (product.abs() * BigInt.two + d) ~/ (d * BigInt.two);
    final negative = product.isNegative != denominator.isNegative;
    return (negative ? -rounded : rounded).toInt();
  }

  /// [part] as a share of [whole] in basis points. Both must be in the same
  /// currency; `null` when [whole] is zero.
  static int? shareOf(Money part, Money whole) {
    if (part.currencyCode != whole.currencyCode) {
      throw CurrencyMismatchError(part.currencyCode, whole.currencyCode);
    }
    return basisPoints(part.minorUnits, whole.minorUnits);
  }
}
