import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'exchange_rate_repository.dart';
import 'exchange_rates.dart';

/// The European Central Bank's euro foreign exchange reference rates.
///
/// The ECB publishes one small XML file around 16:00 CET on working days.
/// They are reference rates for information, not the rate a bank or card
/// charged, and never historical rates for past payments.
abstract final class EcbRates {
  static const String source = 'ECB';

  /// The ECB's own file, unchanged, so conversion works before the first
  /// refresh. Update it before a release:
  /// `curl -o assets/data/ecb_rates.xml <EcbExchangeRateSource.url>`
  static const String bundledAsset = 'assets/data/ecb_rates.xml';

  static final RegExp _date = RegExp(r'''time=['"]([^'"]+)['"]''');
  static final RegExp _rate = RegExp(
    r'''currency=['"]([A-Z]{3})['"]\s+rate=['"]([^'"]+)['"]''',
  );

  /// The bundled snapshot, or `null` if it can't be read.
  static Future<ExchangeRates?> loadBundled(AssetBundle bundle) async {
    try {
      return parse(await bundle.loadString(bundledAsset));
    } on Object {
      return null;
    }
  }

  /// Reads the ECB's daily XML. Throws a [FormatException] when it isn't
  /// exactly one day of valid rates.
  static ExchangeRates parse(String xml) {
    final dates = _date.allMatches(xml).toList();
    if (dates.length != 1) throw const FormatException('Expected one date');
    return build(dates.single.group(1)!, {
      for (final match in _rate.allMatches(xml))
        match.group(1)!: num.parse(match.group(2)!),
    });
  }

  /// Validated rates for one ISO [date], in units per euro. Throws a
  /// [FormatException] rather than accept anything doubtful.
  static ExchangeRates build(String date, Map<String, num> unitsPerEuro) {
    final day = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)
        ? DateTime.tryParse(date)
        : null;
    // DateTime rolls impossible dates over (30 February), so compare back.
    if (day == null || !day.toIso8601String().startsWith(date)) {
      throw FormatException('Invalid date', date);
    }
    if (!unitsPerEuro.containsKey('USD')) {
      throw const FormatException('Incomplete rates');
    }
    // Rates are kept in millionths, so anything smaller would become zero.
    if (unitsPerEuro.values.any((rate) => !rate.isFinite || rate < 0.000001)) {
      throw const FormatException('Invalid rate');
    }
    return ExchangeRates(
      baseCurrency: 'EUR',
      rates: unitsPerEuro,
      asOf: day,
      source: source,
    );
  }
}

/// Downloads the latest [EcbRates]. The request carries no user data.
class EcbExchangeRateSource implements ExchangeRateSource {
  const EcbExchangeRateSource(this._client);

  static final Uri url = Uri.https(
    'www.ecb.europa.eu',
    '/stats/eurofxref/eurofxref-daily.xml',
  );

  final http.Client _client;

  @override
  Future<ExchangeRates> fetchLatest() async {
    final response = await _client.get(url);
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', url);
    }
    return EcbRates.parse(response.body);
  }
}
