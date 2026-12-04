import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../domain/time_zone.dart';

/// The bundled IANA time-zone database (`timezone`'s `latest_all`, approved
/// decision D16), so legacy aliases that devices still report (for example
/// `Asia/Calcutta` or `US/Eastern`) resolve.
abstract final class BundledTimeZones {
  /// The IANA release embedded in `timezone` 0.11.2 (the header of
  /// `latest_all.dart`). Staleness is detected at run time by comparing
  /// offsets with the operating system (section 10.4), never from this
  /// label alone.
  static const String dataVersion = '2026e';

  /// Names some platforms report for UTC that aren't links in every
  /// database release.
  static const Map<String, String> _utcAliases = {
    'UTC': 'Etc/UTC',
    'GMT': 'Etc/GMT',
    'Z': 'Etc/UTC',
    'Zulu': 'Etc/UTC',
  };

  static bool _ready = false;

  /// Loads the database once. Later calls do nothing.
  static void ensureInitialized() {
    if (_ready) return;
    tzdata.initializeTimeZones();
    _ready = true;
  }

  /// The rules for [id], or `null` when the database doesn't know it.
  static ZoneRules? lookup(String? id) {
    if (id == null || id.isEmpty) return null;
    ensureInitialized();
    final location = _location(id) ?? _location(_utcAliases[id]);
    return location == null ? null : DatabaseZoneRules(location);
  }

  /// The UTC location used to hand absolute instants to the notification
  /// plugin. Its name (`UTC`) is understood by both iOS (`NSTimeZone`) and
  /// Android (`ZoneId`), so the native side never applies its own
  /// daylight-saving rules to Billfern's instants.
  static tz.Location get utc {
    ensureInitialized();
    return _location('UTC') ?? tz.UTC;
  }

  static tz.Location? _location(String? id) {
    if (id == null) return null;
    final database = tz.timeZoneDatabase;
    return database.locations[id];
  }
}

/// [ZoneRules] backed by a location in the bundled IANA database: every
/// historical and scheduled transition, never the current offset projected
/// forward.
final class DatabaseZoneRules implements ZoneRules {
  DatabaseZoneRules(this.location);

  final tz.Location location;

  @override
  String get id => location.name;

  @override
  Duration offsetAt(DateTime instant) =>
      location.timeZone(instant.millisecondsSinceEpoch).offset;

  @override
  bool operator ==(Object other) =>
      other is DatabaseZoneRules && other.location.name == location.name;

  @override
  int get hashCode => location.name.hashCode;

  @override
  String toString() => 'DatabaseZoneRules($id)';
}

/// The operating system's UTC offset at an instant.
typedef PlatformOffset = Duration Function(DateTime instant);

/// The operating system's own zone rules, queried for **each instant**
/// (`DateTime.toLocal`), never today's offset projected forward
/// (section 10.4, verified platform fallback).
Duration systemLocalOffset(DateTime instant) =>
    instant.toUtc().toLocal().timeZoneOffset;

/// [ZoneRules] answered by the operating system for each instant.
final class PlatformZoneRules implements ZoneRules {
  const PlatformZoneRules({required this.id, required this.offsets});

  /// The zone id the device reported, or [unknownId] when it gave none.
  @override
  final String id;

  final PlatformOffset offsets;

  /// The id recorded when the device reports no zone id.
  static const String unknownId = 'platform';

  @override
  Duration offsetAt(DateTime instant) => offsets(instant.toUtc());

  @override
  String toString() => 'PlatformZoneRules($id)';
}
