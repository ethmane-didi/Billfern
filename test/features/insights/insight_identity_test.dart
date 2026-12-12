import 'package:billfern/core/money/exchange_rates.dart';
import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_identity.dart';
import 'package:billfern/features/insights/domain/insight_math.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_rates.dart';
import 'insight_fixtures.dart';

void main() {
  group('FNV-1a 64-bit', () {
    test('matches the published test vectors', () {
      expect(InsightIdentity.fnv1a64(''), 'cbf29ce484222325');
      expect(InsightIdentity.fnv1a64('a'), 'af63dc4c8601ec8c');
      expect(InsightIdentity.fnv1a64('billfern'), 'f7df7e8e3e9b1c95');
    });

    test('is deterministic and always 16 hex digits', () {
      final a = InsightIdentity.fingerprint(['x', 'y']);
      expect(InsightIdentity.fingerprint(['x', 'y']), a);
      expect(InsightIdentity.fingerprint(['xy']), isNot(a));
      expect(a, matches(RegExp(r'^[0-9a-f]{16}$')));
    });
  });

  group('stable ids', () {
    test('sort and de-duplicate subscription ids, then add the scope', () {
      expect(
        InsightIdentity.id(InsightKind.overlappingServices, ['b', 'a', 'b']),
        'overlappingServices:a,b',
      );
      expect(
        InsightIdentity.id(InsightKind.annualRenewal, [
          'pro',
        ], InsightIdentity.dateKey(DateTime(2026, 12, 3))),
        'annualRenewal:pro:2026-12-03',
      );
    });
  });

  group('subscription evidence keys', () {
    final base = sub('s', 1599, name: 'Stream');

    test('change with price, currency, cycle, status and history', () {
      final key = InsightIdentity.subscriptionKey(base);
      for (final changed in [
        base.copyWith(priceMinor: 1699),
        base.copyWith(currencyCode: 'EUR'),
        base.copyWith(billingCycle: BillingCycle.yearly),
        base.pause(today),
        base.end(today),
        base.copyWith(priceMinor: 1699).revisedFrom(base, today),
      ]) {
        expect(InsightIdentity.subscriptionKey(changed), isNot(key));
      }
    });

    test('ignore names and notes (renaming is not new evidence)', () {
      final key = InsightIdentity.subscriptionKey(base);
      expect(
        InsightIdentity.subscriptionKey(
          base.copyWith(name: 'Renamed', notes: 'Shared with family'),
        ),
        key,
      );
    });
  });

  test('new or ageing rates never change the key, missing rates do', () {
    String key(ExchangeRateState state) => InsightIdentity.rateStateKey(state);
    final rates = mockRates.rates!;
    final tomorrow = testRates(today.add(const Duration(days: 1)));
    expect(key(RatesAvailable(tomorrow)), key(RatesAvailable(rates)));
    expect(
      key(RatesAvailable(rates, isStale: true)),
      key(RatesAvailable(rates)),
    );
    expect(
      key(const RatesUnavailable('test')),
      isNot(key(RatesAvailable(rates))),
    );
  });

  group('basis points (integer maths)', () {
    test('round half away from zero', () {
      expect(InsightMath.basisPoints(1, 3), 3333);
      expect(InsightMath.basisPoints(2, 3), 6667);
      expect(InsightMath.basisPoints(-1, 3), -3333);
      expect(InsightMath.basisPoints(1, 8), 1250);
      expect(InsightMath.basisPoints(1, 20000), 1);
      expect(InsightMath.basisPoints(300, 1299), 2309);
    });

    test('never divide by zero', () {
      expect(InsightMath.basisPoints(5, 0), isNull);
      expect(
        InsightMath.shareOf(const Money(5, 'USD'), const Money(0, 'USD')),
        isNull,
      );
    });

    test('refuse to compare different currencies', () {
      expect(
        () => InsightMath.shareOf(const Money(5, 'USD'), const Money(9, 'EUR')),
        throwsA(isA<CurrencyMismatchError>()),
      );
    });
  });
}
