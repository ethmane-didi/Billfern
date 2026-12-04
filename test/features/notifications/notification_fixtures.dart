import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';

/// Deterministic **test fixtures**, not a production time-zone database.
///
/// Each zone applies its current published rule for every year, which is
/// enough to exercise ordinary offsets, spring-forward gaps, fall-back
/// overlaps and a 30-minute transition. The real IANA database is
/// integrated (and validated on devices) in N2.
class RuleZone implements ZoneRules {
  const RuleZone(
    this.id, {
    required this.standard,
    this.daylight,
    this.daylightStartsUtc,
    this.daylightEndsUtc,
  });

  /// A zone without daylight saving.
  const RuleZone.fixed(this.id, this.standard)
    : daylight = null,
      daylightStartsUtc = null,
      daylightEndsUtc = null;

  @override
  final String id;
  final Duration standard;
  final Duration? daylight;
  final DateTime Function(int year)? daylightStartsUtc;
  final DateTime Function(int year)? daylightEndsUtc;

  @override
  Duration offsetAt(DateTime instant) {
    final dst = daylight;
    if (dst == null) return standard;
    final utc = instant.toUtc();
    final start = daylightStartsUtc!(utc.year);
    final end = daylightEndsUtc!(utc.year);
    final inDaylight = start.isBefore(end)
        // Northern hemisphere: daylight between start and end.
        ? !utc.isBefore(start) && utc.isBefore(end)
        // Southern hemisphere: daylight across the new year.
        : !utc.isBefore(start) || utc.isBefore(end);
    return inDaylight ? dst : standard;
  }
}

/// The [n]th Sunday of [month] (n = 1 is the first).
DateTime nthSunday(int year, int month, int n) {
  var day = DateTime.utc(year, month, 1);
  while (day.weekday != DateTime.sunday) {
    day = day.add(const Duration(days: 1));
  }
  return day.add(Duration(days: 7 * (n - 1)));
}

/// The last Sunday of [month].
DateTime lastSunday(int year, int month) {
  var day = DateTime.utc(year, month + 1, 1).subtract(const Duration(days: 1));
  while (day.weekday != DateTime.sunday) {
    day = day.subtract(const Duration(days: 1));
  }
  return day;
}

/// CET/CEST: daylight from the last Sunday of March to the last Sunday of
/// October, both at 01:00 UTC.
final RuleZone oslo = RuleZone(
  'Europe/Oslo',
  standard: const Duration(hours: 1),
  daylight: const Duration(hours: 2),
  daylightStartsUtc: (y) => lastSunday(y, 3).add(const Duration(hours: 1)),
  daylightEndsUtc: (y) => lastSunday(y, 10).add(const Duration(hours: 1)),
);

/// EST/EDT: daylight from 02:00 local on the second Sunday of March
/// (07:00 UTC) to 02:00 local on the first Sunday of November (06:00 UTC).
final RuleZone newYork = RuleZone(
  'America/New_York',
  standard: const Duration(hours: -5),
  daylight: const Duration(hours: -4),
  daylightStartsUtc: (y) => nthSunday(y, 3, 2).add(const Duration(hours: 7)),
  daylightEndsUtc: (y) => nthSunday(y, 11, 1).add(const Duration(hours: 6)),
);

/// +10:30 / +11:00, a 30-minute transition: daylight from 02:00 local
/// standard time on the first Sunday of October (15:30 UTC the day before)
/// to 02:00 local daylight time on the first Sunday of April (15:00 UTC the
/// day before).
final RuleZone lordHowe = RuleZone(
  'Australia/Lord_Howe',
  standard: const Duration(hours: 10, minutes: 30),
  daylight: const Duration(hours: 11),
  daylightStartsUtc: (y) =>
      nthSunday(y, 10, 1).subtract(const Duration(hours: 8, minutes: 30)),
  daylightEndsUtc: (y) => nthSunday(y, 4, 1).subtract(const Duration(hours: 9)),
);

/// No daylight saving.
const RuleZone tokyo = RuleZone.fixed('Asia/Tokyo', Duration(hours: 9));

const RuleZone utc = RuleZone.fixed('Etc/UTC', Duration.zero);

/// A valid reminder scope.
const String scope = '0123456789abcdef0123456789abcdef';
const String otherScope = 'fedcba9876543210fedcba9876543210';

/// Tue 24 Nov 2026, 09:00 UTC (the app's fixed test day).
final DateTime now = DateTime.utc(2026, 11, 24, 9);

/// The local date of [now] in every fixture zone used with it.
final DateTime today = DateTime(2026, 11, 24);

/// A valid UUID v4 subscription id.
String uid(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

Subscription rsub(
  int n, {
  String? name,
  int priceMinor = 1599,
  String currency = 'USD',
  BillingCycle cycle = BillingCycle.monthly,
  required DateTime anchor,
  DateTime? startedOn,
  DateTime? pausedOn,
  DateTime? endedOn,
  ReminderPreference reminder = ReminderPreference.oneDayBefore,
  String? id,
}) => Subscription(
  id: id ?? uid(n),
  name: name ?? 'Service $n',
  plan: '',
  priceMinor: priceMinor,
  currencyCode: currency,
  billingCycle: cycle,
  category: SubscriptionCategory.entertainment,
  startedOn: startedOn ?? DateTime(2026, 1, 1),
  billingAnchor: anchor,
  status: pausedOn == null
      ? SubscriptionStatus.active
      : SubscriptionStatus.paused,
  pausedOn: pausedOn,
  endedOn: endedOn,
  reminder: reminder,
);

/// Enabled preferences with [scope] (other fields as given or default).
NotificationPreferences prefs({
  List<int> offsets = NotificationPreferences.defaultOffsetsDays,
  bool renewalDay = false,
  int minute = NotificationPreferences.defaultMinuteOfDay,
  bool annualExtra = true,
  bool hideDetails = false,
  String? scopeId = scope,
}) => NotificationPreferences(
  enabled: true,
  offsetsDays: offsets,
  renewalDay: renewalDay,
  reminderMinuteOfDay: minute,
  annualExtra: annualExtra,
  hideDetails: hideDetails,
  scopeId: scopeId,
);

/// Explicit Default records for [subs].
Map<String, ReminderOverride> inherit(Iterable<Subscription> subs) => {
  for (final sub in subs) sub.id: ReminderOverride.inherit(sub.id),
};

/// Explicit Custom records with [offsets] for [subs].
Map<String, ReminderOverride> custom(
  Iterable<Subscription> subs,
  List<int> offsets, {
  bool renewalDay = false,
}) => {
  for (final sub in subs)
    sub.id: ReminderOverride.custom(
      sub.id,
      offsetsDays: offsets,
      renewalDay: renewalDay,
    ),
};

/// `YYYY-MM-DD`.
String day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
