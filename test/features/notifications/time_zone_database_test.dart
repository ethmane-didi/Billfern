import 'package:billfern/features/notifications/data/time_zone_database.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/features/notifications/domain/wall_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart' as fixtures;

/// Specification sections 10.1, 10.2 and 16.1, against the **real** bundled
/// IANA database (`latest_all`), not the N1 hand-written fixtures.
void main() {
  setUpAll(BundledTimeZones.ensureInitialized);

  ZoneRules zone(String id) {
    final rules = BundledTimeZones.lookup(id);
    expect(rules, isNotNull, reason: id);
    return rules!;
  }

  Duration h(int hours, [int minutes = 0]) =>
      Duration(hours: hours, minutes: minutes);

  group('bundled database', () {
    test('initializing twice is harmless', () {
      BundledTimeZones.ensureInitialized();
      BundledTimeZones.ensureInitialized();
      expect(BundledTimeZones.lookup('Europe/Oslo'), isNotNull);
    });

    test('records the embedded IANA release', () {
      expect(BundledTimeZones.dataVersion, matches(RegExp(r'^\d{4}[a-z]$')));
    });

    test('named zones resolve to themselves', () {
      for (final id in [
        'Europe/Oslo',
        'America/New_York',
        'Asia/Tokyo',
        'Australia/Lord_Howe',
        'Etc/UTC',
      ]) {
        expect(zone(id).id, id);
      }
    });

    test('unknown and empty ids are not resolved', () {
      for (final id in [
        'Mars/Olympus_Mons',
        'europe/oslo',
        '',
        'EST5',
        '+01',
      ]) {
        expect(BundledTimeZones.lookup(id), isNull, reason: id);
      }
      expect(BundledTimeZones.lookup(null), isNull);
    });

    test('UTC spellings all mean UTC', () {
      final instant = DateTime.utc(2027, 7, 1);
      for (final id in ['UTC', 'GMT', 'Etc/UTC', 'Etc/GMT', 'Z', 'Zulu']) {
        expect(zone(id).offsetAt(instant), Duration.zero, reason: id);
      }
      expect(BundledTimeZones.utc.timeZone(0).offset, Duration.zero);
      expect(BundledTimeZones.utc.name, 'UTC');
    });
  });

  group('legacy aliases (why latest_all is bundled)', () {
    final instants = [
      DateTime.utc(2027, 1, 15, 12),
      DateTime.utc(2027, 7, 15, 12),
    ];

    void sameRules(String alias, String canonical) {
      final a = zone(alias);
      final c = zone(canonical);
      for (final instant in instants) {
        expect(a.offsetAt(instant), c.offsetAt(instant), reason: alias);
      }
    }

    test('old names behave like their current zones', () {
      sameRules('Asia/Calcutta', 'Asia/Kolkata');
      sameRules('US/Eastern', 'America/New_York');
      sameRules('Europe/Kiev', 'Europe/Kyiv');
      sameRules('Asia/Saigon', 'Asia/Ho_Chi_Minh');
      sameRules('America/Buenos_Aires', 'America/Argentina/Buenos_Aires');
    });

    test('Asia/Calcutta is +05:30 all year', () {
      for (final instant in instants) {
        expect(zone('Asia/Calcutta').offsetAt(instant), h(5, 30));
      }
    });
  });

  group('real daylight-saving data', () {
    test('Europe/Oslo: +01:00 in winter, +02:00 in summer, 2027 switches', () {
      final oslo = zone('Europe/Oslo');
      expect(oslo.offsetAt(DateTime.utc(2027, 1, 15)), h(1));
      expect(oslo.offsetAt(DateTime.utc(2027, 7, 15)), h(2));
      // Last Sunday of March and October, at 01:00 UTC.
      expect(oslo.offsetAt(DateTime.utc(2027, 3, 28, 0, 59)), h(1));
      expect(oslo.offsetAt(DateTime.utc(2027, 3, 28, 1)), h(2));
      expect(oslo.offsetAt(DateTime.utc(2027, 10, 31, 0, 59)), h(2));
      expect(oslo.offsetAt(DateTime.utc(2027, 10, 31, 1)), h(1));
    });

    test('America/New_York: second Sunday of March, first of November', () {
      final ny = zone('America/New_York');
      expect(ny.offsetAt(DateTime.utc(2027, 3, 14, 6, 59)), h(-5));
      expect(ny.offsetAt(DateTime.utc(2027, 3, 14, 7)), h(-4));
      expect(ny.offsetAt(DateTime.utc(2027, 11, 7, 5, 59)), h(-4));
      expect(ny.offsetAt(DateTime.utc(2027, 11, 7, 6)), h(-5));
    });

    test('Australia/Lord_Howe: a 30-minute shift', () {
      final lh = zone('Australia/Lord_Howe');
      expect(lh.offsetAt(DateTime.utc(2027, 7, 1)), h(10, 30));
      expect(lh.offsetAt(DateTime.utc(2027, 1, 1)), h(11));
      // First Sunday of October 2026: 02:00 +10:30 = 15:30 UTC the day before.
      expect(lh.offsetAt(DateTime.utc(2026, 10, 3, 15, 29)), h(10, 30));
      expect(lh.offsetAt(DateTime.utc(2026, 10, 3, 15, 30)), h(11));
    });

    test('Asia/Tokyo and UTC have no daylight saving', () {
      for (final month in [1, 4, 7, 10]) {
        final instant = DateTime.utc(2027, month, 15);
        expect(zone('Asia/Tokyo').offsetAt(instant), h(9));
        expect(zone('Etc/UTC').offsetAt(instant), Duration.zero);
      }
    });

    test('the N1 fixtures agree with the real database', () {
      final pairs = <ZoneRules, ZoneRules>{
        fixtures.oslo: zone('Europe/Oslo'),
        fixtures.newYork: zone('America/New_York'),
        fixtures.lordHowe: zone('Australia/Lord_Howe'),
        fixtures.tokyo: zone('Asia/Tokyo'),
        fixtures.utc: zone('Etc/UTC'),
      };
      // Every six hours through 2026–2028, so each transition is crossed.
      for (final MapEntry(key: fixture, value: real) in pairs.entries) {
        for (
          var t = DateTime.utc(2026);
          t.isBefore(DateTime.utc(2029));
          t = t.add(const Duration(hours: 6))
        ) {
          expect(
            fixture.offsetAt(t),
            real.offsetAt(t),
            reason: '${real.id} at $t',
          );
        }
      }
    });
  });

  group('WallClock with real rules', () {
    DateTime at(String id, int y, int m, int d, int hour, [int minute = 0]) =>
        WallClock.resolve(zone(id), DateTime(y, m, d), hour * 60 + minute);

    test('ordinary times', () {
      expect(at('Europe/Oslo', 2027, 1, 15, 9), DateTime.utc(2027, 1, 15, 8));
      expect(at('Europe/Oslo', 2027, 7, 15, 9), DateTime.utc(2027, 7, 15, 7));
      expect(at('Asia/Tokyo', 2027, 1, 15, 9), DateTime.utc(2027, 1, 15));
      expect(at('Etc/UTC', 2027, 1, 15, 9), DateTime.utc(2027, 1, 15, 9));
    });

    test('nonexistent times shift forward by the gap', () {
      // Oslo 02:30 doesn't exist on 28 Mar 2027 → 03:30 CEST.
      expect(
        at('Europe/Oslo', 2027, 3, 28, 2, 30),
        DateTime.utc(2027, 3, 28, 1, 30),
      );
      // New York 02:30 on 14 Mar 2027 → 03:30 EDT.
      expect(
        at('America/New_York', 2027, 3, 14, 2, 30),
        DateTime.utc(2027, 3, 14, 7, 30),
      );
      // Lord Howe 02:15 on 4 Oct 2026 → 02:45 (+11:00), a 30-minute gap.
      expect(
        at('Australia/Lord_Howe', 2026, 10, 4, 2, 15),
        DateTime.utc(2026, 10, 3, 15, 45),
      );
    });

    test('ambiguous times take the earlier instant', () {
      // Oslo 02:30 happens twice on 31 Oct 2027: the CEST one.
      expect(
        at('Europe/Oslo', 2027, 10, 31, 2, 30),
        DateTime.utc(2027, 10, 31, 0, 30),
      );
      // New York 01:30 on 7 Nov 2027: the EDT one.
      expect(
        at('America/New_York', 2027, 11, 7, 1, 30),
        DateTime.utc(2027, 11, 7, 5, 30),
      );
      // Lord Howe 01:45 on 4 Apr 2027 (02:00 → 01:30): the +11:00 one.
      expect(
        at('Australia/Lord_Howe', 2027, 4, 4, 1, 45),
        DateTime.utc(2027, 4, 3, 14, 45),
      );
    });

    test('09:00 reminders follow each date\'s own offset', () {
      // The day before and after Oslo's spring switch differ by an hour in
      // UTC: the summer offset is never assumed from today's.
      expect(at('Europe/Oslo', 2027, 3, 27, 9), DateTime.utc(2027, 3, 27, 8));
      expect(at('Europe/Oslo', 2027, 3, 29, 9), DateTime.utc(2027, 3, 29, 7));
    });
  });

  group('PlatformZoneRules', () {
    test('asks the platform for every instant, in UTC', () {
      final asked = <DateTime>[];
      final rules = PlatformZoneRules(
        id: 'Europe/Oslo',
        offsets: (instant) {
          asked.add(instant);
          return fixtures.oslo.offsetAt(instant);
        },
      );
      final winter = DateTime.utc(2027, 1, 15);
      final summer = DateTime.utc(2027, 7, 15);
      expect(rules.offsetAt(winter), h(1));
      expect(rules.offsetAt(summer.toLocal()), h(2));
      expect(asked, [winter, summer]);
      expect(asked.every((t) => t.isUtc), isTrue);
    });

    test('applies the same gap and overlap rules', () {
      final rules = PlatformZoneRules(
        id: 'Europe/Oslo',
        offsets: fixtures.oslo.offsetAt,
      );
      expect(
        WallClock.resolve(rules, DateTime(2027, 3, 28), 150),
        DateTime.utc(2027, 3, 28, 1, 30),
      );
      expect(
        WallClock.resolve(rules, DateTime(2027, 10, 31), 150),
        DateTime.utc(2027, 10, 31, 0, 30),
      );
    });

    test('systemLocalOffset is the offset of that instant', () {
      final instant = DateTime.utc(2027, 7, 15, 12);
      expect(systemLocalOffset(instant), instant.toLocal().timeZoneOffset);
    });
  });
}
