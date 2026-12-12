import '../utils/date_math.dart';
import 'exchange_rates.dart';

/// Fetches the latest exchange rates.
abstract interface class ExchangeRateSource {
  Future<ExchangeRates> fetchLatest();
}

/// Stores the last good rates so the app works offline.
abstract interface class ExchangeRateCache {
  ExchangeRates? read();
  Future<void> write(ExchangeRates rates);
}

/// Non-persistent cache, optionally pre-filled.
class InMemoryExchangeRateCache implements ExchangeRateCache {
  InMemoryExchangeRateCache([this._rates]);

  ExchangeRates? _rates;

  @override
  ExchangeRates? read() => _rates;

  @override
  Future<void> write(ExchangeRates rates) async => _rates = rates;
}

/// Combines a [source] and a [cache] into an [ExchangeRateState], tracking
/// staleness against [now].
class ExchangeRateRepository {
  const ExchangeRateRepository({
    required this.source,
    required this.cache,
    required this.now,
  });

  /// Rates aren't published at weekends or on bank holidays. The longest
  /// regular gap is Easter: Thursday's rates are current until the following
  /// Tuesday, five days later.
  static const int staleAfterDays = 5;

  /// `null` when this build never downloads rates.
  final ExchangeRateSource? source;
  final ExchangeRateCache cache;
  final DateTime Function() now;

  /// State from the cache alone (synchronous; used at startup).
  ExchangeRateState cachedState() {
    final cached = cache.read();
    if (cached == null) {
      return const RatesUnavailable('Exchange rates are unavailable.');
    }
    return RatesAvailable(cached, isStale: isStale(cached));
  }

  /// Fetches rates and keeps them when they are newer. On any failure the
  /// cached rates stay in use (flagged stale when old).
  Future<ExchangeRateState> refresh() async {
    try {
      final latest = await source?.fetchLatest();
      final cached = cache.read();
      if (latest != null &&
          (cached == null || latest.asOf.isAfter(cached.asOf))) {
        await cache.write(latest);
      }
    } on Object {
      // Offline, an unexpected answer or full storage: keep what we have.
    }
    return cachedState();
  }

  bool isStale(ExchangeRates rates) =>
      DateMath.daysBetween(rates.asOf, now()) > staleAfterDays;
}
