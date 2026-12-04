import 'dart:math';

import 'package:flutter/foundation.dart';

/// The reminder offsets users can choose, in days before a renewal
/// (specification section 5.1).
abstract final class ReminderOffsets {
  static const List<int> choices = [1, 3, 7, 14, 30];

  /// Offset of the optional renewal-day reminder.
  static const int renewalDay = 0;

  /// Offset of the extra reminder for annual (long-cycle) plans.
  static const int annualExtra = 30;

  /// Every offset a reminder can have: [choices] plus [renewalDay].
  static const Set<int> all = {0, 1, 3, 7, 14, 30};

  /// [days] sorted and de-duplicated. Throws [ArgumentError] for an offset
  /// outside [choices].
  static List<int> normalize(Iterable<int> days) {
    final result = days.toSet().toList()..sort();
    for (final day in result) {
      if (!choices.contains(day)) {
        throw ArgumentError.value(day, 'offsetsDays', 'Not a reminder offset');
      }
    }
    return List.unmodifiable(result);
  }
}

/// The random identifier of one identity's reminders.
///
/// It appears in notification payloads instead of a user id or email, so a
/// notification never reveals whose it is, and taps from another identity
/// (or from before an erase) are recognised and ignored.
abstract final class ReminderScope {
  static final RegExp _pattern = RegExp(r'^[0-9a-f]{32}$');

  /// Whether [value] is 32 lower-case hex digits (128 bits).
  static bool isValid(String value) => _pattern.hasMatch(value);

  /// A new 128-bit scope from a cryptographically secure source.
  static String generate([Random? random]) {
    final source = random ?? Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        source.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }
}

/// Global renewal-reminder settings of one identity on this device.
///
/// Stored in the identity's own database file, never synced (approved Q2).
/// Every default (approved D12) can be changed by the user.
@immutable
class NotificationPreferences {
  const NotificationPreferences._({
    required this.enabled,
    required this.offsetsDays,
    required this.renewalDay,
    required this.reminderMinuteOfDay,
    required this.annualExtra,
    required this.hideDetails,
    required this.scopeId,
    required this.lastZoneId,
    required this.legacySeedVersion,
  });

  /// Validated preferences. Throws [ArgumentError] for an offset outside
  /// [ReminderOffsets.choices], a time that isn't a 15-minute step of the
  /// day, an invalid [scopeId] or a negative [legacySeedVersion].
  factory NotificationPreferences({
    bool enabled = false,
    Iterable<int> offsetsDays = defaultOffsetsDays,
    bool renewalDay = false,
    int reminderMinuteOfDay = defaultMinuteOfDay,
    bool annualExtra = true,
    bool hideDetails = false,
    String? scopeId,
    String? lastZoneId,
    int legacySeedVersion = 0,
  }) {
    if (!isValidMinuteOfDay(reminderMinuteOfDay)) {
      throw ArgumentError.value(
        reminderMinuteOfDay,
        'reminderMinuteOfDay',
        'Must be a 15-minute step between 00:00 and 23:45',
      );
    }
    if (scopeId != null && !ReminderScope.isValid(scopeId)) {
      throw ArgumentError.value(scopeId, 'scopeId', 'Not a reminder scope');
    }
    if (lastZoneId != null && !isValidZoneId(lastZoneId)) {
      throw ArgumentError.value(lastZoneId, 'lastZoneId', 'Not a zone id');
    }
    if (legacySeedVersion < 0) {
      throw ArgumentError.value(legacySeedVersion, 'legacySeedVersion');
    }
    return NotificationPreferences._(
      enabled: enabled,
      offsetsDays: ReminderOffsets.normalize(offsetsDays),
      renewalDay: renewalDay,
      reminderMinuteOfDay: reminderMinuteOfDay,
      annualExtra: annualExtra,
      hideDetails: hideDetails,
      scopeId: scopeId,
      lastZoneId: lastZoneId,
      legacySeedVersion: legacySeedVersion,
    );
  }

  static const List<int> defaultOffsetsDays = [1, 3];

  /// 09:00.
  static const int defaultMinuteOfDay = 9 * 60;

  /// Reminder times are restricted to 15-minute steps.
  static const int minuteStep = 15;

  /// The approved defaults: off until the user turns reminders on; 1 and 3
  /// days before; 09:00; the annual extra on; renewal day off; details shown.
  static const NotificationPreferences defaults = NotificationPreferences._(
    enabled: false,
    offsetsDays: defaultOffsetsDays,
    renewalDay: false,
    reminderMinuteOfDay: defaultMinuteOfDay,
    annualExtra: true,
    hideDetails: false,
    scopeId: null,
    lastZoneId: null,
    legacySeedVersion: 0,
  );

  /// Master switch. Turning it on is the deliberate action that may request
  /// the OS permission (in a later milestone).
  final bool enabled;

  /// Days before each renewal, sorted, a subset of [ReminderOffsets.choices].
  final List<int> offsetsDays;

  /// Also remind on the renewal day.
  final bool renewalDay;

  /// Local wall-clock time of every reminder, in minutes after midnight.
  final int reminderMinuteOfDay;

  /// An extra 30-day reminder for long-cycle (annual) plans.
  final bool annualExtra;

  /// Lock-screen privacy: never show names, prices or dates.
  final bool hideDetails;

  /// This identity's [ReminderScope]; generated on the first write.
  final String? scopeId;

  /// The IANA zone used by the last successful reconcile.
  final String? lastZoneId;

  /// Records that legacy reminder choices were imported (0: never).
  final int legacySeedVersion;

  static bool isValidMinuteOfDay(int minute) =>
      minute >= 0 && minute < 24 * 60 && minute % minuteStep == 0;

  static bool isValidZoneId(String id) =>
      id.isNotEmpty && id.length <= 64 && !id.contains(RegExp(r'\s'));

  NotificationPreferences copyWith({
    bool? enabled,
    Iterable<int>? offsetsDays,
    bool? renewalDay,
    int? reminderMinuteOfDay,
    bool? annualExtra,
    bool? hideDetails,
    String? scopeId,
    String? lastZoneId,
    int? legacySeedVersion,
  }) => NotificationPreferences(
    enabled: enabled ?? this.enabled,
    offsetsDays: offsetsDays ?? this.offsetsDays,
    renewalDay: renewalDay ?? this.renewalDay,
    reminderMinuteOfDay: reminderMinuteOfDay ?? this.reminderMinuteOfDay,
    annualExtra: annualExtra ?? this.annualExtra,
    hideDetails: hideDetails ?? this.hideDetails,
    scopeId: scopeId ?? this.scopeId,
    lastZoneId: lastZoneId ?? this.lastZoneId,
    legacySeedVersion: legacySeedVersion ?? this.legacySeedVersion,
  );

  @override
  bool operator ==(Object other) =>
      other is NotificationPreferences &&
      other.enabled == enabled &&
      listEquals(other.offsetsDays, offsetsDays) &&
      other.renewalDay == renewalDay &&
      other.reminderMinuteOfDay == reminderMinuteOfDay &&
      other.annualExtra == annualExtra &&
      other.hideDetails == hideDetails &&
      other.scopeId == scopeId &&
      other.lastZoneId == lastZoneId &&
      other.legacySeedVersion == legacySeedVersion;

  @override
  int get hashCode => Object.hash(
    enabled,
    Object.hashAll(offsetsDays),
    renewalDay,
    reminderMinuteOfDay,
    annualExtra,
    hideDetails,
    scopeId,
    lastZoneId,
    legacySeedVersion,
  );

  @override
  String toString() =>
      'NotificationPreferences(enabled: $enabled, offsets: $offsetsDays, '
      'renewalDay: $renewalDay, minute: $reminderMinuteOfDay, '
      'annualExtra: $annualExtra, hideDetails: $hideDetails)';
}
