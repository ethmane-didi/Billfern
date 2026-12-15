import 'package:billfern/core/money/exchange_rate_repository.dart';
import 'package:billfern/core/money/exchange_rates.dart';
import 'package:billfern/core/money/ecb_rates.dart';
import 'package:billfern/shared/data/app_preference_store.dart';
import 'package:billfern/shared/data/stored_exchange_rate_cache.dart';
import 'package:billfern/shared/providers/clock_provider.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/widgets/conversion_note.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ExchangeRates _rates(String date, {double usd = 1.08}) =>
    EcbRates.build(date, {'USD': usd, 'NOK': 10.5});

/// Answers with [next], or fails when it is `null`.
class _Source implements ExchangeRateSource {
  ExchangeRates? next;
  int requests = 0;

  @override
  Future<ExchangeRates> fetchLatest() async {
    requests++;
    return next ?? (throw StateError('offline'));
  }
}

class _FullStore extends InMemoryAppPreferenceStore {
  @override
  Future<void> write(String key, String value) =>
      Future.error(StateError('storage full'));
}

void main() {
  group('StoredExchangeRateCache', () {
    test('keeps downloaded rates across restarts', () async {
      final store = InMemoryAppPreferenceStore();
      await StoredExchangeRateCache(store).write(_rates('2026-12-11'));

      final restored = StoredExchangeRateCache(store).read()!;
      expect(restored.asOf, DateTime(2026, 12, 11));
      expect(restored.source, 'ECB');
      expect(restored.rateMicros('USD'), 1080000);
      expect(restored.rateMicros('NOK'), 10500000);
      expect(restored.currencies, {'EUR', 'USD', 'NOK'});
    });

    test('starts from the newer of the stored and bundled rates', () async {
      final store = InMemoryAppPreferenceStore();
      await StoredExchangeRateCache(store).write(_rates('2026-12-11'));

      ExchangeRates? startWith(ExchangeRates? bundled) =>
          StoredExchangeRateCache(store, bundled: bundled).read();
      expect(startWith(_rates('2026-12-04'))!.asOf, DateTime(2026, 12, 11));
      expect(startWith(_rates('2027-01-04'))!.asOf, DateTime(2027, 1, 4));
      expect(startWith(null)!.asOf, DateTime(2026, 12, 11));
    });

    test('damaged stored rates fall back to the bundled ones', () {
      for (final raw in [
        'not json',
        '{}',
        '{"date":"2026-12-11","rates":{"USD":0}}',
        '{"date":"soon","rates":{"USD":1.08}}',
        '{"date":"2026-12-11","rates":{"USD":"1.08"}}',
      ]) {
        final store = InMemoryAppPreferenceStore({
          StoredExchangeRateCache.key: raw,
        });
        final bundled = _rates('2026-12-04');
        expect(
          StoredExchangeRateCache(store, bundled: bundled).read(),
          same(bundled),
          reason: raw,
        );
        expect(StoredExchangeRateCache(store).read(), isNull, reason: raw);
      }
    });
  });

  group('ExchangeRateRepository', () {
    ExchangeRateRepository repository(
      ExchangeRateCache cache, {
      ExchangeRateSource? source,
      DateTime? now,
    }) => ExchangeRateRepository(
      source: source,
      cache: cache,
      now: () => now ?? DateTime(2026, 12, 14, 9),
    );

    test('weekends and the Easter closure are not stale', () {
      bool stale(String date, DateTime now) => repository(
        InMemoryExchangeRateCache(),
        now: now,
      ).isStale(_rates(date));
      // Friday's rates on Sunday and on Monday morning.
      expect(stale('2026-12-11', DateTime(2026, 12, 13, 23)), isFalse);
      expect(stale('2026-12-11', DateTime(2026, 12, 14, 9)), isFalse);
      // Maundy Thursday's rates until the Tuesday after Easter.
      expect(stale('2027-03-25', DateTime(2027, 3, 30, 12)), isFalse);
      expect(stale('2027-03-25', DateTime(2027, 3, 31, 0, 1)), isTrue);
    });

    test('newer rates replace the old ones and are kept', () async {
      final cache = InMemoryExchangeRateCache(_rates('2026-12-10'));
      final source = _Source()..next = _rates('2026-12-11');
      final state = await repository(cache, source: source).refresh();
      expect(state.rates!.asOf, DateTime(2026, 12, 11));
      expect(cache.read(), same(source.next));
    });

    test('an older or repeated answer changes nothing', () async {
      final current = _rates('2026-12-11');
      for (final date in ['2026-12-11', '2026-12-10']) {
        final cache = InMemoryExchangeRateCache(current);
        final source = _Source()..next = _rates(date, usd: 9);
        final state = await repository(cache, source: source).refresh();
        expect(state.rates, same(current), reason: date);
      }
    });

    test('a failed refresh keeps the last rates and their real date', () async {
      final old = _rates('2026-12-01');
      final state = await repository(
        InMemoryExchangeRateCache(old),
        source: _Source(),
      ).refresh();
      expect(state, RatesAvailable(old, isStale: true));
    });

    test('a failed refresh with nothing stored invents no rates', () async {
      final state = await repository(
        InMemoryExchangeRateCache(),
        source: _Source(),
      ).refresh();
      expect(state, isA<RatesUnavailable>());
      expect(state.rates, isNull);
    });

    test('new rates are used even when they cannot be saved', () async {
      final source = _Source()..next = _rates('2026-12-11');
      final state = await repository(
        StoredExchangeRateCache(_FullStore(), bundled: _rates('2026-12-04')),
        source: source,
      ).refresh();
      expect(state.rates!.asOf, DateTime(2026, 12, 11));
    });
  });

  group('refreshIfDue', () {
    late DateTime now;
    late _Source source;

    ProviderContainer container({ExchangeRates? cached, bool online = true}) {
      now = DateTime(2026, 12, 14, 9);
      source = _Source();
      final c = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          if (online) exchangeRateSourceProvider.overrideWithValue(source),
          exchangeRateCacheProvider.overrideWithValue(
            InMemoryExchangeRateCache(cached),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('asks at most once an hour, also after a failure', () async {
      final c = container(cached: _rates('2026-12-11'));
      final notifier = c.read(exchangeRatesProvider.notifier);
      await notifier.refreshIfDue();
      await notifier.refreshIfDue();
      expect(source.requests, 1);

      now = now.add(const Duration(hours: 1));
      source.next = _rates('2026-12-14');
      await notifier.refreshIfDue();
      expect(source.requests, 2);
      expect(c.read(exchangeRatesProvider).rates!.asOf, DateTime(2026, 12, 14));
    });

    test("doesn't ask again once today's rates are here", () async {
      final c = container(cached: _rates('2026-12-14'));
      await c.read(exchangeRatesProvider.notifier).refreshIfDue();
      expect(source.requests, 0);
    });

    test('does nothing without a source', () async {
      final c = container(online: false);
      await c.read(exchangeRatesProvider.notifier).refreshIfDue();
      expect(c.read(exchangeRatesProvider), isA<RatesUnavailable>());
    });
  });

  group('ConversionNote', () {
    final rates = _rates('2026-12-11');

    test('names the source and the real rate date', () {
      expect(
        ConversionNote.describe(
          isEstimate: true,
          rateState: RatesAvailable(rates),
        ),
        'Estimate · ECB rates, Dec 11, 2026',
      );
    });

    test('says when rates may be outdated', () {
      expect(
        ConversionNote.describe(
          isEstimate: true,
          rateState: RatesAvailable(rates, isStale: true),
        ),
        'Estimate · ECB rates, Dec 11, 2026 · may be outdated',
      );
    });

    test('never presents current rates as historical ones', () {
      expect(
        ConversionNote.describe(
          isEstimate: true,
          rateState: RatesAvailable(rates),
          coversPast: true,
        ),
        'Estimate · past months also use ECB rates, Dec 11, 2026',
      );
    });

    test('reports what an incomplete total leaves out', () {
      expect(
        ConversionNote.describe(
          isEstimate: false,
          rateState: const RatesUnavailable('offline'),
          excludedCount: 2,
          missingCurrencies: {'RUB', 'NOK'},
        ),
        'Excludes 2 subscriptions in NOK, RUB (no rate)',
      );
    });
  });
}
