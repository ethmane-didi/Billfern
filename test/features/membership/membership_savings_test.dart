import 'package:billfern/features/membership/domain/membership_savings.dart';
import 'package:flutter_test/flutter_test.dart';

int? _saving(int? monthly, int? yearly, {String m = 'EUR', String y = 'EUR'}) =>
    MembershipSavings.yearlyPercent(
      monthlyMicros: monthly,
      monthlyCurrency: m,
      yearlyMicros: yearly,
      yearlyCurrency: y,
    );

void main() {
  test('the approved proposal: €2.99 a month, €19.99 a year → 44%', () {
    // 1 − 19.99 / 35.88 = 0.4428…, floored.
    expect(_saving(2990000, 19990000), 44);
  });

  test('floors, never rounds up', () {
    // 1 − 9.99 / 12.00 = 0.1675 → 16 (not 17).
    expect(_saving(1000000, 9990000), 16);
    // 1 − 11.99 / 12.00 = 0.000833… → below 1%: no saving shown.
    expect(_saving(1000000, 11990000), isNull);
  });

  test('no saving when yearly costs as much as or more than 12 months', () {
    expect(_saving(1000000, 12000000), isNull);
    expect(_saving(1000000, 15000000), isNull);
  });

  test('different currencies are never compared', () {
    expect(_saving(2990000, 19990000, y: 'USD'), isNull);
    expect(_saving(2990000, 19990000, m: 'eur'), 44);
  });

  test('a missing or invalid product shows no saving', () {
    expect(_saving(null, 19990000), isNull);
    expect(_saving(2990000, null), isNull);
    expect(_saving(0, 19990000), isNull);
    expect(_saving(2990000, 0), isNull);
    expect(_saving(-1, 19990000), isNull);
    expect(
      MembershipSavings.yearlyPercent(
        monthlyMicros: 2990000,
        monthlyCurrency: null,
        yearlyMicros: 19990000,
        yearlyCurrency: 'EUR',
      ),
      isNull,
    );
  });

  test('large store prices don\'t overflow (exact integers)', () {
    // A zero-decimal currency with very large amounts.
    expect(_saving(9000000000000, 54000000000000, m: 'IDR', y: 'IDR'), 50);
  });
}
