import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/presentation/reminder_settings_copy.dart';
import 'package:billfern/features/notifications/presentation/subscription_reminder_copy.dart';
import 'package:billfern/features/notifications/presentation/widgets/subscription_reminder_sheet.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

void main() {
  group('phrase', () {
    test('lists days, the renewal day and nothing', () {
      expect(SubscriptionReminderCopy.phrase([3]), '3 days before');
      expect(SubscriptionReminderCopy.phrase([1]), '1 day before');
      expect(SubscriptionReminderCopy.phrase([3, 1]), '1 and 3 days before');
      expect(
        SubscriptionReminderCopy.phrase([1, 3, 30, 0]),
        '1, 3 and 30 days before, and on the day',
      );
      expect(SubscriptionReminderCopy.phrase([0]), 'On the renewal day');
      expect(SubscriptionReminderCopy.phrase([]), isNull);
    });

    test('the default summary follows the preferences', () {
      expect(
        SubscriptionReminderCopy.defaultSummary(prefs()),
        'Default: 1 and 3 days before',
      );
      expect(
        SubscriptionReminderCopy.defaultSummary(prefs(offsets: [])),
        'Default: no days selected',
      );
    });
  });

  group('summary', () {
    final monthly = rsub(1, anchor: DateTime(2026, 12, 10));

    test('Default uses the global days (and the annual extra)', () {
      final s = SubscriptionReminderCopy.summary(
        monthly,
        prefs(),
        ReminderOverride.inherit(monthly.id),
      );
      expect(s.value, '1 and 3 days before');
      expect(s.caption, 'Default: follows your reminder settings');
      expect(s.globalNote, isNull);

      final yearly = rsub(
        2,
        cycle: BillingCycle.yearly,
        anchor: DateTime(2027, 3, 1),
      );
      expect(
        SubscriptionReminderCopy.summary(
          yearly,
          prefs(),
          ReminderOverride.inherit(yearly.id),
        ).value,
        '1, 3 and 30 days before',
      );
    });

    test('Custom, Off and an empty Custom choice', () {
      expect(
        SubscriptionReminderCopy.summary(
          monthly,
          prefs(),
          ReminderOverride.custom(monthly.id, offsetsDays: [7]),
        ).value,
        '7 days before',
      );
      final off = SubscriptionReminderCopy.summary(
        monthly,
        prefs(),
        ReminderOverride.off(monthly.id),
      );
      expect(off.value, 'Off');
      expect(off.caption, 'Off for this subscription');
      expect(
        SubscriptionReminderCopy.summary(
          monthly,
          prefs(),
          ReminderOverride.custom(monthly.id, offsetsDays: const []),
        ).value,
        'No reminders',
      );
    });

    test('offsets longer than the cycle are left out', () {
      final weekly = rsub(
        3,
        cycle: BillingCycle.weekly,
        anchor: DateTime(2026, 11, 30),
      );
      expect(
        SubscriptionReminderCopy.summary(
          weekly,
          prefs(),
          ReminderOverride.custom(weekly.id, offsetsDays: [1, 7, 14]),
        ).value,
        '1 day before',
      );
    });

    test('an imported legacy choice says where it came from', () {
      final legacy = rsub(
        4,
        anchor: DateTime(2026, 12, 10),
        reminder: ReminderPreference.oneWeekBefore,
      );
      final choice = LegacyReminders.seedFor(legacy);
      final s = SubscriptionReminderCopy.summary(legacy, prefs(), choice);
      expect(s.value, '7 days before');
      expect(s.caption, 'Kept from your earlier reminder choice');
    });

    test('paused subscriptions and reminders turned off globally', () {
      final paused = rsub(
        5,
        anchor: DateTime(2026, 12, 10),
        pausedOn: DateTime(2026, 11, 1),
      );
      expect(
        SubscriptionReminderCopy.summary(
          paused,
          prefs(),
          ReminderOverride.inherit(paused.id),
        ).value,
        'None while paused',
      );
      final off = prefs().copyWith(enabled: false);
      expect(
        SubscriptionReminderCopy.summary(
          monthly,
          off,
          ReminderOverride.inherit(monthly.id),
        ).globalNote,
        SubscriptionReminderCopy.globalOff,
      );
    });

    test('blocked notifications are named on the row (section 9.4), unless '
        'reminders are off anyway', () {
      final choice = ReminderOverride.inherit(monthly.id);
      expect(
        SubscriptionReminderCopy.summary(
          monthly,
          prefs(),
          choice,
          blocked: true,
        ).globalNote,
        ReminderSettingsCopy.blockedSummary,
      );
      expect(
        SubscriptionReminderCopy.summary(monthly, prefs(), choice).globalNote,
        isNull,
      );
      expect(
        SubscriptionReminderCopy.summary(
          monthly,
          prefs().copyWith(enabled: false),
          choice,
          blocked: true,
        ).globalNote,
        SubscriptionReminderCopy.globalOff,
      );
    });

    test('the clamp caption names the unavailable days', () {
      expect(
        SubscriptionReminderCopy.clampCaption([7, 14, 30]),
        'Not available for this billing period: 7, 14 and 30 days before.',
      );
    });
  });

  group('ReminderChoice', () {
    test('maps to user records and keeps imported choices recognisable', () {
      const custom = ReminderChoice(
        ReminderOverrideMode.custom,
        offsetsDays: [3],
      );
      final record = custom.toOverride(uid(1));
      expect(record.mode, ReminderOverrideMode.custom);
      expect(record.offsetsDays, [3]);
      expect(record.origin, ReminderOverrideOrigin.user);
      expect(
        ReminderChoice.inherit.toOverride(uid(1)),
        ReminderOverride.inherit(uid(1)),
      );

      final imported = ReminderOverride.custom(
        uid(1),
        offsetsDays: [3],
        origin: ReminderOverrideOrigin.legacy,
      );
      expect(ReminderChoice.of(imported).sameAs(imported), isTrue);
      expect(custom.sameAs(imported), isTrue);
      expect(ReminderChoice.inherit.sameAs(imported), isFalse);
    });
  });
}
