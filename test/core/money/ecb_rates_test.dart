import 'dart:io';

import 'package:billfern/core/money/currency.dart';
import 'package:billfern/core/money/currency_converter.dart';
import 'package:billfern/core/money/ecb_rates.dart';
import 'package:billfern/core/money/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _xml = '''
<Cube><Cube time='2026-12-11'>
  <Cube currency='USD' rate='1.0820'/>
  <Cube currency='NOK' rate='10.7260'/>
  <Cube currency='JPY' rate='174.42'/>
</Cube></Cube>''';

void main() {
  group('EcbRates.parse', () {
    test('reads the date, source and rates per euro', () {
      final rates = EcbRates.parse(_xml);
      expect(rates.baseCurrency, 'EUR');
      expect(rates.asOf, DateTime(2026, 12, 11));
      expect(rates.source, 'ECB');
      expect(rates.rateMicros('USD'), 1082000);
      expect(rates.rateMicros('EUR'), 1000000);
      expect(rates.currencies, {'EUR', 'USD', 'NOK', 'JPY'});
    });

    test('refuses anything doubtful instead of guessing', () {
      final broken = {
        'an error page': '<html>Service unavailable</html>',
        'nothing': '',
        'no rates': "<Cube time='2026-12-11'></Cube>",
        'an impossible date': _xml.replaceFirst('2026-12-11', '2026-02-30'),
        'several days': '$_xml$_xml',
        'a zero rate': _xml.replaceFirst('1.0820', '0'),
        'a negative rate': _xml.replaceFirst('1.0820', '-1.08'),
        'a rate that is not a number': _xml.replaceFirst('1.0820', 'N/A'),
        'a missing US dollar': _xml.replaceFirst('USD', 'SEK'),
      };
      for (final MapEntry(key: what, value: xml) in broken.entries) {
        expect(() => EcbRates.parse(xml), throwsFormatException, reason: what);
      }
    });
  });

  group('the bundled snapshot', () {
    final rates = EcbRates.parse(
      File(EcbRates.bundledAsset).readAsStringSync(),
    );

    test('is a complete, dated ECB publication', () {
      expect(rates.asOf.isBefore(DateTime(2026, 12, 11)), isFalse);
      expect(rates.asOf.weekday, lessThanOrEqualTo(DateTime.friday));
    });

    test('covers every currency Billfern offers', () {
      for (final currency in Currency.supported) {
        expect(rates.supports(currency.code), isTrue, reason: currency.code);
      }
    });
  });

  group('conversion through the euro', () {
    final rates = EcbRates.parse(_xml);

    Money? convert(Money amount, String to) =>
        CurrencyConverter.convert(amount, to, rates);

    test('stays in whole minor units and rounds once', () {
      // 100.00 EUR × 1.0820.
      expect(
        convert(const Money(10000, 'EUR'), 'USD'),
        const Money(10820, 'USD'),
      );
      // 199.00 NOK ÷ 10.7260 × 1.0820 = 20.0744… USD.
      expect(
        convert(const Money(19900, 'NOK'), 'USD'),
        const Money(2007, 'USD'),
      );
      // Yen have no minor units: 10.00 EUR × 174.42 = 1744.2.
      expect(
        convert(const Money(1000, 'EUR'), 'JPY'),
        const Money(1744, 'JPY'),
      );
    });

    test('a currency the ECB does not publish is never converted', () {
      expect(convert(const Money(1000, 'RUB'), 'EUR'), isNull);
      expect(convert(const Money(1000, 'EUR'), 'RUB'), isNull);
      expect(
        convert(const Money(1000, 'RUB'), 'RUB'),
        const Money(1000, 'RUB'),
      );
    });
  });

  group('EcbExchangeRateSource', () {
    test('asks only for the public file, with no user data', () async {
      late http.Request sent;
      final source = EcbExchangeRateSource(
        MockClient((request) async {
          sent = request;
          return http.Response(_xml, 200);
        }),
      );
      expect((await source.fetchLatest()).asOf, DateTime(2026, 12, 11));
      expect(sent.method, 'GET');
      expect(
        '${sent.url}',
        'https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml',
      );
      expect(sent.body, isEmpty);
    });

    test('a server error is a failure, whatever the body says', () {
      final source = EcbExchangeRateSource(
        MockClient((_) async => http.Response(_xml, 503)),
      );
      expect(source.fetchLatest(), throwsA(isA<http.ClientException>()));
    });
  });
}
