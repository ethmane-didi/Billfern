import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:billfern/features/notifications/domain/reminder_planner.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/shared/data/mock_subscriptions.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

/// Specification sections 6 and 7: the pure, deterministic planner.
///
/// Unless stated otherwise: now is Tue 24 Nov 2026 09:00 UTC in a UTC zone,
/// so today is 24 Nov, the window ends on 23 Jan 2027 (day 60) and the
/// lookahead on 22 Feb 2027 (day 90).
void main() {
  ReminderPlan plan(
    List<Subscription> subs, {
    NotificationPreferences? preferences,
    Map<String, ReminderOverride>? overrides,
    DateTime? at,
    ZoneRules zone = utc,
  }) => ReminderPlanner.plan(
    subscriptions: subs,
    preferences: preferences ?? prefs(),
    overrides: overrides ?? inherit(subs),
    now: at ?? now,
    zone: zone,
    locale: 'en_US',
  );

  /// `"<fire date> <offset>"` of each non-notice reminder, in plan order.
  List<String> fires(ReminderPlan p, [String? subscriptionId]) => [
    for (final r in p.reminders)
      if (!r.isReplenishment &&
          (subscriptionId == null || r.subscriptionId == subscriptionId))
        '${day(r.localFireDate)} ${r.offsetDays}',
  ];

  group('defaults and preferences', () {
    test('defaults: 1 and 3 days before at 09:00, nearest first', () {
      final netflix = rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10));
      final p = plan([netflix]);
      expect(fires(p), [
        '2026-12-07 3',
        '2026-12-09 1',
        '2027-01-07 3',
        '2027-01-09 1',
      ]);
      final first = p.reminders.first;
      expect(first.key, '${netflix.id}|renewal|2026-12-10|3');
      expect(first.fireAt, DateTime.utc(2026, 12, 7, 9));
      expect(first.renewalDate, DateTime(2026, 12, 10));
      expect(first.title, 'Netflix renews in 3 days');
      expect(first.body, 'Expected charge: \$15.99 on Thu, Dec 10.');
      // February's reminders fire after the window: one quiet notice at
      // the end of the window.
      expect(p.hasRemindersBeyondWindow, isTrue);
      expect(p.replenishment!.fireAt, DateTime.utc(2027, 1, 23, 9));
      expect(p.reminders.last.isReplenishment, isTrue);
      expect(p.unscheduledCount, 0);
    });

    test('renewal day, every offset and a custom time', () {
      final quarterly = rsub(
        1,
        anchor: DateTime(2027, 1, 20),
        cycle: BillingCycle.quarterly,
      );
      final p = plan(
        [quarterly],
        preferences: prefs(
          offsets: ReminderOffsets.choices,
          renewalDay: true,
          minute: 18 * 60 + 30,
        ),
      );
      expect(fires(p), [
        '2026-12-21 30',
        '2027-01-06 14',
        '2027-01-13 7',
        '2027-01-17 3',
        '2027-01-19 1',
        '2027-01-20 0',
      ]);
      expect(p.reminders.first.fireAt, DateTime.utc(2026, 12, 21, 18, 30));
      expect(p.reminders[5].title, 'Service 1 renews today');
      expect(p.replenishment, isNull, reason: 'nothing beyond the window');
    });

    test('annual plans get the extra 30-day reminder', () {
      final adobe = rsub(
        2,
        name: 'Adobe',
        priceMinor: 239900,
        currency: 'NOK',
        anchor: DateTime(2027, 1, 15),
        cycle: BillingCycle.yearly,
      );
      final p = plan([adobe]);
      expect(fires(p), ['2026-12-16 30', '2027-01-12 3', '2027-01-14 1']);
      final extra = p.reminders.first;
      expect(extra.kind, ReminderKind.annualExtra);
      expect(extra.key, '${adobe.id}|annualExtra|2027-01-15|30');
      expect(extra.title, 'Your yearly Adobe plan renews in 30 days');
      expect(extra.payload.kind, ReminderKind.annualExtra);
      expect(p.replenishment, isNull);

      expect(fires(plan([adobe], preferences: prefs(annualExtra: false))), [
        '2027-01-12 3',
        '2027-01-14 1',
      ]);
      // A regular 30-day reminder merges with the extra one.
      final merged = plan([adobe], preferences: prefs(offsets: const [30]));
      expect(fires(merged), ['2026-12-16 30']);
      expect(merged.reminders.single.kind, ReminderKind.annualExtra);
    });

    test('per-subscription overrides: Default, Off and Custom', () {
      final a = rsub(1, name: 'A', anchor: DateTime(2026, 12, 10));
      final b = rsub(2, name: 'B', anchor: DateTime(2026, 12, 10));
      final c = rsub(3, name: 'C', anchor: DateTime(2026, 12, 10));
      final p = plan(
        [a, b, c],
        overrides: {
          a.id: ReminderOverride.inherit(a.id),
          b.id: ReminderOverride.off(b.id),
          c.id: ReminderOverride.custom(
            c.id,
            offsetsDays: const [7],
            renewalDay: true,
          ),
        },
      );
      expect(fires(p, a.id), [
        '2026-12-07 3',
        '2026-12-09 1',
        '2027-01-07 3',
        '2027-01-09 1',
      ]);
      expect(fires(p, b.id), isEmpty);
      expect(fires(p, c.id), [
        '2026-12-03 7',
        '2026-12-10 0',
        '2027-01-03 7',
        '2027-01-10 0',
      ]);
    });

    test('without a record, the legacy choice applies (never the default)', () {
      Subscription legacy(int n, ReminderPreference r) =>
          rsub(n, anchor: DateTime(2026, 12, 10), reminder: r);
      final none = legacy(1, ReminderPreference.none);
      final sameDay = legacy(2, ReminderPreference.sameDay);
      final oneDay = legacy(3, ReminderPreference.oneDayBefore);
      final threeDays = legacy(4, ReminderPreference.threeDaysBefore);
      final week = legacy(5, ReminderPreference.oneWeekBefore);
      final p = plan([
        none,
        sameDay,
        oneDay,
        threeDays,
        week,
      ], overrides: const {});
      expect(fires(p, none.id), isEmpty);
      expect(fires(p, sameDay.id), ['2026-12-10 0', '2027-01-10 0']);
      expect(fires(p, oneDay.id), ['2026-12-09 1', '2027-01-09 1']);
      expect(fires(p, threeDays.id), ['2026-12-07 3', '2027-01-07 3']);
      expect(fires(p, week.id), ['2026-12-03 7', '2027-01-03 7']);
      // Planning never touches the legacy field (no write-back).
      expect(oneDay.reminder, ReminderPreference.oneDayBefore);
    });

    test('preferences without a scope plan nothing', () {
      final p = plan([
        rsub(1, anchor: DateTime(2026, 12, 10)),
      ], preferences: prefs(scopeId: null));
      expect(p.reminders, isEmpty);
    });
  });

  group('billing cycles and calendar boundaries', () {
    test('weekly plans are clamped and never duplicate a day', () {
      final weekly = rsub(
        1,
        anchor: DateTime(2026, 11, 26),
        cycle: BillingCycle.weekly,
      );
      final p = plan([
        weekly,
      ], preferences: prefs(offsets: ReminderOffsets.choices));
      final reminders = p.reminders.where((r) => !r.isReplenishment);
      expect(reminders.map((r) => r.offsetDays).toSet(), {1, 3});
      final days = reminders.map((r) => r.localFireDate).toList();
      expect(days.toSet(), hasLength(days.length));
      expect(fires(p).take(3), [
        '2026-11-25 1',
        '2026-11-30 3',
        '2026-12-02 1',
      ]);
    });

    test('custom intervals use their own schedule', () {
      final fortnightly = rsub(
        1,
        anchor: DateTime(2026, 12, 1),
        cycle: const BillingCycle.custom(2, BillingUnit.week),
      );
      final p = plan([
        fortnightly,
      ], overrides: custom([fortnightly], const [1, 14]));
      // 14 days isn't shorter than the cycle: only the 1-day reminder.
      expect(fires(p).take(3), [
        '2026-11-30 1',
        '2026-12-14 1',
        '2026-12-28 1',
      ]);
    });

    test('month-end anchors: 31 Jan → 28 Feb → 31 Mar', () {
      final sub = rsub(1, anchor: DateTime(2026, 1, 31));
      final p = plan(
        [sub],
        overrides: custom([sub], const [1]),
        at: DateTime.utc(2027, 1, 20, 9),
      );
      expect(
        p.reminders
            .where((r) => !r.isReplenishment)
            .map((r) => day(r.renewalDate!)),
        ['2027-01-31', '2027-02-28'],
      );
      expect(fires(p), ['2027-01-30 1', '2027-02-27 1']);
      expect(p.hasRemindersBeyondWindow, isTrue, reason: '31 Mar');
    });

    test('29 February anchors in leap and common years', () {
      final leap = rsub(
        1,
        anchor: DateTime(2024, 2, 29),
        startedOn: DateTime(2024, 2, 29),
        cycle: BillingCycle.yearly,
      );
      final in2028 = plan(
        [leap],
        overrides: custom([leap], const [1]),
        at: DateTime.utc(2028, 2, 1, 9),
      );
      expect(fires(in2028), ['2028-02-28 1']);
      expect(in2028.reminders.first.renewalDate, DateTime(2028, 2, 29));
      // The 30-day extra (30 Jan) is already past: never back-filled.
      expect(in2028.reminders.where((r) => r.offsetDays == 30), isEmpty);

      final in2027 = plan(
        [leap],
        overrides: custom([leap], const [1]),
        at: DateTime.utc(2027, 2, 1, 9),
      );
      expect(in2027.reminders.first.renewalDate, DateTime(2027, 2, 28));
      expect(fires(in2027), ['2027-02-27 1']);
    });

    test('offsets across 29 February and the new year', () {
      Subscription monthly(DateTime anchor) =>
          rsub(1, anchor: anchor, startedOn: DateTime(2026, 1, 1));
      final leapYear = monthly(DateTime(2028, 3, 2));
      expect(
        fires(
          plan(
            [leapYear],
            overrides: custom([leapYear], const [3]),
            at: DateTime.utc(2028, 2, 20, 9),
          ),
        ).first,
        '2028-02-28 3',
      );
      final commonYear = monthly(DateTime(2027, 3, 2));
      expect(
        fires(
          plan(
            [commonYear],
            overrides: custom([commonYear], const [3]),
            at: DateTime.utc(2027, 2, 20, 9),
          ),
        ).first,
        '2027-02-27 3',
      );
      final newYear = monthly(DateTime(2027, 1, 2));
      expect(
        fires(plan([newYear], overrides: custom([newYear], const [3]))).first,
        '2026-12-30 3',
      );
    });
  });

  group('time', () {
    test('past reminders are never planned and the 60-second lead holds', () {
      final sub = rsub(1, anchor: DateTime(2026, 11, 25));
      final overrides = custom([sub], const [1, 3]);
      bool hasTomorrow(DateTime at) => plan(
        [sub],
        overrides: overrides,
        at: at,
      ).reminders.any((r) => r.key == '${sub.id}|renewal|2026-11-25|1');

      // The 1-day reminder fires today at 09:00:00 UTC.
      expect(hasTomorrow(DateTime.utc(2026, 11, 24, 8, 58, 59)), isTrue);
      expect(hasTomorrow(DateTime.utc(2026, 11, 24, 8, 59)), isFalse);
      expect(hasTomorrow(DateTime.utc(2026, 11, 24, 8, 59, 30)), isFalse);
      expect(hasTomorrow(DateTime.utc(2026, 11, 24, 9)), isFalse);
      // The 3-day reminder (22 Nov) is never back-filled.
      expect(
        plan(
          [sub],
          overrides: overrides,
        ).reminders.any((r) => r.key == '${sub.id}|renewal|2026-11-25|3'),
        isFalse,
      );
      for (final r in plan([sub], overrides: overrides).reminders) {
        expect(r.fireAt.isAfter(now.add(const Duration(seconds: 60))), isTrue);
      }
    });

    test('the window includes day 60 and excludes day 61', () {
      final p60 = rsub(
        1,
        anchor: DateTime(2027, 1, 24),
        cycle: BillingCycle.yearly,
      );
      final p61 = rsub(
        2,
        anchor: DateTime(2027, 1, 25),
        cycle: BillingCycle.yearly,
      );
      final p = plan(
        [p60, p61],
        preferences: prefs(annualExtra: false),
        overrides: custom([p60, p61], const [1]),
      );
      expect(fires(p, p60.id), ['2027-01-23 1']);
      expect(fires(p, p61.id), isEmpty);
      expect(p.hasRemindersBeyondWindow, isTrue);
      expect(p.replenishment!.fireAt, DateTime.utc(2027, 1, 23, 9));
      expect(p.reminders.last.isReplenishment, isTrue);
    });

    test('fire times follow the zone and its daylight saving', () {
      final sub = rsub(1, anchor: DateTime(2027, 3, 30));
      final p = plan(
        [sub],
        overrides: custom([sub], const [1, 3]),
        zone: oslo,
        at: DateTime.utc(2027, 3, 20, 8),
      );
      final march = p.reminders.where(
        (r) => r.renewalDate == DateTime(2027, 3, 30),
      );
      expect(march.map((r) => r.fireAt), [
        DateTime.utc(2027, 3, 27, 8), // 09:00 CET
        DateTime.utc(2027, 3, 29, 7), // 09:00 CEST
      ]);

      final ny = plan(
        [rsub(2, anchor: DateTime(2026, 12, 10))],
        overrides: custom([rsub(2, anchor: DateTime(2026, 12, 10))], const [1]),
        zone: newYork,
      );
      expect(ny.reminders.first.fireAt, DateTime.utc(2026, 12, 9, 14));
    });

    test('a reminder time skipped by the clock change moves forward', () {
      final sub = rsub(1, anchor: DateTime(2027, 3, 29));
      final p = plan(
        [sub],
        preferences: prefs(minute: 2 * 60 + 30),
        overrides: custom([sub], const [1]),
        zone: oslo,
        at: DateTime.utc(2027, 3, 20, 8),
      );
      final r = p.reminders.firstWhere(
        (r) => r.renewalDate == DateTime(2027, 3, 29),
      );
      expect(r.localFireDate, DateTime(2027, 3, 28));
      expect(r.fireAt, DateTime.utc(2027, 3, 28, 1, 30)); // 03:30 CEST
    });

    test('a 30-minute daylight-saving zone', () {
      final sub = rsub(1, anchor: DateTime(2026, 10, 5));
      final p = plan(
        [sub],
        preferences: prefs(minute: 2 * 60 + 15),
        overrides: custom([sub], const [1]),
        zone: lordHowe,
        at: DateTime.utc(2026, 9, 20),
      );
      final r = p.reminders.firstWhere(
        (r) => r.renewalDate == DateTime(2026, 10, 5),
      );
      expect(r.fireAt, DateTime.utc(2026, 10, 3, 15, 45)); // 02:45 local
    });

    test('"today" is the local date in the zone', () {
      // 23:30 UTC on 24 Nov is already 25 Nov 08:30 in Tokyo, so a
      // renewal-day reminder for 25 Nov at 09:00 local is still ahead.
      final sub = rsub(1, anchor: DateTime(2026, 11, 25));
      final p = plan(
        [sub],
        overrides: custom([sub], const [], renewalDay: true),
        zone: tokyo,
        at: DateTime.utc(2026, 11, 24, 23, 30),
      );
      expect(p.reminders.first.localFireDate, DateTime(2026, 11, 25));
      expect(p.reminders.first.fireAt, DateTime.utc(2026, 11, 25));
    });

    test('changing zone keeps keys and ids but changes the schedule', () {
      final sub = rsub(1, anchor: DateTime(2026, 12, 10));
      final a = plan([sub], zone: oslo);
      final b = plan([sub], zone: newYork);
      expect(b.reminders.map((r) => r.key), a.reminders.map((r) => r.key));
      expect(
        b.reminders.map((r) => r.notificationId),
        a.reminders.map((r) => r.notificationId),
      );
      for (var i = 0; i < a.reminders.length; i++) {
        expect(b.reminders[i].fireAt, isNot(a.reminders[i].fireAt));
        expect(b.reminders[i].fingerprint, isNot(a.reminders[i].fingerprint));
      }
    });
  });

  group('cap, priority and the replenishment notice', () {
    /// Yearly plans renewing on consecutive days from 26 Nov, each with a
    /// single 1-day reminder: one reminder per subscription, nothing beyond
    /// the window.
    List<Subscription> daily(int count, {int from = 0}) => [
      for (var i = from; i < from + count; i++)
        rsub(
          i,
          name: 'Plan ${i.toString().padLeft(2, '0')}',
          anchor: DateTime(2026, 11, 26 + i),
          cycle: BillingCycle.yearly,
        ),
    ];
    final yearlyPrefs = prefs(annualExtra: false);
    final beyond = rsub(
      99,
      name: 'Later',
      anchor: DateTime(2027, 2, 10),
      cycle: BillingCycle.yearly,
    );

    test('exactly 48 reminders: all kept, no notice', () {
      final subs = daily(48);
      final p = plan(
        subs,
        preferences: yearlyPrefs,
        overrides: custom(subs, const [1]),
      );
      expect(p.reminders, hasLength(48));
      expect(p.replenishment, isNull);
      expect(p.unscheduledCount, 0);
    });

    test('over the cap: the 47 nearest plus the notice at the 48th time', () {
      final subs = daily(49);
      final p = plan(
        subs,
        preferences: yearlyPrefs,
        overrides: custom(subs, const [1]),
      );
      expect(p.reminders, hasLength(ReminderLimits.maxPending));
      final kept = p.reminders.where((r) => !r.isReplenishment).toList();
      expect(kept, hasLength(47));
      expect(kept.map((r) => r.subscriptionId), [
        for (var i = 0; i < 47; i++) uid(i),
      ]);
      // The 48th reminder (index 47) would fire on 11 Jan.
      expect(p.replenishment!.fireAt, DateTime.utc(2027, 1, 11, 9));
      expect(p.replenishment!.localFireDate, DateTime(2027, 1, 11));
      expect(p.unscheduledCount, 2);
    });

    test('48 reminders plus some beyond the window: the notice takes the '
        '48th slot, never an earlier one', () {
      final subs = [...daily(48), beyond];
      final p = plan(
        subs,
        preferences: yearlyPrefs,
        overrides: custom(subs, const [1]),
      );
      expect(p.reminders, hasLength(48));
      expect(p.replenishment!.fireAt, DateTime.utc(2027, 1, 11, 9));
      expect(p.unscheduledCount, 1);
      for (final r in p.reminders.where((r) => !r.isReplenishment)) {
        expect(r.fireAt.isBefore(p.replenishment!.fireAt), isTrue);
      }
    });

    test('fewer than 48: nothing is displaced; the notice fires at the end '
        'of the window', () {
      final subs = [...daily(47), beyond];
      final p = plan(
        subs,
        preferences: yearlyPrefs,
        overrides: custom(subs, const [1]),
      );
      expect(p.reminders, hasLength(48));
      expect(p.reminders.where((r) => !r.isReplenishment), hasLength(47));
      expect(p.replenishment!.fireAt, DateTime.utc(2027, 1, 23, 9));
      expect(p.unscheduledCount, 0);
    });

    test('many monthly plans: every reminder before the notice is kept', () {
      // 30 monthly plans renewing on 1–30 Dec: 54 reminders in the window.
      final subs = [
        for (var d = 1; d <= 30; d++)
          rsub(
            d,
            name: 'Monthly ${d.toString().padLeft(2, '0')}',
            anchor: DateTime(2026, 12, d),
          ),
      ];
      final p = plan(subs, overrides: custom(subs, const [1]));
      expect(p.reminders, hasLength(48));
      expect(p.unscheduledCount, 7);
      final notice = p.replenishment!;
      expect(notice.fireAt, DateTime.utc(2027, 1, 17, 9));
      final kept = p.reminders.where((r) => !r.isReplenishment).toList();
      expect(kept.last.fireAt, DateTime.utc(2027, 1, 16, 9));
      // All 30 December renewals and January renewals 1–17.
      expect(kept.where((r) => r.renewalDate!.month == 12), hasLength(30));
      expect(kept.where((r) => r.renewalDate!.month == 1), hasLength(17));
      // Nearest first.
      for (var i = 1; i < p.reminders.length; i++) {
        expect(
          p.reminders[i].fireAt.isBefore(p.reminders[i - 1].fireAt),
          isFalse,
        );
      }
    });

    test('at most one notice, with a stable key and id', () {
      final subs = daily(60);
      final a = plan(
        subs,
        preferences: yearlyPrefs,
        overrides: custom(subs, const [1]),
      );
      final b = plan(
        subs,
        preferences: yearlyPrefs,
        overrides: custom(subs, const [1]),
        at: DateTime.utc(2026, 11, 30, 9),
      );
      expect(a.reminders.where((r) => r.isReplenishment), hasLength(1));
      expect(b.replenishment!.key, a.replenishment!.key);
      expect(b.replenishment!.notificationId, a.replenishment!.notificationId);
      expect(a.replenishment!.key, 'replenish|$scope');
      expect(a.replenishment!.payload.subscriptionId, '-');
      expect(a.replenishment!.payload.offset, 0);
      expect(a.replenishment!.title, 'Renewal reminders');
    });

    test('ties: by name (case-insensitive), then key', () {
      final zeta = rsub(1, name: 'Zeta', anchor: DateTime(2026, 12, 10));
      final alpha = rsub(2, name: 'alpha', anchor: DateTime(2026, 12, 10));
      final beta1 = rsub(4, name: 'Beta', anchor: DateTime(2026, 12, 10));
      final beta2 = rsub(3, name: 'Beta', anchor: DateTime(2026, 12, 10));
      final p = plan([
        zeta,
        beta1,
        alpha,
        beta2,
      ], overrides: custom([zeta, alpha, beta1, beta2], const [1]));
      expect(p.reminders.take(4).map((r) => r.subscriptionId), [
        alpha.id,
        beta2.id, // uid(3) sorts before uid(4)
        beta1.id,
        zeta.id,
      ]);
    });
  });

  group('exclusions', () {
    test('paused, ended and deleted subscriptions get nothing', () {
      final active = rsub(1, anchor: DateTime(2026, 12, 10));
      final paused = rsub(
        2,
        anchor: DateTime(2026, 12, 10),
        pausedOn: DateTime(2026, 11, 1),
      );
      final ended = rsub(
        3,
        anchor: DateTime(2026, 12, 10),
        endedOn: DateTime(2026, 11, 20),
      );
      final p = plan([active, paused, ended]);
      expect(p.reminders.map((r) => r.subscriptionId).toSet(), {
        active.id,
        null,
      });
      // Deleted: simply absent from the input.
      expect(plan([paused, ended]).reminders, isEmpty);
    });

    test('sample data can never produce a reminder', () {
      // The reconciler (N3) reads only the personal repository; as a second
      // safeguard, demo ids are not subscription ids a payload can carry.
      final sample = buildMockSubscriptions(DateTime(2026, 11, 24));
      final p = plan(sample, overrides: const {});
      expect(p.reminders, isEmpty);
      expect(
        p.skippedSubscriptionIds,
        sample.where((s) => s.isActive).map((s) => s.id).toList(),
      );
    });

    test('subscriptions without a valid id are skipped and reported', () {
      final bad = rsub(1, anchor: DateTime(2026, 12, 10), id: 'not-an-id');
      final good = rsub(2, anchor: DateTime(2026, 12, 10));
      final p = plan([bad, good]);
      expect(p.skippedSubscriptionIds, ['not-an-id']);
      expect(
        p.reminders.where((r) => r.subscriptionId == 'not-an-id'),
        isEmpty,
      );
      expect(fires(p, good.id), isNotEmpty);
    });
  });

  group('identity and determinism', () {
    final subs = [
      for (var i = 1; i <= 6; i++)
        rsub(
          i,
          name: 'S$i',
          anchor: DateTime(2026, 12, i * 3),
          cycle: i.isEven ? BillingCycle.yearly : BillingCycle.monthly,
        ),
    ];

    test('the same input in any order gives the identical plan', () {
      final a = plan(subs);
      final b = plan(subs.reversed.toList());
      final c = plan([...subs, ...subs]);
      expect(b.reminders, a.reminders);
      expect(c.reminders, a.reminders, reason: 'duplicates are merged');
    });

    test('no duplicate keys or ids', () {
      final p = plan(subs, preferences: prefs(offsets: const [1, 3, 30]));
      final keys = p.reminders.map((r) => r.key).toList();
      final ids = p.reminders.map((r) => r.notificationId).toList();
      expect(keys.toSet(), hasLength(keys.length));
      expect(ids.toSet(), hasLength(ids.length));
      for (final id in ids) {
        expect(id, inInclusiveRange(1, 0x7FFFFFFF));
      }
    });

    test('ids are stable under unrelated edits and scoped per identity', () {
      final first = plan(subs.take(3).toList());
      final more = plan(subs);
      final byKey = {for (final r in more.reminders) r.key: r.notificationId};
      for (final r in first.reminders.where((r) => !r.isReplenishment)) {
        expect(byKey[r.key], r.notificationId, reason: r.key);
      }
      final other = plan(subs, preferences: prefs(scopeId: otherScope));
      expect(
        other.reminders
            .map((r) => r.notificationId)
            .toSet()
            .intersection(more.reminders.map((r) => r.notificationId).toSet()),
        isEmpty,
      );
    });

    test('forced id collisions still give distinct ids', () {
      final p = ReminderPlanner.plan(
        subscriptions: subs,
        preferences: prefs(),
        overrides: inherit(subs),
        now: now,
        zone: utc,
        locale: 'en_US',
        hash: (_) => 7,
      );
      final ids = p.reminders.map((r) => r.notificationId).toList();
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids.toSet(), {for (var i = 0; i < ids.length; i++) 7 + i});
    });
  });

  group('content, privacy and payloads', () {
    final netflix = rsub(
      1,
      name: 'Netflix',
      priceMinor: 1599,
      anchor: DateTime(2026, 12, 10),
    );

    test('payloads round-trip and carry the fingerprint, never details', () {
      final p = plan([netflix]);
      for (final r in p.reminders) {
        final encoded = r.payload.encode();
        expect(ReminderPayload.decode(encoded), r.payload);
        expect(r.payload.fingerprint, r.fingerprint);
        expect(r.payload.key, r.key);
        expect(r.payload.scope, scope);
        for (final secret in ['Netflix', '15.99', 'USD', '\$']) {
          expect(encoded, isNot(contains(secret)));
        }
      }
    });

    test('hiding details: no names, prices or dates in any text', () {
      final p = plan([netflix], preferences: prefs(hideDetails: true));
      for (final r in p.reminders.where((r) => !r.isReplenishment)) {
        final text = '${r.title} ${r.body}';
        for (final secret in ['Netflix', '15.99', '\$', 'Dec', 'Jan']) {
          expect(text, isNot(contains(secret)), reason: text);
        }
      }
      expect(p.reminders.first.title, 'A subscription renews in 3 days');
    });

    test('privacy, time and locale changes change every fingerprint', () {
      final base = plan([netflix]).reminders;
      for (final changed in [
        plan([netflix], preferences: prefs(hideDetails: true)).reminders,
        plan([netflix], preferences: prefs(minute: 8 * 60)).reminders,
        ReminderPlanner.plan(
          subscriptions: [netflix],
          preferences: prefs(),
          overrides: inherit([netflix]),
          now: now,
          zone: utc,
          locale: 'nb_NO',
        ).reminders,
      ]) {
        expect(changed.map((r) => r.key), base.map((r) => r.key));
        for (var i = 0; i < base.length; i++) {
          expect(changed[i].fingerprint, isNot(base[i].fingerprint));
        }
      }
    });

    test('a price change changes the content and fingerprint, not the id', () {
      final before = plan([netflix]).reminders.first;
      final after = plan([
        rsub(
          1,
          name: 'Netflix',
          priceMinor: 1799,
          anchor: DateTime(2026, 12, 10),
        ),
      ]).reminders.first;
      expect(after.key, before.key);
      expect(after.notificationId, before.notificationId);
      expect(after.body, 'Expected charge: \$17.99 on Thu, Dec 10.');
      expect(after.fingerprint, isNot(before.fingerprint));
    });
  });
}
