import 'package:billfern/features/notifications/domain/wall_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

/// Specification section 10.2: Billfern's own daylight-saving rules,
/// checked against deterministic zone fixtures.
void main() {
  int at(int hour, [int minute = 0]) => hour * 60 + minute;

  group('fixtures', () {
    test('transition dates match the published rules', () {
      expect(lastSunday(2027, 3), DateTime.utc(2027, 3, 28));
      expect(lastSunday(2027, 10), DateTime.utc(2027, 10, 31));
      expect(nthSunday(2027, 3, 2), DateTime.utc(2027, 3, 14));
      expect(nthSunday(2027, 11, 1), DateTime.utc(2027, 11, 7));
      expect(nthSunday(2026, 10, 1), DateTime.utc(2026, 10, 4));
      expect(nthSunday(2027, 4, 1), DateTime.utc(2027, 4, 4));
    });
  });

  group('ordinary offsets', () {
    test('a zone without daylight saving', () {
      expect(
        WallClock.resolve(tokyo, DateTime(2026, 12, 31), at(9)),
        DateTime.utc(2026, 12, 31),
      );
      expect(
        WallClock.resolve(utc, DateTime(2026, 12, 31), at(9)),
        DateTime.utc(2026, 12, 31, 9),
      );
    });

    test('winter and summer offsets come from each date', () {
      expect(
        WallClock.resolve(oslo, DateTime(2026, 12, 31), at(9)),
        DateTime.utc(2026, 12, 31, 8),
      );
      expect(
        WallClock.resolve(oslo, DateTime(2027, 6, 15), at(9)),
        DateTime.utc(2027, 6, 15, 7),
      );
      expect(
        WallClock.resolve(newYork, DateTime(2027, 1, 10), at(9)),
        DateTime.utc(2027, 1, 10, 14),
      );
      expect(
        WallClock.resolve(newYork, DateTime(2027, 7, 10), at(9)),
        DateTime.utc(2027, 7, 10, 13),
      );
    });

    test('times on a transition day outside the change are normal', () {
      // Oslo springs forward at 02:00 on 28 Mar 2027; 09:00 is CEST.
      expect(
        WallClock.resolve(oslo, DateTime(2027, 3, 28), at(9)),
        DateTime.utc(2027, 3, 28, 7),
      );
      // Before the change, 01:30 is still CET.
      expect(
        WallClock.resolve(oslo, DateTime(2027, 3, 28), at(1, 30)),
        DateTime.utc(2027, 3, 28, 0, 30),
      );
      // New York falls back on 7 Nov 2027; 09:00 is EST.
      expect(
        WallClock.resolve(newYork, DateTime(2027, 11, 7), at(9)),
        DateTime.utc(2027, 11, 7, 14),
      );
    });

    test('midnight and the last step of the day', () {
      expect(
        WallClock.resolve(oslo, DateTime(2027, 1, 1), 0),
        DateTime.utc(2026, 12, 31, 23),
      );
      expect(
        WallClock.resolve(oslo, DateTime(2027, 1, 1), at(23, 45)),
        DateTime.utc(2027, 1, 1, 22, 45),
      );
    });
  });

  group('nonexistent times shift forward by the gap', () {
    test('Oslo: 02:30 on the spring-forward day becomes 03:30', () {
      final instant = WallClock.resolve(oslo, DateTime(2027, 3, 28), at(2, 30));
      expect(instant, DateTime.utc(2027, 3, 28, 1, 30));
      expect(
        WallClock.localWallTime(oslo, instant),
        DateTime.utc(2027, 3, 28, 3, 30),
      );
    });

    test('Oslo: 02:00 exactly becomes 03:00', () {
      final instant = WallClock.resolve(oslo, DateTime(2027, 3, 28), at(2));
      expect(
        WallClock.localWallTime(oslo, instant),
        DateTime.utc(2027, 3, 28, 3),
      );
    });

    test('New York: 02:30 on 14 Mar 2027 becomes 03:30 EDT', () {
      final instant = WallClock.resolve(
        newYork,
        DateTime(2027, 3, 14),
        at(2, 30),
      );
      expect(instant, DateTime.utc(2027, 3, 14, 7, 30));
      expect(
        WallClock.localWallTime(newYork, instant),
        DateTime.utc(2027, 3, 14, 3, 30),
      );
    });

    test('Lord Howe (30-minute gap): 02:15 becomes 02:45', () {
      final instant = WallClock.resolve(
        lordHowe,
        DateTime(2026, 10, 4),
        at(2, 15),
      );
      expect(instant, DateTime.utc(2026, 10, 3, 15, 45));
      expect(
        WallClock.localWallTime(lordHowe, instant),
        DateTime.utc(2026, 10, 4, 2, 45),
      );
    });
  });

  group('ambiguous times take the earlier instant', () {
    test('Oslo: 02:30 on the fall-back day is the CEST occurrence', () {
      final instant = WallClock.resolve(
        oslo,
        DateTime(2027, 10, 31),
        at(2, 30),
      );
      expect(instant, DateTime.utc(2027, 10, 31, 0, 30));
      // The later occurrence would have been an hour after.
      expect(
        WallClock.localWallTime(oslo, DateTime.utc(2027, 10, 31, 1, 30)),
        DateTime.utc(2027, 10, 31, 2, 30),
      );
    });

    test('New York: 01:30 on 7 Nov 2027 is the EDT occurrence', () {
      expect(
        WallClock.resolve(newYork, DateTime(2027, 11, 7), at(1, 30)),
        DateTime.utc(2027, 11, 7, 5, 30),
      );
    });

    test('Lord Howe (30-minute overlap): 01:45 is the daylight occurrence', () {
      expect(
        WallClock.resolve(lordHowe, DateTime(2027, 4, 4), at(1, 45)),
        DateTime.utc(2027, 4, 3, 14, 45),
      );
    });
  });

  group('local dates', () {
    test('the calendar date follows the zone, not UTC', () {
      final instant = DateTime.utc(2026, 11, 24, 23, 30);
      expect(WallClock.localDate(utc, instant), DateTime(2026, 11, 24));
      expect(WallClock.localDate(tokyo, instant), DateTime(2026, 11, 25));
      expect(
        WallClock.localDate(newYork, DateTime.utc(2026, 11, 25, 3)),
        DateTime(2026, 11, 24),
      );
    });
  });

  test('rejects minutes outside the day', () {
    expect(
      () => WallClock.resolve(utc, DateTime(2026, 12, 1), 1440),
      throwsRangeError,
    );
    expect(
      () => WallClock.resolve(utc, DateTime(2026, 12, 1), -1),
      throwsRangeError,
    );
  });

  test('every 15-minute step of a transition day round-trips or moves '
      'forward, never backward', () {
    for (final zone in [oslo, newYork, lordHowe]) {
      for (final date in [
        DateTime(2027, 3, 28),
        DateTime(2027, 3, 14),
        DateTime(2026, 10, 4),
        DateTime(2027, 10, 31),
        DateTime(2027, 11, 7),
        DateTime(2027, 4, 4),
      ]) {
        for (var minute = 0; minute < 1440; minute += 15) {
          final instant = WallClock.resolve(zone, date, minute);
          final wall = WallClock.localWallTime(zone, instant);
          final requested = DateTime.utc(
            date.year,
            date.month,
            date.day,
            minute ~/ 60,
            minute % 60,
          );
          expect(wall.isBefore(requested), isFalse);
          expect(wall.difference(requested).inMinutes, lessThanOrEqualTo(60));
        }
      }
    }
  });
}
