/// Formats a time of day given as minutes after midnight, in the device's
/// 12- or 24-hour convention (`MediaQuery.alwaysUse24HourFormatOf`).
abstract final class ClockTime {
  /// "09:00" (24-hour) or "9:00 AM" (12-hour).
  static String format(int minuteOfDay, {required bool use24HourFormat}) {
    final hour = minuteOfDay ~/ 60;
    final minute = (minuteOfDay % 60).toString().padLeft(2, '0');
    if (use24HourFormat) return '${hour.toString().padLeft(2, '0')}:$minute';
    return '${hour12(hour)}:$minute ${hour < 12 ? 'AM' : 'PM'}';
  }

  /// The 12-hour clock's hour (12, 1, …, 11) for a 24-hour [hour].
  static int hour12(int hour) => hour % 12 == 0 ? 12 : hour % 12;
}
