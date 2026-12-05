import 'dart:async';

import 'package:billfern/features/notifications/application/notification_scheduler.dart';
import 'package:billfern/features/notifications/application/reminder_schedule_status.dart';
import 'package:billfern/features/notifications/data/notification_device_state.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/data/notification_preferences_repository.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_notification_gateway.dart';
import 'notification_fixtures.dart';

/// Override writes can be made to fail.
class _FailingOverrides implements NotificationPreferencesRepository {
  _FailingOverrides(this.inner);

  final NotificationPreferencesRepository inner;
  bool fail = false;
  bool failStale = false;
  int writes = 0;

  @override
  NotificationSettings get settings => inner.settings;

  @override
  Future<NotificationPreferences> savePreferences(NotificationPreferences p) =>
      inner.savePreferences(p);

  @override
  Future<NotificationPreferences> ensureScope() => inner.ensureScope();

  @override
  Future<void> setOverride(ReminderOverride override) async {
    writes++;
    if (fail) throw StateError('disk full');
    await inner.setOverride(override);
  }

  @override
  Future<int> importLegacy() => inner.importLegacy();

  @override
  Future<int> removeStaleOverrides() async {
    if (failStale) throw StateError('disk full');
    return inner.removeStaleOverrides();
  }

  @override
  Future<void> recordZone(String zoneId) => inner.recordZone(zoneId);
}

/// N5 additions to the scheduler: the confirmed reminder list for the
/// notification centre, queued per-subscription writes, the cold-start tap
/// and the idle point taps wait for.
void main() {
  late FakeNotificationGateway os;
  late List<Subscription> subs;
  late _FailingOverrides settings;
  ReminderTarget? target;

  NotificationScheduler scheduler() => NotificationScheduler(
    gateway: os,
    resolver: FakeTimeZoneResolver(
      const ZoneResolved(utc, ZoneSource.database),
    ),
    now: () => now,
    target: () => target,
    isolation: InMemoryNotificationDeviceState(),
    locale: 'en_US',
  );

  setUp(() {
    os = FakeNotificationGateway(now: () => now);
    subs = [
      rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10)),
      rsub(2, name: 'Spotify', anchor: DateTime(2026, 12, 1)),
    ];
    settings = _FailingOverrides(
      InMemoryNotificationPreferencesRepository(
        subscriptions: () => subs,
        initial: NotificationSettings(
          preferences: prefs(),
          overrides: inherit(subs),
        ),
      ),
    );
    target = ReminderTarget(settings: settings, subscriptions: () => subs);
  });

  group('confirmed reminders', () {
    test('every confirmed renewal reminder is listed with its subscription, '
        'renewal date and offset, nearest first', () async {
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.scheduled);
      expect(status.scheduled, hasLength(status.upcomingTotal));
      expect(status.scheduled.length, greaterThan(UpcomingReminder.listLimit));
      expect(status.upcoming, status.scheduled.take(5).toList());
      for (final r in status.scheduled) {
        expect(r.subscriptionId, isIn([uid(1), uid(2)]));
        expect(r.renewalDate, isNotNull);
        expect(r.offsetDays, isIn([1, 3]));
        expect(r.kind, isNot(ReminderKind.replenish));
      }
      final times = [for (final r in status.scheduled) r.fireAt];
      expect(times, [...times]..sort());
      final spotify = status.scheduled.first;
      expect(spotify.subscriptionId, uid(2));
      expect(spotify.renewalDate, DateTime(2026, 12, 1));
      expect(spotify.offsetDays, 3);
    });

    test('a reminder the OS refused is never listed', () async {
      final first = await scheduler().reconcile();
      // Schedules are issued nearest first: refuse the nearest one.
      final nearestId = int.parse(os.calls('schedule').first.split(':')[1]);
      os = FakeNotificationGateway(now: () => now)
        ..failScheduleIds.add(nearestId);
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.partial);
      expect(status.scheduled, isNot(contains(first.scheduled.first)));
      expect(status.scheduled, hasLength(first.scheduled.length - 1));
    });

    test('duplicates removed by the verify step are listed once', () async {
      os.duplicateOffset = 1000000;
      final status = await scheduler().reconcile();
      final keys = {
        for (final r in status.scheduled)
          '${r.subscriptionId}|${r.renewalDate}|${r.offsetDays}',
      };
      expect(keys, hasLength(status.scheduled.length));
    });

    test('nothing is listed when reminders are off or blocked', () async {
      settings = _FailingOverrides(
        InMemoryNotificationPreferencesRepository(
          subscriptions: () => subs,
          initial: NotificationSettings(
            preferences: prefs().copyWith(enabled: false),
            overrides: inherit(subs),
          ),
        ),
      );
      target = ReminderTarget(settings: settings, subscriptions: () => subs);
      expect((await scheduler().reconcile()).scheduled, isEmpty);
    });
  });

  group('setOverride', () {
    test('stores the choice for a current personal subscription', () async {
      final s = scheduler();
      final custom = ReminderOverride.custom(uid(1), offsetsDays: [7]);
      expect(
        await s.setOverride(
          expected: settings,
          generation: s.generation,
          override: custom,
        ),
        isTrue,
      );
      expect(settings.settings.overrides[uid(1)], custom);
    });

    test('never writes the legacy synced field', () async {
      final s = scheduler();
      final before = subs.first.reminder;
      await s.setOverride(
        expected: settings,
        generation: s.generation,
        override: ReminderOverride.off(uid(1)),
      );
      expect(subs.first.reminder, before);
      expect(subs.first.reminder, ReminderPreference.oneDayBefore);
    });

    test('an unchanged choice writes nothing', () async {
      final s = scheduler();
      expect(
        await s.setOverride(
          expected: settings,
          generation: s.generation,
          override: ReminderOverride.inherit(uid(1)),
        ),
        isTrue,
      );
      expect(settings.writes, 0);
    });

    test('refuses unknown, ended and other-identity writes', () async {
      final s = scheduler();
      subs.add(
        rsub(3, anchor: DateTime(2026, 12, 3), endedOn: DateTime(2026, 11, 20)),
      );
      for (final id in [uid(9), uid(3)]) {
        expect(
          await s.setOverride(
            expected: settings,
            generation: s.generation,
            override: ReminderOverride.off(id),
          ),
          isFalse,
        );
      }
      // A repository that is no longer the active identity's.
      final other = InMemoryNotificationPreferencesRepository(
        subscriptions: () => subs,
      );
      expect(
        await s.setOverride(
          expected: other,
          generation: s.generation,
          override: ReminderOverride.off(uid(1)),
        ),
        isFalse,
      );
      expect(settings.writes, 0);
    });

    test('a write that outlives an identity change writes nothing', () async {
      final s = scheduler();
      final generation = s.generation;
      await s.changeIdentity(() async {});
      expect(
        await s.setOverride(
          expected: settings,
          generation: generation,
          override: ReminderOverride.off(uid(1)),
        ),
        isFalse,
      );
      expect(settings.writes, 0);
    });

    test('storage errors propagate and change nothing', () async {
      final s = scheduler();
      settings.fail = true;
      await expectLater(
        s.setOverride(
          expected: settings,
          generation: s.generation,
          override: ReminderOverride.off(uid(1)),
        ),
        throwsStateError,
      );
      expect(
        settings.settings.overrides[uid(1)],
        ReminderOverride.inherit(uid(1)),
      );
    });

    test('the reconcile after a change follows it', () async {
      final s = scheduler();
      await s.reconcile();
      await s.setOverride(
        expected: settings,
        generation: s.generation,
        override: ReminderOverride.off(uid(1)),
      );
      final status = await s.reconcile();
      expect(
        status.scheduled.where((r) => r.subscriptionId == uid(1)),
        isEmpty,
      );
      expect(
        status.scheduled.where((r) => r.subscriptionId == uid(2)),
        isNotEmpty,
      );
    });
  });

  group('taps', () {
    test('the launch tap is taken once, after initializing', () async {
      final s = scheduler();
      os.launchTap = const NotificationTap(
        notificationId: 4,
        payload: null,
        launchedApp: true,
      );
      final tap = await s.takeLaunchTap();
      expect(tap?.notificationId, 4);
      expect(os.log.first, 'initialize');
      expect(await s.takeLaunchTap(), isNull);
      expect(os.requestPermissionCalls, 0);
    });

    test('unsupported platforms have no launch tap', () async {
      os = FakeNotificationGateway(now: () => now, isSupported: false)
        ..launchTap = const NotificationTap(
          notificationId: 4,
          payload: null,
          launchedApp: true,
        );
      expect(await scheduler().takeLaunchTap(), isNull);
    });

    test('idle waits for queued work, including an identity change', () async {
      final s = scheduler();
      final gate = Completer<void>();
      os.onPending = () => gate.future;
      final switched = <String>[];
      unawaited(s.changeIdentity(() async => switched.add('switch')));
      var idle = false;
      unawaited(s.idle().then((_) => idle = true));
      await pumpEventQueue();
      expect(idle, isFalse);
      gate.complete();
      await pumpEventQueue();
      expect(switched, ['switch']);
      expect(idle, isTrue);
    });
  });

  group('housekeeping (N6, section 8.4)', () {
    test('the record of a deleted subscription is removed by the next '
        'reconcile, and its reminders are cancelled', () async {
      final s = scheduler();
      await s.reconcile();
      expect(settings.settings.overrides.keys, {uid(1), uid(2)});
      subs = [subs.first];
      final status = await s.reconcile();
      expect(status.state, ReminderScheduleState.scheduled);
      expect(settings.settings.overrides.keys, {uid(1)});
      expect(
        {
          for (final p in os.pendingPayloads)
            if (p != null && p.kind != ReminderKind.replenish) p.subscriptionId,
        },
        {uid(1)},
      );
    });

    test('a failed cleanup never blocks scheduling', () async {
      subs = [subs.first];
      settings.failStale = true;
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.scheduled);
      expect(settings.settings.overrides.containsKey(uid(2)), isTrue);
      expect(os.pendingPayloads, isNotEmpty);
    });
  });
}
