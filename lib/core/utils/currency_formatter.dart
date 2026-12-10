import 'dart:ui';

import 'package:intl/intl.dart';
import 'package:intl/number_symbols_data.dart';

import '../money/money.dart';

/// Locale-aware formatting for [Money] and percentages.
///
/// Every amount carries its own currency, so there is no default currency
/// here. The number locale (grouping, decimal separator, symbol position) is
/// set once at startup from the device via [configure]; tests use `en_US`.
abstract final class CurrencyFormatter {
  static String _locale = 'en_US';

  /// The `intl` locale used for numbers, e.g. `nb_NO`.
  static String get locale => _locale;

  /// Uses [deviceLocale] for number formatting when `intl` knows it.
  static void configure(Locale deviceLocale) {
    _locale = resolveLocale(deviceLocale);
  }

  /// Restores the default (`en_US`). Intended for tests.
  static void reset() => _locale = 'en_US';

  /// The closest `intl` number locale for [locale], or `en_US`.
  static String resolveLocale(Locale locale) {
    final candidate = Intl.canonicalizedLocale(locale.toString());
    return NumberFormat.localeExists(candidate)
        ? candidate
        : (NumberFormat.localeExists(locale.languageCode)
              ? locale.languageCode
              : 'en_US');
  }

  /// Formats [money], e.g. `$248.97`, `199,00 kr` (nb_NO) or `kr 199.00`
  /// (en_US). Set [showDecimals] to false for whole-unit summaries.
  static String format(
    Money money, {
    bool showDecimals = true,
    String? locale,
  }) {
    final currency = money.currency;
    final digits = showDecimals ? currency.decimalDigits : 0;
    final formatted = NumberFormat.currency(
      locale: locale ?? _locale,
      name: currency.code,
      symbol: currency.symbol,
      decimalDigits: digits,
    ).format(money.majorUnits);
    return _spaceAlphabeticSymbol(formatted, currency.symbol);
  }

  /// Formats [amount] the way [template] shows [reference]: same symbol,
  /// spacing, separators and position (store price strings follow the
  /// storefront, not the device). For example, with the template
  /// `US$ 79,99` for 79.99 USD, 6.67 USD becomes `US$ 6,67`.
  ///
  /// The amount always comes from [amount]; the template is never read as
  /// a number. It only has to contain [reference]'s digits in some locale's
  /// format (the device's [locale] first). `null` when the currencies
  /// differ or no locale's digits appear exactly once as a whole number in
  /// the template; callers then show no derived figure rather than mixing
  /// formats.
  static String? formatLike(
    Money amount, {
    required String template,
    required Money reference,
  }) {
    if (amount.currencyCode != reference.currencyCode) return null;
    final normalized = _normalizeSpaces(template);
    final digits = reference.currency.decimalDigits;
    String number(String locale, Money money) => _normalizeSpaces(
      NumberFormat.decimalPatternDigits(
        locale: locale,
        decimalDigits: digits,
      ).format(money.majorUnits),
    );

    final tried = <String>{};
    for (final locale in [_locale, ...numberFormatSymbols.keys]) {
      final key = Intl.canonicalizedLocale(locale);
      if (!tried.add(key)) continue;
      final target = number(locale, reference);
      final index = _wholeOccurrence(normalized, target);
      if (index == null) continue;
      return normalized.replaceRange(
        index,
        index + target.length,
        number(locale, amount),
      );
    }
    return null;
  }

  static String _normalizeSpaces(String text) =>
      text.replaceAll(RegExp('[\u00A0\u202F\u2009]'), ' ').trim();

  /// The only index of [target] in [text] that isn't part of a longer
  /// number, or `null`.
  static int? _wholeOccurrence(String text, String target) {
    bool isDigit(int i) =>
        i >= 0 && i < text.length && '0123456789'.contains(text[i]);
    bool isSeparator(int i) =>
        i >= 0 && i < text.length && ".,'’ ".contains(text[i]);
    int? found;
    var start = text.indexOf(target);
    while (start != -1) {
      final end = start + target.length;
      final joinedBefore =
          isDigit(start - 1) || (isSeparator(start - 1) && isDigit(start - 2));
      final joinedAfter =
          isDigit(end) || (isSeparator(end) && isDigit(end + 1));
      if (!joinedBefore && !joinedAfter) {
        if (found != null) return null;
        found = start;
      }
      start = text.indexOf(target, start + 1);
    }
    return found;
  }

  /// Splits a formatted amount at its decimal separator so the parts can be
  /// styled independently, e.g. `$248` + `.97` or `199` + `,00 kr`.
  static ({String whole, String fraction}) split(Money money) {
    final formatted = format(money);
    final separator = NumberFormat.decimalPattern(_locale).symbols.DECIMAL_SEP;
    if (money.currency.decimalDigits == 0) {
      return (whole: formatted, fraction: '');
    }
    final index = formatted.lastIndexOf(separator);
    if (index == -1) return (whole: formatted, fraction: '');
    return (
      whole: formatted.substring(0, index),
      fraction: formatted.substring(index),
    );
  }

  /// Formats a signed change, e.g. `+$9.99` or `−kr 12.00`.
  static String signed(Money money, {bool showDecimals = true}) {
    final magnitude = format(money.abs(), showDecimals: showDecimals);
    if (money.isNegative) return '−$magnitude';
    if (money.isZero) return magnitude;
    return '+$magnitude';
  }

  /// Formats a percentage change with an explicit sign, e.g. `+4.5%` or
  /// `−8.2%`.
  static String signedPercent(double value, {int decimalDigits = 1}) {
    final magnitude = value.abs().toStringAsFixed(decimalDigits);
    if (value > 0) return '+$magnitude%';
    if (value < 0) return '−$magnitude%';
    return '$magnitude%';
  }

  /// `intl` places symbols without spacing. When the letter side of a symbol
  /// touches the digits ("kr199", "199CHF") a non-breaking space keeps it
  /// readable; symbols ending in a sign ("CA$15") stay attached.
  static String _spaceAlphabeticSymbol(String formatted, String symbol) {
    const nbsp = '\u00A0';
    final index = formatted.indexOf(symbol);
    if (index == -1 || symbol.isEmpty) return formatted;
    final after = index + symbol.length;
    final letter = RegExp('[A-Za-z]');
    final digitOrSign = RegExp(r'[\d\-−]');

    if (letter.hasMatch(symbol[symbol.length - 1]) &&
        after < formatted.length &&
        digitOrSign.hasMatch(formatted[after])) {
      return '${formatted.substring(0, after)}$nbsp${formatted.substring(after)}';
    }
    if (letter.hasMatch(symbol[0]) &&
        index > 0 &&
        RegExp(r'\d').hasMatch(formatted[index - 1])) {
      return '${formatted.substring(0, index)}$nbsp${formatted.substring(index)}';
    }
    return formatted;
  }
}
