import 'package:billfern/features/notifications/data/device_gateway.dart';
import 'package:billfern/features/notifications/data/device_time_zone_resolver.dart';
import 'package:billfern/features/notifications/data/time_zone_database.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/features/notifications/domain/wall_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart' as fixtures;

class _Device implements DeviceGateway {
  _Device(this.id, {this.fails = false});

  final String? id;
  final bool fails;
  int calls = 0;

  @override
  Future<String?> timeZoneId() async {
    calls++;
    if (fails) throw StateError('channel gone');
    return id;
  }

  @override
  Future<bool> openNotificationSettings() async => false;
}

/// Specification section 10.4: the native id in the bundled database, the
/// verified platform fallback, and recoverable deferral.
void main() {
  final now = DateTime.utc(2027, 1, 15, 9);

  DeviceTimeZoneResolver resolver(
    String? id, {
    PlatformOffset? platform,
    bool fails = false,
  }) => DeviceTimeZoneResolver(
    device: _Device(id, fails: fails),
    now: () => now,
    platformOffsets: platform,
  );

  /// The operating system's rules for Oslo (from the N1 fixture).
  Duration osOslo(DateTime t) => fixtures.oslo.offsetAt(t);

  group('primary: native id in the bundled database', () {
    test('agreeing with the operating system', () async {
      final result = await resolver('Europe/Oslo', platform: osOslo).resolve();
      expect(result, isA<ZoneResolved>());
      result as ZoneResolved;
      expect(result.source, ZoneSource.database);
      expect(result.rules.id, 'Europe/Oslo');
      expect(result.rules, isA<DatabaseZoneRules>());
      expect(result.fallbackReason, isNull);
    });

    test('a legacy alias resolves', () async {
      final result =
          await resolver(
                'Asia/Calcutta',
                platform: (_) => const Duration(hours: 5, minutes: 30),
              ).resolve()
              as ZoneResolved;
      expect(result.source, ZoneSource.database);
      expect(result.rules.offsetAt(now), const Duration(hours: 5, minutes: 30));
    });

    test('without platform rules (desktop, tests) the database is used', () {
      return expectLater(
        resolver('America/New_York').resolve(),
        completion(
          isA<ZoneResolved>().having(
            (r) => r.source,
            'source',
            ZoneSource.database,
          ),
        ),
      );
    });
  });

  group('verified platform fallback', () {
    test('unknown id', () async {
      final result =
          await resolver('Mars/Olympus_Mons', platform: osOslo).resolve()
              as ZoneResolved;
      expect(result.source, ZoneSource.platform);
      expect(result.fallbackReason, ZoneFallbackReason.idUnknown);
      expect(result.rules, isA<PlatformZoneRules>());
      expect(result.rules.id, 'Mars/Olympus_Mons');
    });

    test('no id from the native channel', () async {
      final result =
          await resolver(null, platform: osOslo).resolve() as ZoneResolved;
      expect(result.source, ZoneSource.platform);
      expect(result.fallbackReason, ZoneFallbackReason.idUnavailable);
      expect(result.rules.id, PlatformZoneRules.unknownId);
    });

    test('a failing native channel behaves like no id', () async {
      final result =
          await resolver('Europe/Oslo', platform: osOslo, fails: true).resolve()
              as ZoneResolved;
      expect(result.fallbackReason, ZoneFallbackReason.idUnavailable);
    });

    test(
      'database disagrees with the operating system (stale rules)',
      () async {
        // The OS says Oslo is +02:00 in January: its rules changed after the
        // bundled database was built.
        final result =
            await resolver(
                  'Europe/Oslo',
                  platform: (t) => osOslo(t) + const Duration(hours: 1),
                ).resolve()
                as ZoneResolved;
        expect(result.source, ZoneSource.platform);
        expect(result.fallbackReason, ZoneFallbackReason.databaseMismatch);
        expect(result.rules.offsetAt(now), const Duration(hours: 2));
      },
    );

    test('platform rules follow each date, never today\'s offset', () async {
      final result =
          await resolver(null, platform: osOslo).resolve() as ZoneResolved;
      // Resolved in January (+01:00), a July reminder still uses +02:00.
      expect(
        WallClock.resolve(result.rules, DateTime(2027, 7, 15), 9 * 60),
        DateTime.utc(2027, 7, 15, 7),
      );
    });
  });

  group('deferral (recoverable, never an exception)', () {
    test('unknown id and no platform rules', () async {
      final result = await resolver('Mars/Olympus_Mons').resolve();
      expect(
        result,
        isA<ZoneDeferred>().having(
          (r) => r.reason,
          'reason',
          ZoneDeferralReason.unverified,
        ),
      );
    });

    test('no id and no platform rules', () async {
      final result = await resolver(null).resolve();
      expect(
        result,
        isA<ZoneDeferred>().having(
          (r) => r.reason,
          'reason',
          ZoneDeferralReason.unavailable,
        ),
      );
    });

    test('implausible platform offsets are not trusted', () async {
      for (final offset in [
        const Duration(hours: 15),
        const Duration(hours: 1, seconds: 30),
      ]) {
        final result = await resolver(null, platform: (_) => offset).resolve();
        expect(result, isA<ZoneDeferred>(), reason: '$offset');
      }
    });

    test('a throwing platform is not trusted', () async {
      final result = await resolver(
        'Mars/Olympus_Mons',
        platform: (_) => throw StateError('no tz'),
      ).resolve();
      expect(result, isA<ZoneDeferred>());
    });

    test('stale database and implausible platform: deferred', () async {
      final result = await resolver(
        'Europe/Oslo',
        platform: (_) => const Duration(hours: 20),
      ).resolve();
      expect(
        result,
        isA<ZoneDeferred>().having(
          (r) => r.reason,
          'reason',
          ZoneDeferralReason.unverified,
        ),
      );
    });
  });

  group('agreesWithPlatform (staleness check at planned fire times)', () {
    final oslo = BundledTimeZones.lookup('Europe/Oslo')!;
    final fireAts = [
      DateTime.utc(2027, 2, 1, 8),
      DateTime.utc(2027, 4, 1, 7),
      DateTime.utc(2027, 11, 1, 8),
    ];

    test('true when every instant matches', () async {
      expect(
        await resolver(
          'Europe/Oslo',
          platform: osOslo,
        ).agreesWithPlatform(oslo, fireAts),
        isTrue,
      );
    });

    test('false when a future instant differs', () async {
      // An OS that abolished daylight saving: +01:00 all year. Today agrees;
      // the April reminder doesn't.
      final abolished = resolver(
        'Europe/Oslo',
        platform: (_) => const Duration(hours: 1),
      );
      expect(await abolished.agreesWithPlatform(oslo, [now]), isTrue);
      expect(await abolished.agreesWithPlatform(oslo, fireAts), isFalse);
    });

    test('false when the comparison fails', () async {
      final failing = resolver(
        'Europe/Oslo',
        platform: (_) => throw StateError('no tz'),
      );
      expect(await failing.agreesWithPlatform(oslo, fireAts), isFalse);
    });

    test('true when the platform offers no rules to compare', () async {
      expect(
        await resolver('Europe/Oslo').agreesWithPlatform(oslo, fireAts),
        isTrue,
      );
    });
  });

  group('platform fallback (stale database at a fire time)', () {
    test('verified platform rules, flagged as a database mismatch', () async {
      final result =
          await resolver('Europe/Oslo', platform: osOslo).platformFallback()
              as ZoneResolved;
      expect(result.source, ZoneSource.platform);
      expect(result.fallbackReason, ZoneFallbackReason.databaseMismatch);
      expect(result.rules, isA<PlatformZoneRules>());
      expect(result.rules.id, 'Europe/Oslo');
      // The OS is asked per instant: summer and winter differ.
      expect(
        result.rules.offsetAt(DateTime.utc(2027, 7, 1)),
        const Duration(hours: 2),
      );
      expect(result.rules.offsetAt(now), const Duration(hours: 1));
    });

    test('defers without platform rules', () async {
      expect(
        await resolver('Europe/Oslo').platformFallback(),
        isA<ZoneDeferred>().having(
          (d) => d.reason,
          'reason',
          ZoneDeferralReason.unverified,
        ),
      );
    });

    test('defers when the platform answers are implausible', () async {
      expect(
        await resolver(
          'Europe/Oslo',
          platform: (_) => const Duration(hours: 30),
        ).platformFallback(),
        isA<ZoneDeferred>(),
      );
    });
  });

  test('the device is asked again on every resolve (zone changes)', () async {
    final device = _Device('Europe/Oslo');
    final r = DeviceTimeZoneResolver(device: device, now: () => now);
    await r.resolve();
    await r.resolve();
    expect(device.calls, 2);
  });
}
