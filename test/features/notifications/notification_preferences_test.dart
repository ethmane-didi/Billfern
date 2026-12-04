import 'dart:math';

import 'package:billfern/features/notifications/data/notification_preferences_repository.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/domain/reminder_rules.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

void main() {
  group('NotificationPreferences', () {
    test('approved defaults (D12)', () {
      const d = NotificationPreferences.defaults;
      expect(d.enabled, isFalse);
      expect(d.offsetsDays, [1, 3]);
      expect(d.renewalDay, isFalse);
      expect(d.reminderMinuteOfDay, 9 * 60);
      expect(d.annualExtra, isTrue);
      expect(d.hideDetails, isFalse);
      expect(d.scopeId, isNull);
      expect(d.lastZoneId, isNull);
      expect(d.legacySeedVersion, 0);
      expect(NotificationPreferences(), d);
    });

    test('custom values are normalized and kept', () {
      final p = NotificationPreferences(
        enabled: true,
        offsetsDays: [30, 7, 1, 7],
        renewalDay: true,
        reminderMinuteOfDay: 18 * 60 + 45,
        annualExtra: false,
        hideDetails: true,
        scopeId: scope,
        lastZoneId: 'Europe/Oslo',
      );
      expect(p.offsetsDays, [1, 7, 30]);
      expect(p.reminderMinuteOfDay, 1125);
      expect(p.copyWith(hideDetails: false).hideDetails, isFalse);
      expect(p.copyWith(hideDetails: false).offsetsDays, [1, 7, 30]);
      expect(() => p.offsetsDays.add(3), throwsUnsupportedError);
    });

    test('an empty offset set is allowed', () {
      expect(NotificationPreferences(offsetsDays: const []).offsetsDays, []);
    });

    test('rejects invalid values', () {
      for (final minute in [-15, 1440, 545, 1]) {
        expect(
          () => NotificationPreferences(reminderMinuteOfDay: minute),
          throwsArgumentError,
          reason: '$minute',
        );
      }
      for (final offset in [0, 2, 5, 31, -1]) {
        expect(
          () => NotificationPreferences(offsetsDays: [offset]),
          throwsArgumentError,
          reason: '$offset',
        );
      }
      expect(
        () => NotificationPreferences(scopeId: 'ABC'),
        throwsArgumentError,
      );
      expect(
        () => NotificationPreferences(lastZoneId: 'Europe /Oslo'),
        throwsArgumentError,
      );
      expect(
        () => NotificationPreferences(legacySeedVersion: -1),
        throwsArgumentError,
      );
    });

    test('scopes are 128-bit lower-case hex from the given source', () {
      final a = ReminderScope.generate(Random(1));
      final b = ReminderScope.generate(Random(1));
      final c = ReminderScope.generate(Random(2));
      expect(ReminderScope.isValid(a), isTrue);
      expect(a, b);
      expect(a, isNot(c));
      expect(ReminderScope.isValid(ReminderScope.generate()), isTrue);
      expect(ReminderScope.isValid(scope.toUpperCase()), isFalse);
      expect(ReminderScope.isValid(scope.substring(1)), isFalse);
    });

    test('codec round trip; unreadable records are rejected', () {
      final p = NotificationPreferences(
        enabled: true,
        offsetsDays: const [3, 14],
        renewalDay: true,
        reminderMinuteOfDay: 7 * 60 + 30,
        annualExtra: false,
        hideDetails: true,
        scopeId: scope,
        lastZoneId: 'America/New_York',
        legacySeedVersion: 1,
      );
      final map = NotificationSettingsCodec.preferencesToMap(p);
      expect(NotificationSettingsCodec.preferencesFromMap(map), p);
      for (final broken in [
        {...map, 'schema': 2},
        {
          ...map,
          'offsetsDays': [2],
        },
        {...map, 'offsetsDays': 'x'},
        {...map, 'reminderMinuteOfDay': 7},
        {...map, 'enabled': 'yes'},
        {...map, 'scopeId': 'nope'},
        {...map}..remove('hideDetails'),
      ]) {
        expect(NotificationSettingsCodec.preferencesFromMap(broken), isNull);
      }
    });
  });

  group('ReminderOverride', () {
    test('the four states and their invariants', () {
      final id = uid(1);
      final d = ReminderOverride.inherit(id);
      final off = ReminderOverride.off(id);
      final c = ReminderOverride.custom(
        id,
        offsetsDays: const [7, 1],
        renewalDay: true,
      );
      expect(d.mode, ReminderOverrideMode.inherit);
      expect(off.mode, ReminderOverrideMode.off);
      expect(c.offsetsDays, [1, 7]);
      expect(c.renewalDay, isTrue);
      expect(d.origin, ReminderOverrideOrigin.user);
      expect(
        () => ReminderOverride.custom(id, offsetsDays: const [2]),
        throwsArgumentError,
      );
      expect(() => ReminderOverride.off(''), throwsArgumentError);
    });

    test('codec round trip; inconsistent records are rejected', () {
      for (final o in [
        ReminderOverride.inherit(uid(1)),
        ReminderOverride.off(uid(1), origin: ReminderOverrideOrigin.legacy),
        ReminderOverride.custom(uid(1), offsetsDays: const [3, 30]),
        ReminderOverride.custom(
          uid(1),
          offsetsDays: const [],
          renewalDay: true,
        ),
      ]) {
        final map = NotificationSettingsCodec.overrideToMap(o);
        expect(NotificationSettingsCodec.overrideFromMap(map), o);
      }
      final base = NotificationSettingsCodec.overrideToMap(
        ReminderOverride.inherit(uid(1)),
      );
      for (final broken in [
        {...base, 'mode': 'sometimes'},
        {
          ...base,
          'offsetsDays': [3],
        },
        {...base, 'renewalDay': true},
        {...base, 'origin': 'cloud'},
        {...base, 'schema': 0},
        {...base, 'subscriptionId': 4},
      ]) {
        expect(NotificationSettingsCodec.overrideFromMap(broken), isNull);
      }
    });
  });

  group('legacy reminder interpretation (D1, Q1)', () {
    ReminderOverride seed(ReminderPreference legacy) => LegacyReminders.seedFor(
      rsub(1, anchor: DateTime(2026, 12, 10), reminder: legacy),
    );

    test('every legacy value maps to its equivalent', () {
      expect(seed(ReminderPreference.none).mode, ReminderOverrideMode.off);
      final sameDay = seed(ReminderPreference.sameDay);
      expect(sameDay.mode, ReminderOverrideMode.custom);
      expect(sameDay.offsetsDays, isEmpty);
      expect(sameDay.renewalDay, isTrue);
      expect(seed(ReminderPreference.oneDayBefore).offsetsDays, [1]);
      expect(seed(ReminderPreference.threeDaysBefore).offsetsDays, [3]);
      expect(seed(ReminderPreference.oneWeekBefore).offsetsDays, [7]);
      for (final legacy in ReminderPreference.values) {
        expect(seed(legacy).origin, ReminderOverrideOrigin.legacy);
      }
    });

    test('"1 day before" is preserved as Custom {1}, not the default', () {
      final sub = rsub(1, anchor: DateTime(2026, 12, 10));
      final effective = ReminderRules.resolve(sub, prefs(), null);
      expect(effective.offsets.map((o) => o.days), [1]);
      expect(effective.mode, ReminderOverrideMode.custom);
    });

    test('a stored record always wins over the legacy field', () {
      final sub = rsub(
        1,
        anchor: DateTime(2026, 12, 10),
        reminder: ReminderPreference.none,
      );
      final records = inherit([sub]);
      expect(
        LegacyReminders.effective(sub, records).mode,
        ReminderOverrideMode.inherit,
      );
      expect(
        ReminderRules.resolve(
          sub,
          prefs(),
          records[sub.id],
        ).offsets.map((o) => o.days),
        [1, 3],
      );
    });

    test('import is idempotent and skips ended, existing and unreadable', () {
      final a = rsub(1, anchor: DateTime(2026, 12, 10));
      final b = rsub(
        2,
        anchor: DateTime(2026, 12, 11),
        reminder: ReminderPreference.none,
      );
      final ended = rsub(
        3,
        anchor: DateTime(2026, 12, 12),
        endedOn: DateTime(2026, 11, 1),
      );
      final paused = rsub(
        4,
        anchor: DateTime(2026, 12, 13),
        pausedOn: DateTime(2026, 11, 2),
      );
      final unreadable = rsub(5, anchor: DateTime(2026, 12, 14));
      final first = LegacyReminders.toImport(
        [b, a, ended, paused, unreadable, a],
        const {},
        skip: {unreadable.id},
      );
      expect(first.map((o) => o.subscriptionId), [a.id, b.id, paused.id]);
      final stored = {for (final o in first) o.subscriptionId: o};
      expect(
        LegacyReminders.toImport([a, b, paused], stored),
        isEmpty,
        reason: 'a second import changes nothing',
      );
    });

    test('stale records: removed or ended subscriptions, never paused', () {
      final kept = rsub(1, anchor: DateTime(2026, 12, 10));
      final paused = rsub(
        2,
        anchor: DateTime(2026, 12, 10),
        pausedOn: DateTime(2026, 11, 1),
      );
      final ended = rsub(
        3,
        anchor: DateTime(2026, 12, 10),
        endedOn: DateTime(2026, 11, 1),
      );
      final records = inherit([
        kept,
        paused,
        ended,
        rsub(4, anchor: DateTime(2026, 12, 10)),
      ]);
      expect(LegacyReminders.staleIds(records, [kept, paused, ended]), [
        uid(3),
        uid(4),
      ]);
    });
  });

  group('effective reminders', () {
    final monthly = rsub(1, anchor: DateTime(2026, 12, 10));
    final yearly = rsub(
      2,
      anchor: DateTime(2027, 1, 15),
      cycle: BillingCycle.yearly,
    );

    test('Default uses the global offsets and renewal day', () {
      final e = ReminderRules.resolve(
        monthly,
        prefs(offsets: const [3, 7], renewalDay: true),
        ReminderOverride.inherit(monthly.id),
      );
      expect(e.offsets.map((o) => o.days), [0, 3, 7]);
      expect(e.offsets.every((o) => o.kind == ReminderKind.renewal), isTrue);
    });

    test('Off gives none; Custom uses its own offsets', () {
      expect(
        ReminderRules.resolve(
          monthly,
          prefs(),
          ReminderOverride.off(monthly.id),
        ).isEmpty,
        isTrue,
      );
      final e = ReminderRules.resolve(
        monthly,
        prefs(renewalDay: true),
        ReminderOverride.custom(monthly.id, offsetsDays: const [14]),
      );
      expect(e.offsets.map((o) => o.days), [14]);
    });

    test('annual extra: added for long cycles, merged with 30, global', () {
      final base = ReminderRules.resolve(
        yearly,
        prefs(),
        ReminderOverride.inherit(yearly.id),
      );
      expect(base.offsets, [
        (days: 1, kind: ReminderKind.renewal),
        (days: 3, kind: ReminderKind.renewal),
        (days: 30, kind: ReminderKind.annualExtra),
      ]);
      final merged = ReminderRules.resolve(
        yearly,
        prefs(offsets: const [30]),
        ReminderOverride.inherit(yearly.id),
      );
      expect(merged.offsets, [(days: 30, kind: ReminderKind.annualExtra)]);
      final withCustom = ReminderRules.resolve(
        yearly,
        prefs(),
        ReminderOverride.custom(yearly.id, offsetsDays: const [7]),
      );
      expect(withCustom.offsets.map((o) => o.days), [7, 30]);
      final off = ReminderRules.resolve(
        yearly,
        prefs(annualExtra: false),
        ReminderOverride.inherit(yearly.id),
      );
      expect(off.offsets.map((o) => o.days), [1, 3]);
      // Monthly plans never get the annual extra.
      expect(
        ReminderRules.resolve(
          monthly,
          prefs(),
          ReminderOverride.inherit(monthly.id),
        ).offsets.map((o) => o.days),
        [1, 3],
      );
      // Six-monthly plans are long-cycle too.
      expect(
        ReminderRules.isLongCycle(
          const BillingCycle.custom(6, BillingUnit.month),
        ),
        isTrue,
      );
      expect(ReminderRules.isLongCycle(BillingCycle.quarterly), isFalse);
    });

    test('paused and ended subscriptions get none', () {
      final paused = rsub(
        3,
        anchor: DateTime(2026, 12, 10),
        pausedOn: DateTime(2026, 11, 1),
      );
      final ended = rsub(
        4,
        anchor: DateTime(2026, 12, 10),
        endedOn: DateTime(2026, 11, 1),
      );
      for (final sub in [paused, ended]) {
        expect(
          ReminderRules.resolve(
            sub,
            prefs(),
            ReminderOverride.inherit(sub.id),
          ).isEmpty,
          isTrue,
        );
      }
    });

    test('cycle clamp (section 6.4)', () {
      expect(ReminderRules.minimumCycleDays(BillingCycle.weekly), 7);
      expect(ReminderRules.minimumCycleDays(BillingCycle.monthly), 28);
      expect(ReminderRules.minimumCycleDays(BillingCycle.quarterly), 89);
      expect(ReminderRules.minimumCycleDays(BillingCycle.yearly), 365);
      expect(
        ReminderRules.minimumCycleDays(
          const BillingCycle.custom(2, BillingUnit.week),
        ),
        14,
      );
      expect(
        ReminderRules.minimumCycleDays(
          const BillingCycle.custom(10, BillingUnit.day),
        ),
        10,
      );
      expect(
        ReminderRules.minimumCycleDays(
          const BillingCycle.custom(6, BillingUnit.month),
        ),
        181,
      );
      expect(
        ReminderRules.minimumCycleDays(
          const BillingCycle.custom(14, BillingUnit.month),
        ),
        424,
      );

      final all = prefs(offsets: ReminderOffsets.choices, renewalDay: true);
      final weekly = rsub(
        5,
        anchor: DateTime(2026, 11, 26),
        cycle: BillingCycle.weekly,
      );
      final w = ReminderRules.resolve(
        weekly,
        all,
        ReminderOverride.inherit(weekly.id),
      );
      expect(w.offsets.map((o) => o.days), [0, 1, 3]);
      expect(w.clampedOut, [7, 14, 30]);
      final m = ReminderRules.resolve(
        monthly,
        all,
        ReminderOverride.inherit(monthly.id),
      );
      expect(m.offsets.map((o) => o.days), [0, 1, 3, 7, 14]);
      expect(m.clampedOut, [30]);
      final tenDays = rsub(
        6,
        anchor: DateTime(2026, 11, 26),
        cycle: const BillingCycle.custom(10, BillingUnit.day),
      );
      expect(
        ReminderRules.resolve(
          tenDays,
          all,
          ReminderOverride.inherit(tenDays.id),
        ).offsets.map((o) => o.days),
        [0, 1, 3, 7],
      );
    });
  });
}
