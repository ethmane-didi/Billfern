import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sembast/sembast.dart';

import '../../../shared/data/subscription_repository.dart';
import '../../../shared/models/subscription.dart';
import '../domain/notification_preferences.dart';
import '../domain/reminder_override.dart';

/// One identity's reminder settings on this device: global preferences
/// plus per-subscription override records.
@immutable
class NotificationSettings {
  const NotificationSettings({
    required this.preferences,
    required this.overrides,
  });

  static const NotificationSettings initial = NotificationSettings(
    preferences: NotificationPreferences.defaults,
    overrides: {},
  );

  final NotificationPreferences preferences;

  /// Keyed by subscription id. A missing entry means the legacy choice
  /// hasn't been imported yet.
  final Map<String, ReminderOverride> overrides;

  NotificationSettings copyWith({
    NotificationPreferences? preferences,
    Map<String, ReminderOverride>? overrides,
  }) => NotificationSettings(
    preferences: preferences ?? this.preferences,
    overrides: overrides ?? this.overrides,
  );
}

/// Reminder settings for one identity. Like the other local repositories,
/// [settings] is a synchronous in-memory snapshot and every change writes
/// through. Nothing here is synced, and the legacy `Subscription.reminder`
/// field is only ever read.
abstract interface class NotificationPreferencesRepository {
  NotificationSettings get settings;

  /// Stores [preferences]. The identity's existing scope always wins; one is
  /// generated on the first write. Returns what was stored.
  Future<NotificationPreferences> savePreferences(
    NotificationPreferences preferences,
  );

  /// Makes sure the identity has a scope (generated and stored if missing).
  Future<NotificationPreferences> ensureScope();

  /// Stores a subscription's explicit choice (Default, Off or Custom).
  Future<void> setOverride(ReminderOverride override);

  /// Imports the legacy choice of every current subscription without a
  /// record (idempotent). Returns how many records were created.
  Future<int> importLegacy();

  /// Removes the records of subscriptions that no longer exist or have
  /// ended. Returns how many were removed.
  Future<int> removeStaleOverrides();

  /// Records the zone of the last successful reconcile.
  Future<void> recordZone(String zoneId);
}

/// Settings held in memory only: sample sessions and tests without a store.
/// [subscriptions] supplies the identity's current subscriptions.
class InMemoryNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  InMemoryNotificationPreferencesRepository({
    required this._subscriptions,
    NotificationSettings initial = NotificationSettings.initial,
    this._random,
  }) : _settings = initial;

  final List<Subscription> Function() _subscriptions;
  final Random? _random;
  NotificationSettings _settings;

  @override
  NotificationSettings get settings => _settings;

  @override
  Future<NotificationPreferences> savePreferences(
    NotificationPreferences preferences,
  ) async {
    final stored = _withScope(preferences, _settings.preferences, _random);
    _settings = _settings.copyWith(preferences: stored);
    return stored;
  }

  @override
  Future<NotificationPreferences> ensureScope() =>
      savePreferences(_settings.preferences);

  @override
  Future<void> setOverride(ReminderOverride override) async =>
      _settings = _settings.copyWith(
        overrides: Map.unmodifiable({
          ..._settings.overrides,
          override.subscriptionId: override,
        }),
      );

  @override
  Future<int> importLegacy() async {
    final imports = LegacyReminders.toImport(
      _subscriptions(),
      _settings.overrides,
    );
    if (imports.isEmpty) return 0;
    _settings = NotificationSettings(
      preferences: _seeded(_settings.preferences),
      overrides: Map.unmodifiable({
        ..._settings.overrides,
        for (final override in imports) override.subscriptionId: override,
      }),
    );
    return imports.length;
  }

  @override
  Future<int> removeStaleOverrides() async {
    final stale = LegacyReminders.staleIds(
      _settings.overrides,
      _subscriptions(),
    );
    if (stale.isEmpty) return 0;
    _settings = _settings.copyWith(
      overrides: Map.unmodifiable(
        {..._settings.overrides}..removeWhere((id, _) => stale.contains(id)),
      ),
    );
    return stale.length;
  }

  @override
  Future<void> recordZone(String zoneId) async =>
      _settings = _settings.copyWith(
        preferences: _settings.preferences.copyWith(lastZoneId: zoneId),
      );
}

/// Stores reminder settings in the identity's own sembast database (the
/// same file as its subscriptions), so isolation, erase and account
/// deletion follow the Phase 5 rules automatically. Nothing here is synced.
///
/// Corrupt records are skipped and left in place, never deleted: unreadable
/// preferences load as the defaults, and an unreadable override is neither
/// imported over nor removed by housekeeping.
class SembastNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  SembastNotificationPreferencesRepository._(
    this._database,
    this._subscriptions,
    this._settings,
    this._unreadableOverrides,
    this._random,
  );

  static final StoreRef<String, Map<String, Object?>> preferencesStore =
      stringMapStoreFactory.store('notification_preferences');
  static final StoreRef<String, Map<String, Object?>> overrideStore =
      stringMapStoreFactory.store('notification_overrides');

  static const String preferencesKey = 'preferences';

  final Database _database;
  final SubscriptionRepository _subscriptions;
  final Set<String> _unreadableOverrides;
  final Random? _random;
  NotificationSettings _settings;

  /// Loads the stored settings once.
  static Future<SembastNotificationPreferencesRepository> open(
    Database database,
    SubscriptionRepository subscriptions, {
    Random? random,
  }) async {
    final record = await preferencesStore.record(preferencesKey).get(database);
    final preferences =
        (record == null
            ? null
            : NotificationSettingsCodec.preferencesFromMap(record)) ??
        NotificationPreferences.defaults;
    final overrides = <String, ReminderOverride>{};
    final unreadable = <String>{};
    for (final entry in await overrideStore.find(database)) {
      final override = NotificationSettingsCodec.overrideFromMap(entry.value);
      if (override == null || override.subscriptionId != entry.key) {
        unreadable.add(entry.key);
      } else {
        overrides[entry.key] = override;
      }
    }
    return SembastNotificationPreferencesRepository._(
      database,
      subscriptions,
      NotificationSettings(
        preferences: preferences,
        overrides: Map.unmodifiable(overrides),
      ),
      unreadable,
      random,
    );
  }

  @override
  NotificationSettings get settings => _settings;

  @override
  Future<NotificationPreferences> savePreferences(
    NotificationPreferences preferences,
  ) async {
    final stored = _withScope(preferences, _settings.preferences, _random);
    await preferencesStore
        .record(preferencesKey)
        .put(_database, NotificationSettingsCodec.preferencesToMap(stored));
    _settings = _settings.copyWith(preferences: stored);
    return stored;
  }

  @override
  Future<NotificationPreferences> ensureScope() async {
    final current = _settings.preferences;
    if (current.scopeId != null) return current;
    return savePreferences(current);
  }

  @override
  Future<void> setOverride(ReminderOverride override) async {
    final id = override.subscriptionId;
    await overrideStore
        .record(id)
        .put(_database, NotificationSettingsCodec.overrideToMap(override));
    _unreadableOverrides.remove(id);
    _settings = _settings.copyWith(
      overrides: Map.unmodifiable({..._settings.overrides, id: override}),
    );
  }

  @override
  Future<int> importLegacy() async {
    // This identity's own subscriptions, never whatever a caller holds.
    final imports = LegacyReminders.toImport(
      _subscriptions.fetchAll(),
      _settings.overrides,
      skip: _unreadableOverrides,
    );
    if (imports.isEmpty) return 0;
    final preferences = _withScope(
      _seeded(_settings.preferences),
      _settings.preferences,
      _random,
    );
    await _database.transaction((txn) async {
      for (final override in imports) {
        await overrideStore
            .record(override.subscriptionId)
            .put(txn, NotificationSettingsCodec.overrideToMap(override));
      }
      await preferencesStore
          .record(preferencesKey)
          .put(txn, NotificationSettingsCodec.preferencesToMap(preferences));
    });
    _settings = NotificationSettings(
      preferences: preferences,
      overrides: Map.unmodifiable({
        ..._settings.overrides,
        for (final override in imports) override.subscriptionId: override,
      }),
    );
    return imports.length;
  }

  @override
  Future<int> removeStaleOverrides() async {
    final stale = LegacyReminders.staleIds(
      _settings.overrides,
      _subscriptions.fetchAll(),
    );
    if (stale.isEmpty) return 0;
    await _database.transaction((txn) async {
      for (final id in stale) {
        await overrideStore.record(id).delete(txn);
      }
    });
    _settings = _settings.copyWith(
      overrides: Map.unmodifiable(
        {..._settings.overrides}..removeWhere((id, _) => stale.contains(id)),
      ),
    );
    return stale.length;
  }

  @override
  Future<void> recordZone(String zoneId) async {
    await savePreferences(_settings.preferences.copyWith(lastZoneId: zoneId));
  }
}

/// [preferences] with the identity's scope: the [current] stored one wins,
/// then the one given, then a new one.
NotificationPreferences _withScope(
  NotificationPreferences preferences,
  NotificationPreferences current,
  Random? random,
) => preferences.copyWith(
  scopeId:
      current.scopeId ??
      preferences.scopeId ??
      ReminderScope.generate(random ?? Random.secure()),
);

NotificationPreferences _seeded(NotificationPreferences preferences) =>
    preferences.legacySeedVersion >= LegacyReminders.seedVersion
    ? preferences
    : preferences.copyWith(legacySeedVersion: LegacyReminders.seedVersion);

/// Map format of stored reminder settings (schema 1).
abstract final class NotificationSettingsCodec {
  static const int schemaVersion = 1;

  static Map<String, Object?> preferencesToMap(NotificationPreferences p) => {
    'schema': schemaVersion,
    'enabled': p.enabled,
    'offsetsDays': p.offsetsDays,
    'renewalDay': p.renewalDay,
    'reminderMinuteOfDay': p.reminderMinuteOfDay,
    'annualExtra': p.annualExtra,
    'hideDetails': p.hideDetails,
    'scopeId': p.scopeId,
    'lastZoneId': p.lastZoneId,
    'legacySeedVersion': p.legacySeedVersion,
  };

  /// Parses [preferencesToMap] output, or returns `null` when the record is
  /// unreadable (the caller falls back to the defaults).
  static NotificationPreferences? preferencesFromMap(Map<String, Object?> map) {
    final offsets = _intList(map['offsetsDays']);
    final enabled = map['enabled'];
    final renewalDay = map['renewalDay'];
    final minute = map['reminderMinuteOfDay'];
    final annualExtra = map['annualExtra'];
    final hideDetails = map['hideDetails'];
    final scopeId = map['scopeId'];
    final lastZoneId = map['lastZoneId'];
    final seed = map['legacySeedVersion'];
    if (map['schema'] != schemaVersion ||
        offsets == null ||
        enabled is! bool ||
        renewalDay is! bool ||
        minute is! int ||
        annualExtra is! bool ||
        hideDetails is! bool ||
        (scopeId != null && scopeId is! String) ||
        (lastZoneId != null && lastZoneId is! String) ||
        seed is! int) {
      return null;
    }
    try {
      return NotificationPreferences(
        enabled: enabled,
        offsetsDays: offsets,
        renewalDay: renewalDay,
        reminderMinuteOfDay: minute,
        annualExtra: annualExtra,
        hideDetails: hideDetails,
        scopeId: scopeId as String?,
        lastZoneId: lastZoneId as String?,
        legacySeedVersion: seed,
      );
    } on ArgumentError {
      return null;
    }
  }

  static Map<String, Object?> overrideToMap(ReminderOverride o) => {
    'schema': schemaVersion,
    'subscriptionId': o.subscriptionId,
    'mode': o.mode.name,
    'offsetsDays': o.offsetsDays,
    'renewalDay': o.renewalDay,
    'origin': o.origin.name,
  };

  /// Parses [overrideToMap] output, or returns `null` when unreadable.
  static ReminderOverride? overrideFromMap(Map<String, Object?> map) {
    final id = map['subscriptionId'];
    final mode = ReminderOverrideMode.values
        .where((value) => value.name == map['mode'])
        .firstOrNull;
    final origin = ReminderOverrideOrigin.values
        .where((value) => value.name == map['origin'])
        .firstOrNull;
    final offsets = _intList(map['offsetsDays']);
    final renewalDay = map['renewalDay'];
    if (map['schema'] != schemaVersion ||
        id is! String ||
        mode == null ||
        origin == null ||
        offsets == null ||
        renewalDay is! bool) {
      return null;
    }
    try {
      return switch (mode) {
        ReminderOverrideMode.inherit when offsets.isEmpty && !renewalDay =>
          ReminderOverride.inherit(id, origin: origin),
        ReminderOverrideMode.off when offsets.isEmpty && !renewalDay =>
          ReminderOverride.off(id, origin: origin),
        ReminderOverrideMode.custom => ReminderOverride.custom(
          id,
          offsetsDays: offsets,
          renewalDay: renewalDay,
          origin: origin,
        ),
        _ => null,
      };
    } on ArgumentError {
      return null;
    }
  }

  static List<int>? _intList(Object? value) {
    if (value is! List) return null;
    final result = <int>[];
    for (final item in value) {
      if (item is! int) return null;
      result.add(item);
    }
    return result;
  }
}
