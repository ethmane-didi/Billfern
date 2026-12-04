import '../domain/time_zone.dart';
import 'device_gateway.dart';
import 'time_zone_database.dart';

/// The production [TimeZoneResolver] (specification section 10.4):
///
/// 1. **Primary:** the native IANA id (`DeviceGateway.timeZoneId`) resolved
///    in the bundled database, accepted only if it agrees with the
///    operating system's offset now.
/// 2. **Verified platform fallback:** the operating system's own rules for
///    each instant, used when the id is missing, unknown to the database, or
///    disagrees with the operating system. Only where [platformOffsets] is
///    available (iOS and Android), and only if the platform's answers are
///    plausible.
/// 3. **Deferral:** otherwise [ZoneDeferred]; the caller changes nothing
///    and retries on the next trigger. Never an exception.
///
/// No path uses the current UTC offset alone to predict future offsets.
class DeviceTimeZoneResolver implements TimeZoneResolver {
  DeviceTimeZoneResolver({
    required this._device,
    required this._now,
    this._platformOffsets,
  });

  final DeviceGateway _device;
  final DateTime Function() _now;

  /// The operating system's per-instant offsets, or `null` where the
  /// platform's local time isn't the device's zone (desktop, tests).
  final PlatformOffset? _platformOffsets;

  /// Every real UTC offset lies within ±14 hours (and is whole minutes).
  static const Duration _maxOffset = Duration(hours: 14);

  @override
  Future<ZoneResolution> resolve() async {
    final id = await _zoneId();
    final ZoneRules? database = _databaseRules(id);
    final instant = _now();

    if (database != null) {
      if (await agreesWithPlatform(database, [instant])) {
        return ZoneResolved(database, ZoneSource.database);
      }
    }

    final reason = id == null
        ? ZoneFallbackReason.idUnavailable
        : database == null
        ? ZoneFallbackReason.idUnknown
        : ZoneFallbackReason.databaseMismatch;
    final platform = _verifiedPlatformRules(id, instant);
    if (platform != null) {
      return ZoneResolved(
        platform,
        ZoneSource.platform,
        fallbackReason: reason,
      );
    }
    return ZoneDeferred(
      id == null
          ? ZoneDeferralReason.unavailable
          : ZoneDeferralReason.unverified,
    );
  }

  @override
  Future<bool> agreesWithPlatform(
    ZoneRules rules,
    Iterable<DateTime> instants,
  ) async {
    final offsets = _platformOffsets;
    if (offsets == null) return true;
    try {
      for (final instant in instants) {
        if (rules.offsetAt(instant) != offsets(instant.toUtc())) return false;
      }
      return true;
    } on Object {
      // A failing comparison can't confirm the rules.
      return false;
    }
  }

  @override
  Future<ZoneResolution> platformFallback() async {
    final id = await _zoneId();
    final platform = _verifiedPlatformRules(id, _now());
    if (platform == null) {
      return const ZoneDeferred(ZoneDeferralReason.unverified);
    }
    return ZoneResolved(
      platform,
      ZoneSource.platform,
      fallbackReason: ZoneFallbackReason.databaseMismatch,
    );
  }

  Future<String?> _zoneId() async {
    try {
      return await _device.timeZoneId();
    } on Object {
      return null;
    }
  }

  static ZoneRules? _databaseRules(String? id) {
    try {
      return BundledTimeZones.lookup(id);
    } on Object {
      // An unreadable database behaves like an unknown id.
      return null;
    }
  }

  /// Platform rules, if the platform gives a plausible offset for [instant]
  /// and for the same instant a day either side.
  PlatformZoneRules? _verifiedPlatformRules(String? id, DateTime instant) {
    final offsets = _platformOffsets;
    if (offsets == null) return null;
    try {
      for (final probe in [
        instant.subtract(const Duration(days: 1)),
        instant,
        instant.add(const Duration(days: 1)),
      ]) {
        if (!_plausible(offsets(probe.toUtc()))) return null;
      }
    } on Object {
      return null;
    }
    return PlatformZoneRules(
      id: id ?? PlatformZoneRules.unknownId,
      offsets: offsets,
    );
  }

  static bool _plausible(Duration offset) =>
      offset.abs() <= _maxOffset && offset.inSeconds % 60 == 0;
}
