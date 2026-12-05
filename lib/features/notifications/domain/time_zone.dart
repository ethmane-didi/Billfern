/// Time-zone interfaces for renewal reminders (specification section 10).
///
/// Pure contracts: `WallClock` and the planner depend only on [ZoneRules].
/// The production implementations (the bundled IANA database, the verified
/// platform fallback and `DeviceTimeZoneResolver`) live in `data/`. Nothing
/// here ever approximates future daylight-saving transitions with the
/// current UTC offset.
library;

/// The UTC offset rules of one time zone: everything reminder scheduling
/// needs from a time-zone database.
abstract interface class ZoneRules {
  /// IANA identifier, e.g. `Europe/Oslo`.
  String get id;

  /// The offset from UTC in force at [instant] (compared as an absolute
  /// instant, whatever its `isUtc` flag).
  Duration offsetAt(DateTime instant);
}

/// Where resolved zone rules came from (section 10.4).
enum ZoneSource {
  /// The native IANA id, resolved in the bundled database.
  database,

  /// The operating system's own rules, verified per date.
  platform,
}

/// Why reminder times couldn't be confirmed.
enum ZoneDeferralReason {
  /// No zone id and no verified platform rules.
  unavailable,

  /// The rules disagree with the operating system and no verified fallback
  /// exists.
  unverified,
}

/// Why the verified platform rules were used instead of the bundled
/// database (a non-identifying status; section 10.4).
enum ZoneFallbackReason {
  /// The native channel gave no zone id.
  idUnavailable,

  /// The zone id isn't in the bundled database.
  idUnknown,

  /// The bundled database disagrees with the operating system (for example
  /// after a government changed its rules).
  databaseMismatch,
}

/// The outcome of resolving the device's time zone.
sealed class ZoneResolution {
  const ZoneResolution();
}

/// Rules that can be used for scheduling.
final class ZoneResolved extends ZoneResolution {
  const ZoneResolved(this.rules, this.source, {this.fallbackReason});

  final ZoneRules rules;
  final ZoneSource source;

  /// Set when [source] is [ZoneSource.platform].
  final ZoneFallbackReason? fallbackReason;
}

/// Scheduling must be deferred: the reconcile makes no changes and retries
/// on the next trigger (section 10.4).
final class ZoneDeferred extends ZoneResolution {
  const ZoneDeferred(this.reason);

  final ZoneDeferralReason reason;
}

/// Resolves the device's current time zone (`DeviceTimeZoneResolver`).
abstract interface class TimeZoneResolver {
  /// The rules for the device's current zone: the native IANA id in the
  /// bundled database, else verified platform rules, else [ZoneDeferred].
  Future<ZoneResolution> resolve();

  /// Whether [rules] agree with the operating system's offset at every one
  /// of [instants] (the database staleness check in section 10.4). Where the
  /// platform offers no zone rules to compare with (desktop, tests) there is
  /// nothing to disagree with, and the answer is `true`.
  Future<bool> agreesWithPlatform(ZoneRules rules, Iterable<DateTime> instants);

  /// The verified platform rules (section 10.4, step 2), used when the
  /// bundled database disagrees with the operating system at a planned
  /// fire time. [ZoneDeferred] when no verified platform rules exist.
  Future<ZoneResolution> platformFallback();
}
