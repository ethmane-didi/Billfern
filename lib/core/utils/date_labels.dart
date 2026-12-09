import 'package:intl/intl.dart';

/// Human-readable date labels.
abstract final class DateLabels {
  /// "Today", "Tomorrow" or "In 5 days".
  static String relativeDays(int days) {
    if (days <= 0) return 'Today';
    if (days == 1) return 'Tomorrow';
    return 'In $days days';
  }

  /// Short calendar date, e.g. "Nov 27".
  static String shortDate(DateTime date) => DateFormat.MMMd().format(date);

  /// Abbreviated month, e.g. "Nov".
  static String shortMonth(DateTime date) => DateFormat.MMM().format(date);

  /// Full month name, e.g. "November".
  static String month(DateTime date) => DateFormat.MMMM().format(date);

  /// Short weekday and date, e.g. "Thu, Dec 31".
  static String weekdayShortDate(DateTime date) =>
      DateFormat('EEE, MMM d').format(date);

  /// Header date, e.g. "Tuesday, Nov 24".
  static String weekdayDate(DateTime date) =>
      DateFormat('EEEE, MMM d').format(date);

  /// Date with its year, e.g. "Mar 3, 2025" (history, where the year
  /// matters).
  static String date(DateTime date) => DateFormat.yMMMd().format(date);

  /// Month and year, e.g. "Mar 2025".
  static String monthYear(DateTime date) => DateFormat.yMMM().format(date);
}
