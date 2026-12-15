import 'dart:convert';

import '../../core/money/ecb_rates.dart';
import '../../core/money/exchange_rate_repository.dart';
import '../../core/money/exchange_rates.dart';
import 'app_preference_store.dart';

/// The last downloaded ECB rates, kept on this device. Starts with whichever
/// is newer: the stored rates or the snapshot bundled with the app.
class StoredExchangeRateCache implements ExchangeRateCache {
  StoredExchangeRateCache(this._store, {ExchangeRates? bundled})
    : _rates = _newest(_decode(_store.read(key)), bundled);

  static const String key = 'exchange_rates';

  final AppPreferenceStore _store;
  ExchangeRates? _rates;

  @override
  ExchangeRates? read() => _rates;

  @override
  Future<void> write(ExchangeRates rates) async {
    // Usable for this session even if saving fails.
    _rates = rates;
    await _store.write(key, _encode(rates));
  }

  static ExchangeRates? _newest(ExchangeRates? stored, ExchangeRates? bundled) {
    if (stored == null || bundled == null) return stored ?? bundled;
    return bundled.asOf.isAfter(stored.asOf) ? bundled : stored;
  }

  static String _encode(ExchangeRates rates) => jsonEncode({
    'date': rates.asOf.toIso8601String().substring(0, 10),
    'rates': {
      for (final code in rates.currencies)
        if (code != rates.baseCurrency) code: rates.rate(code),
    },
  });

  /// `null` for missing or damaged data, which the next refresh replaces.
  static ExchangeRates? _decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      return EcbRates.build(
        json['date']! as String,
        (json['rates']! as Map<String, Object?>).cast<String, num>(),
      );
    } on Object {
      return null;
    }
  }
}
