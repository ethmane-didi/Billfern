import 'package:billfern/core/money/exchange_rates.dart';

/// Round, made-up rates (units per USD) so converted amounts in tests are
/// easy to check. Test-only: the app never contains invented rates.
ExchangeRates testRates(DateTime asOf) => ExchangeRates(
  baseCurrency: 'USD',
  rates: const {
    'EUR': 0.92,
    'NOK': 10.80,
    'GBP': 0.79,
    'SEK': 10.50,
    'DKK': 6.86,
    'CHF': 0.88,
    'CAD': 1.37,
    'AUD': 1.52,
  },
  asOf: asOf,
  source: 'Test',
);
