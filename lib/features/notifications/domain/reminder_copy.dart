import 'package:flutter/foundation.dart';

import '../../../core/money/money.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_labels.dart';
import '../../../shared/models/billing_cycle.dart';

/// A notification's visible text.
@immutable
class ReminderContent {
  const ReminderContent(this.title, this.body);

  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is ReminderContent && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(title, body);

  @override
  String toString() => 'ReminderContent($title / $body)';
}

/// All renewal-reminder wording (specification section 6.6).
///
/// Neutral and factual: an "expected charge" in the subscription's
/// **original** currency (never a converted estimate), no urgency, no usage
/// claims and no guarantees. With `hideDetails`, the text never contains a
/// service name, price or date.
abstract final class ReminderCopy {
  /// Generic subject used when details are hidden.
  static const String genericSubject = 'A subscription';

  static const String hiddenBody = 'Open Billfern for details.';

  /// Redacted lock-screen version on Android (N2).
  static const String lockScreenTitle = 'A subscription renews soon';

  static const ReminderContent replenish = ReminderContent(
    'Renewal reminders',
    'Open Billfern to keep your renewal reminders up to date.',
  );

  /// A reminder [offsetDays] before (0: on) [renewalDate].
  static ReminderContent renewal({
    required String name,
    required Money price,
    required DateTime renewalDate,
    required int offsetDays,
    required bool hideDetails,
    String? locale,
  }) {
    final when = _when(offsetDays);
    if (hideDetails) {
      return ReminderContent('$genericSubject renews $when', hiddenBody);
    }
    final amount = CurrencyFormatter.format(price, locale: locale);
    final body = offsetDays == 0
        ? 'Expected charge: $amount.'
        : 'Expected charge: $amount on '
              '${DateLabels.weekdayShortDate(renewalDate)}.';
    return ReminderContent('${displayName(name)} renews $when', body);
  }

  /// The extra 30-day reminder of an annual (long-cycle) plan.
  static ReminderContent annualExtra({
    required String name,
    required Money price,
    required BillingCycle cycle,
    required DateTime renewalDate,
    required int offsetDays,
    required bool hideDetails,
    String? locale,
  }) {
    final when = _when(offsetDays);
    if (hideDetails) {
      return ReminderContent('$genericSubject renews $when', hiddenBody);
    }
    final service = displayName(name);
    final title = cycle == BillingCycle.yearly
        ? 'Your yearly $service plan renews $when'
        : 'Your $service plan (${cycle.label.toLowerCase()}) renews $when';
    final amount = CurrencyFormatter.format(price, locale: locale);
    return ReminderContent(
      title,
      'Expected charge: $amount on ${DateLabels.shortDate(renewalDate)}. '
      'A good time to review it.',
    );
  }

  /// [name] on one line, trimmed; [genericSubject] when empty.
  static String displayName(String name) {
    final clean = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.isEmpty ? genericSubject : clean;
  }

  static String _when(int days) => switch (days) {
    0 => 'today',
    1 => 'tomorrow',
    _ => 'in $days days',
  };
}
