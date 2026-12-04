import 'package:billfern/core/money/money.dart';
import 'package:billfern/core/utils/currency_formatter.dart';
import 'package:billfern/features/notifications/domain/reminder_copy.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:flutter_test/flutter_test.dart';

/// Specification section 6.6: neutral, accurate, privacy-aware wording.
void main() {
  setUp(CurrencyFormatter.reset);

  final usd = Money(1599, 'USD');
  final nok = Money(239900, 'NOK');
  final dec31 = DateTime(2026, 12, 31);

  ReminderContent renewal(int days, {bool hide = false, Money? price}) =>
      ReminderCopy.renewal(
        name: 'Netflix',
        price: price ?? usd,
        renewalDate: dec31,
        offsetDays: days,
        hideDetails: hide,
        locale: 'en_US',
      );

  test('days before, tomorrow and today', () {
    expect(
      renewal(3),
      const ReminderContent(
        'Netflix renews in 3 days',
        'Expected charge: \$15.99 on Thu, Dec 31.',
      ),
    );
    expect(renewal(1).title, 'Netflix renews tomorrow');
    expect(renewal(1).body, 'Expected charge: \$15.99 on Thu, Dec 31.');
    expect(
      renewal(0),
      const ReminderContent(
        'Netflix renews today',
        'Expected charge: \$15.99.',
      ),
    );
    expect(renewal(30).title, 'Netflix renews in 30 days');
  });

  test('amounts stay in the original currency', () {
    final body = renewal(3, price: nok).body;
    expect(body, contains(CurrencyFormatter.format(nok, locale: 'en_US')));
    expect(body, isNot(contains('\$')));
    expect(body, isNot(contains('≈')));
  });

  test('annual extra reminders', () {
    final yearly = ReminderCopy.annualExtra(
      name: 'Adobe',
      price: nok,
      cycle: BillingCycle.yearly,
      renewalDate: DateTime(2027, 1, 30),
      offsetDays: 30,
      hideDetails: false,
      locale: 'en_US',
    );
    expect(yearly.title, 'Your yearly Adobe plan renews in 30 days');
    expect(
      yearly.body,
      'Expected charge: ${CurrencyFormatter.format(nok, locale: 'en_US')} '
      'on Jan 30. A good time to review it.',
    );
    final sixMonthly = ReminderCopy.annualExtra(
      name: 'Adobe',
      price: nok,
      cycle: const BillingCycle.custom(6, BillingUnit.month),
      renewalDate: DateTime(2027, 1, 30),
      offsetDays: 30,
      hideDetails: false,
      locale: 'en_US',
    );
    expect(
      sixMonthly.title,
      'Your Adobe plan (every 6 months) renews in 30 days',
    );
  });

  test('hiding details removes the name, price and date everywhere', () {
    final hidden = [
      for (final days in [0, 1, 3, 30]) renewal(days, hide: true),
      ReminderCopy.annualExtra(
        name: 'Netflix',
        price: usd,
        cycle: BillingCycle.yearly,
        renewalDate: dec31,
        offsetDays: 30,
        hideDetails: true,
        locale: 'en_US',
      ),
    ];
    expect(hidden.first.title, 'A subscription renews today');
    expect(hidden[2].title, 'A subscription renews in 3 days');
    for (final content in hidden) {
      final text = '${content.title} ${content.body}';
      expect(content.body, ReminderCopy.hiddenBody);
      for (final secret in ['Netflix', '15.99', '\$', 'Dec', '31', 'Thu']) {
        expect(text, isNot(contains(secret)), reason: text);
      }
    }
  });

  test('names are put on one line; blank names fall back', () {
    expect(
      ReminderCopy.displayName('  Disney+ \n Premium '),
      'Disney+ Premium',
    );
    expect(ReminderCopy.displayName('   '), 'A subscription');
  });

  test('the replenishment notice names nothing', () {
    expect(ReminderCopy.replenish.title, 'Renewal reminders');
    expect(
      ReminderCopy.replenish.body,
      'Open Billfern to keep your renewal reminders up to date.',
    );
  });

  test('banned wording: no urgency, usage claims or guarantees', () {
    final all = [
      for (final days in [0, 1, 3, 7, 14, 30]) ...[
        renewal(days),
        renewal(days, hide: true),
      ],
      ReminderCopy.annualExtra(
        name: 'Adobe',
        price: nok,
        cycle: BillingCycle.yearly,
        renewalDate: DateTime(2027, 1, 30),
        offsetDays: 30,
        hideDetails: false,
        locale: 'en_US',
      ),
      ReminderCopy.replenish,
    ];
    const banned = [
      'act now',
      "don't miss",
      'hurry',
      'cancel now',
      'last chance',
      'urgent',
      'unused',
      "don't use",
      'not using',
      'guarantee',
      'will be charged',
      'refund',
      'save money',
    ];
    for (final content in all) {
      final text = '${content.title} ${content.body}'.toLowerCase();
      for (final phrase in banned) {
        expect(text, isNot(contains(phrase)), reason: text);
      }
    }
  });
}
