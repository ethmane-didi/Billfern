import 'time_zone.dart';

/// Local wall-clock time in a zone ↔ absolute UTC instants, with Billfern's
/// own daylight-saving rules (specification section 10.2), so results are
/// identical in tests and on every platform:
///
/// - **Normal:** the single instant whose local time is the requested one.
/// - **Ambiguous** (clocks go back, the time happens twice): the **earlier**
///   instant.
/// - **Nonexistent** (clocks go forward, the time is skipped): the requested
///   time shifted forward by the gap (02:30 → 03:30 for a one-hour gap,
///   02:15 → 02:45 for a 30-minute gap).
abstract final class WallClock {
  /// Offsets are probed this far either side of the requested local time.
  /// Every real UTC offset lies within ±14 hours, so a transition affecting
  /// that local time always falls between the probes.
  static const Duration _probe = Duration(hours: 24);

  static const int minutesPerDay = 24 * 60;

  /// The UTC instant at which [date]'s calendar day reaches [minuteOfDay]
  /// (0–1439) in [zone].
  static DateTime resolve(ZoneRules zone, DateTime date, int minuteOfDay) {
    RangeError.checkValueInInterval(
      minuteOfDay,
      0,
      minutesPerDay - 1,
      'minuteOfDay',
    );
    final wall = DateTime.utc(
      date.year,
      date.month,
      date.day,
      minuteOfDay ~/ 60,
      minuteOfDay % 60,
    );
    final before = zone.offsetAt(wall.subtract(_probe));
    final after = zone.offsetAt(wall.add(_probe));
    final candidates = {wall.subtract(before), wall.subtract(after)}.toList()
      ..sort();
    for (final candidate in candidates) {
      // The earliest valid candidate: the only one, or the first occurrence.
      if (localWallTime(zone, candidate) == wall) return candidate;
    }
    // Skipped by a forward transition: shift forward by the gap.
    return wall.subtract(before);
  }

  /// The local wall time of [instant] in [zone], as a UTC-flagged
  /// `DateTime` whose fields are the local fields.
  static DateTime localWallTime(ZoneRules zone, DateTime instant) {
    final utc = instant.toUtc();
    return utc.add(zone.offsetAt(utc));
  }

  /// The local calendar date of [instant] in [zone] (a date-only local
  /// `DateTime`, like the rest of Billfern's calendar dates).
  static DateTime localDate(ZoneRules zone, DateTime instant) {
    final wall = localWallTime(zone, instant);
    return DateTime(wall.year, wall.month, wall.day);
  }
}
