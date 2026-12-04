import 'package:flutter/foundation.dart';

import '../../../shared/models/reminder_preference.dart';
import '../../../shared/models/subscription.dart';
import 'notification_preferences.dart';

/// A subscription's stored reminder choice (specification section 5.2, as
/// refined: Default is an explicit record).
///
/// The four states are:
/// - **no record:** the legacy choice hasn't been imported yet
///   ([LegacyReminders]);
/// - [inherit] (**Default**): follow the global preferences;
/// - [off]: no reminders;
/// - [custom]: its own offsets and renewal-day flag (time, annual extra and
///   privacy stay global).
///
/// The enum names are persisted: never rename them.
enum ReminderOverrideMode { inherit, off, custom }

/// Who created an override record. Persisted by name.
enum ReminderOverrideOrigin { user, legacy }

/// One subscription's stored reminder choice. Device-local, never synced.
@immutable
class ReminderOverride {
  const ReminderOverride._({
    required this.subscriptionId,
    required this.mode,
    required this.offsetsDays,
    required this.renewalDay,
    required this.origin,
  });

  /// Default: follow the global preferences.
  factory ReminderOverride.inherit(
    String subscriptionId, {
    ReminderOverrideOrigin origin = ReminderOverrideOrigin.user,
  }) => ReminderOverride._(
    subscriptionId: _checkId(subscriptionId),
    mode: ReminderOverrideMode.inherit,
    offsetsDays: const [],
    renewalDay: false,
    origin: origin,
  );

  /// No reminders for this subscription.
  factory ReminderOverride.off(
    String subscriptionId, {
    ReminderOverrideOrigin origin = ReminderOverrideOrigin.user,
  }) => ReminderOverride._(
    subscriptionId: _checkId(subscriptionId),
    mode: ReminderOverrideMode.off,
    offsetsDays: const [],
    renewalDay: false,
    origin: origin,
  );

  /// Its own offsets (a subset of [ReminderOffsets.choices]) and renewal-day
  /// flag. Throws [ArgumentError] for an invalid offset.
  factory ReminderOverride.custom(
    String subscriptionId, {
    required Iterable<int> offsetsDays,
    bool renewalDay = false,
    ReminderOverrideOrigin origin = ReminderOverrideOrigin.user,
  }) => ReminderOverride._(
    subscriptionId: _checkId(subscriptionId),
    mode: ReminderOverrideMode.custom,
    offsetsDays: ReminderOffsets.normalize(offsetsDays),
    renewalDay: renewalDay,
    origin: origin,
  );

  final String subscriptionId;
  final ReminderOverrideMode mode;

  /// Sorted offsets; empty unless [mode] is custom.
  final List<int> offsetsDays;

  /// Renewal-day reminder; false unless [mode] is custom.
  final bool renewalDay;

  final ReminderOverrideOrigin origin;

  static String _checkId(String id) {
    if (id.isEmpty || id.length > 64) {
      throw ArgumentError.value(id, 'subscriptionId', 'Invalid id');
    }
    return id;
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderOverride &&
      other.subscriptionId == subscriptionId &&
      other.mode == mode &&
      listEquals(other.offsetsDays, offsetsDays) &&
      other.renewalDay == renewalDay &&
      other.origin == origin;

  @override
  int get hashCode => Object.hash(
    subscriptionId,
    mode,
    Object.hashAll(offsetsDays),
    renewalDay,
    origin,
  );

  @override
  String toString() =>
      'ReminderOverride(${mode.name}, offsets: $offsetsDays, '
      'renewalDay: $renewalDay, origin: ${origin.name})';
}

/// Interpretation and one-time import of the legacy synced
/// `Subscription.reminder` field (approved D1, Q1 and Q2).
///
/// The legacy field is only ever **read**: Phase 7 never writes to it. Once a
/// subscription has an override record, the legacy field is ignored, so a
/// later change to it (for example from another device's sync) never
/// silently replaces the local choice.
abstract final class LegacyReminders {
  /// Written to `NotificationPreferences.legacySeedVersion` after the first
  /// import that created records.
  static const int seedVersion = 1;

  /// The override equivalent to [subscription]'s legacy choice:
  /// "No reminder" → Off; same day → Custom {renewal day}; 1, 3 and 7 days
  /// before → Custom {1}, {3} and {7}.
  static ReminderOverride seedFor(Subscription subscription) {
    const origin = ReminderOverrideOrigin.legacy;
    final id = subscription.id;
    return switch (subscription.reminder) {
      ReminderPreference.none => ReminderOverride.off(id, origin: origin),
      ReminderPreference.sameDay => ReminderOverride.custom(
        id,
        offsetsDays: const [],
        renewalDay: true,
        origin: origin,
      ),
      ReminderPreference.oneDayBefore => ReminderOverride.custom(
        id,
        offsetsDays: const [1],
        origin: origin,
      ),
      ReminderPreference.threeDaysBefore => ReminderOverride.custom(
        id,
        offsetsDays: const [3],
        origin: origin,
      ),
      ReminderPreference.oneWeekBefore => ReminderOverride.custom(
        id,
        offsetsDays: const [7],
        origin: origin,
      ),
    };
  }

  /// The choice in force for [subscription]: its record, or, before the
  /// import, its legacy equivalent.
  static ReminderOverride effective(
    Subscription subscription,
    Map<String, ReminderOverride> overrides,
  ) => overrides[subscription.id] ?? seedFor(subscription);

  /// The records to import: one per current (not ended) subscription with no
  /// record yet, sorted by id. Ids in [skip] (unreadable stored records,
  /// which are left in place) are never imported over. Idempotent: once
  /// imported, a subscription is never imported again.
  static List<ReminderOverride> toImport(
    Iterable<Subscription> subscriptions,
    Map<String, ReminderOverride> overrides, {
    Set<String> skip = const {},
  }) {
    final seen = <String>{};
    final result = <ReminderOverride>[];
    for (final subscription in subscriptions) {
      final id = subscription.id;
      if (subscription.isEnded || !seen.add(id)) continue;
      if (overrides.containsKey(id) || skip.contains(id)) continue;
      if (id.isEmpty || id.length > 64) continue;
      result.add(seedFor(subscription));
    }
    result.sort((a, b) => a.subscriptionId.compareTo(b.subscriptionId));
    return result;
  }

  /// Override records whose subscription no longer exists or has ended
  /// (housekeeping; paused subscriptions keep theirs).
  static List<String> staleIds(
    Map<String, ReminderOverride> overrides,
    Iterable<Subscription> subscriptions,
  ) {
    final current = {
      for (final subscription in subscriptions)
        if (!subscription.isEnded) subscription.id,
    };
    return [
      for (final id in overrides.keys)
        if (!current.contains(id)) id,
    ]..sort();
  }
}
