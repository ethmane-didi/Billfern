import 'package:billfern/features/notifications/application/notification_scheduler.dart';
import 'package:billfern/features/notifications/application/reminder_schedule_status.dart';
import 'package:billfern/features/notifications/data/notification_device_state.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/data/notification_preferences_repository.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:billfern/features/notifications/domain/reminder_planner.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_notification_gateway.dart';
import 'notification_fixtures.dart';

/// Specification sections 8 and 16.2: the serialized, identity-aware
/// reconciler over a fake operating system and an injected clock.
void main() {
  late DateTime clock;
  late FakeNotificationGateway os;
  late FakeTimeZoneResolver zones;
  late List<Subscription> subs;
  late InMemoryNotificationPreferencesRepository settings;
  late InMemoryNotificationDeviceState device;
  ReminderTarget? target;

  InMemoryNotificationPreferencesRepository repository(
    List<Subscription> Function() list, {
    NotificationPreferences? preferences,
    bool seedOverrides = true,
  }) => InMemoryNotificationPreferencesRepository(
    subscriptions: list,
    initial: NotificationSettings(
      preferences: preferences ?? prefs(),
      overrides: seedOverrides ? inherit(list()) : const {},
    ),
  );

  NotificationScheduler scheduler() => NotificationScheduler(
    gateway: os,
    resolver: zones,
    now: () => clock,
    target: () => target,
    isolation: device,
    locale: 'en_US',
  );

  ZoneRules zoneOf(ZoneResolution resolution) =>
      (resolution as ZoneResolved).rules;

  ReminderPlan expected({ZoneRules? zone}) => ReminderPlanner.plan(
    subscriptions: subs,
    preferences: settings.settings.preferences,
    overrides: settings.settings.overrides,
    now: clock,
    zone: zone ?? zoneOf(zones.resolution),
    locale: 'en_US',
  );

  Set<String> desired({ZoneRules? zone}) => {
    for (final r in expected(zone: zone).reminders)
      '${r.notificationId}:${r.payload.encode()}',
  };

  Set<String> pending() => {
    for (final p in os.pendingById.values) '${p.id}:${p.payload}',
  };

  void expectNoDuplicateKeys() {
    final keys = os.pendingKeys;
    expect(keys.toSet(), hasLength(keys.length), reason: 'duplicate keys');
    expect(os.pendingById.length, lessThanOrEqualTo(ReminderLimits.maxPending));
  }

  setUp(() {
    clock = now;
    os = FakeNotificationGateway(now: () => clock);
    zones = FakeTimeZoneResolver(const ZoneResolved(utc, ZoneSource.database));
    subs = [
      rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10)),
      rsub(2, name: 'Spotify', anchor: DateTime(2026, 12, 1)),
    ];
    settings = repository(() => subs);
    device = InMemoryNotificationDeviceState();
    target = ReminderTarget(settings: settings, subscriptions: () => subs);
  });

  group('reconcile', () {
    test('no subscriptions: nothing scheduled, nothing changed', () async {
      subs = [];
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.scheduled);
      expect(status.pendingCount, 0);
      expect(os.mutations, isEmpty);
    });

    test('schedules exactly the plan, nearest first', () async {
      final status = await scheduler().reconcile();
      final plan = expected();
      expect(plan.reminders, isNotEmpty);
      expect(pending(), desired());
      expect(os.calls('schedule'), [
        for (final r in plan.reminders) 'schedule:${r.notificationId}',
      ]);
      expect(status.state, ReminderScheduleState.scheduled);
      expect(status.pendingCount, plan.reminders.length);
      expect(status.zoneSource, ZoneSource.database);
      expectNoDuplicateKeys();
    });

    test('an already-correct schedule is left alone (idempotent)', () async {
      final s = scheduler();
      await s.reconcile();
      os.resetLog();
      final status = await s.reconcile();
      expect(os.mutations, isEmpty);
      expect(status.state, ReminderScheduleState.scheduled);
      expect(pending(), desired());
    });

    test('a missing reminder is scheduled again, nothing else', () async {
      final s = scheduler();
      await s.reconcile();
      final lost = os.pendingById.keys.first;
      os.pendingById.remove(lost);
      os.resetLog();
      await s.reconcile();
      expect(os.mutations, ['schedule:$lost']);
      expect(pending(), desired());
    });

    test('obsolete reminders are cancelled (subscription deleted)', () async {
      final s = scheduler();
      await s.reconcile();
      final netflixIds = [
        for (final r in expected().reminders)
          if (r.subscriptionId == uid(1)) r.notificationId,
      ];
      subs = [subs[1]];
      os.resetLog();
      await s.reconcile();
      expect(os.calls('cancel'), containsAll(['cancel:${netflixIds.first}']));
      expect(os.calls('schedule'), isEmpty);
      expect(pending(), desired());
      expect(
        os.pendingPayloads.any((p) => p!.subscriptionId == uid(1)),
        isFalse,
      );
    });

    test('changed content replaces the request under the same id', () async {
      final s = scheduler();
      await s.reconcile();
      final before = Map.of(os.pendingById);
      subs = [
        rsub(
          1,
          name: 'Netflix',
          priceMinor: 1999,
          anchor: DateTime(2026, 12, 10),
        ),
        subs[1],
      ];
      os.resetLog();
      await s.reconcile();
      final changed = [
        for (final r in expected().reminders)
          if (r.subscriptionId == uid(1)) r.notificationId,
      ];
      for (final id in changed) {
        expect(
          os.log.indexOf('cancel:$id'),
          lessThan(os.log.indexOf('schedule:$id')),
        );
        expect(os.pendingById[id]!.body, isNot(before[id]!.body));
        expect(os.pendingById[id]!.body, contains('19.99'));
      }
      expect(pending(), desired());
      expectNoDuplicateKeys();
    });

    test('a new renewal date replaces the old keys', () async {
      final s = scheduler();
      await s.reconcile();
      subs = [
        rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 15)),
        subs[1],
      ];
      await s.reconcile();
      expect(pending(), desired());
      expect(os.pendingKeys.where((k) => k.contains('2026-12-10')), isEmpty);
      expect(os.pendingKeys, contains('${uid(1)}|renewal|2026-12-15|3'));
    });

    test('pause cancels; resume schedules from the next renewal', () async {
      final s = scheduler();
      await s.reconcile();
      final active = subs[0];
      subs = [
        rsub(
          1,
          name: 'Netflix',
          anchor: DateTime(2026, 12, 10),
          pausedOn: DateTime(2026, 11, 24),
        ),
        subs[1],
      ];
      await s.reconcile();
      expect(
        os.pendingPayloads.any((p) => p!.subscriptionId == uid(1)),
        isFalse,
      );
      subs = [active, subs[1]];
      await s.reconcile();
      expect(pending(), desired());
      expect(
        os.pendingPayloads.any((p) => p!.subscriptionId == uid(1)),
        isTrue,
      );
    });

    test('a privacy change rewrites every reminder', () async {
      final s = scheduler();
      await s.reconcile();
      final count = os.pendingById.length;
      await settings.savePreferences(prefs(hideDetails: true));
      os.resetLog();
      await s.reconcile();
      expect(os.calls('schedule'), hasLength(count));
      expect(pending(), desired());
      for (final p in os.pendingById.values) {
        expect(p.title, isNot(contains('Netflix')));
        expect(p.body, isNot(contains('15.99')));
      }
    });

    test('reminders turned off: everything is cancelled', () async {
      final s = scheduler();
      await s.reconcile();
      await settings.savePreferences(
        settings.settings.preferences.copyWith(enabled: false),
      );
      final status = await s.reconcile();
      expect(status.state, ReminderScheduleState.off);
      expect(os.pendingById, isEmpty);
    });

    test('permission: denied, not determined, then granted', () async {
      final s = scheduler();
      await s.reconcile();
      os.permissionValue = NotificationPermission.denied;
      expect((await s.reconcile()).state, ReminderScheduleState.blocked);
      expect(os.pendingById, isEmpty);
      os.permissionValue = NotificationPermission.notDetermined;
      expect(
        (await s.reconcile()).state,
        ReminderScheduleState.permissionRequired,
      );
      os.permissionValue = NotificationPermission.granted;
      expect((await s.reconcile()).state, ReminderScheduleState.scheduled);
      expect(pending(), desired());
      expect(os.requestPermissionCalls, 0, reason: 'never asked by itself');
    });

    test(
      'permission is requested only when asked, through the queue',
      () async {
        final s = scheduler();
        await s.reconcile();
        expect(os.requestPermissionCalls, 0);
        os.requestResult = NotificationPermission.denied;
        expect(await s.requestPermission(), NotificationPermission.denied);
        expect(os.requestPermissionCalls, 1);
      },
    );

    test('unsupported platforms: no platform calls at all', () async {
      os = FakeNotificationGateway(now: () => clock, isSupported: false);
      final s = scheduler();
      final status = await s.reconcile();
      expect(status.state, ReminderScheduleState.unsupported);
      await s.changeIdentity(() async {});
      expect(await s.requestPermission(), NotificationPermission.unsupported);
      expect(os.log, ['discardTaps']);
      expect(device.isPending, isFalse);
    });

    test('no local store: idle, nothing touched', () async {
      target = null;
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.idle);
      expect(os.mutations, isEmpty);
    });

    test(
      'legacy choices are seeded the first time the planner sees them',
      () async {
        settings = repository(() => subs, seedOverrides: false);
        target = ReminderTarget(settings: settings, subscriptions: () => subs);
        await scheduler().reconcile();
        // rsub's legacy choice is one day before: Custom {1}.
        expect(settings.settings.overrides, hasLength(2));
        expect(
          os.pendingPayloads
              .where((p) => p!.kind == ReminderKind.renewal)
              .map((p) => p!.offset)
              .toSet(),
          {1},
        );
        expect(pending(), desired());
      },
    );

    test('a scope is generated when missing', () async {
      settings = repository(
        () => subs,
        preferences: NotificationPreferences(enabled: true),
      );
      target = ReminderTarget(settings: settings, subscriptions: () => subs);
      await scheduler().reconcile();
      final scopeId = settings.settings.preferences.scopeId;
      expect(scopeId, isNotNull);
      expect(os.pendingPayloads.every((p) => p!.scope == scopeId), isTrue);
    });
  });

  group('limits', () {
    test('at most 48 pending, one replenishment notice', () async {
      subs = [
        for (var n = 1; n <= 40; n++)
          rsub(n, anchor: DateTime(2026, 12, 1 + n % 28)),
      ];
      settings = repository(() => subs);
      target = ReminderTarget(settings: settings, subscriptions: () => subs);
      final s = scheduler();
      final status = await s.reconcile();
      expect(os.pendingById, hasLength(ReminderLimits.maxPending));
      expect(
        os.pendingPayloads.where((p) => p!.kind == ReminderKind.replenish),
        hasLength(1),
      );
      expect(status.unscheduledCount, greaterThan(0));
      expect(pending(), desired());
      os.resetLog();
      await s.reconcile();
      expect(os.mutations, isEmpty);
      expectNoDuplicateKeys();
    });

    test('nothing that would fire within 60 seconds is scheduled', () async {
      // The clock jumps forward during the run: reminders now too soon are
      // skipped, never delivered late.
      os.onSchedule = (_) async => clock = DateTime.utc(2026, 12, 9, 8, 59, 30);
      await scheduler().reconcile();
      expect(os.fireAtById, isNotEmpty);
      for (final fireAt in os.fireAtById.values) {
        expect(fireAt.isAfter(clock.add(ReminderLimits.minimumLead)), isTrue);
      }
      // Netflix's 1-day reminder (9 Dec 09:00) is 30 seconds away: skipped.
      expect(
        os.fireAtById.values,
        isNot(contains(DateTime.utc(2026, 12, 9, 9))),
      );
    });

    test('a replaced notice never duplicates', () async {
      final s = scheduler();
      await s.reconcile();
      subs = [...subs, rsub(3, name: 'Disney', anchor: DateTime(2027, 1, 30))];
      await s.reconcile();
      await s.reconcile();
      expect(
        os.pendingPayloads.where((p) => p!.kind == ReminderKind.replenish),
        hasLength(1),
      );
      expectNoDuplicateKeys();
    });
  });

  group('failures', () {
    test('an unreadable pending list changes nothing', () async {
      os.seedRaw(7, 'garbage');
      os.failPending = true;
      final s = scheduler();
      final status = await s.reconcile();
      expect(status.state, ReminderScheduleState.updateFailed);
      expect(os.mutations, isEmpty);
      os.failPending = false;
      expect((await s.reconcile()).state, ReminderScheduleState.scheduled);
      expect(pending(), desired());
    });

    test('an unreadable permission changes nothing', () async {
      os.failPermission = true;
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.updateFailed);
      expect(os.mutations, isEmpty);
    });

    test('a failed initialization changes nothing', () async {
      os.initializeResult = false;
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.updateFailed);
      expect(os.mutations, isEmpty);
    });

    test(
      'a schedule failing midway: the rest continue, the next run completes',
      () async {
        final plan = expected();
        final failing = plan.reminders[1].notificationId;
        os.failScheduleIds.add(failing);
        final s = scheduler();
        final status = await s.reconcile();
        expect(status.state, ReminderScheduleState.partial);
        expect(status.failureCount, 1);
        expect(os.pendingById, hasLength(plan.reminders.length - 1));
        os.failScheduleIds.clear();
        os.resetLog();
        expect((await s.reconcile()).state, ReminderScheduleState.scheduled);
        expect(os.mutations, ['schedule:$failing']);
        expect(pending(), desired());
      },
    );

    test('a failed cancel never leaves a duplicate key', () async {
      final r = expected().reminders.first;
      // The same reminder held under another id (for example after an id
      // reassignment), and the OS refuses to cancel it.
      os.seedRaw(999, r.payload.encode());
      os.failCancelIds.add(999);
      final s = scheduler();
      final status = await s.reconcile();
      expect(status.state, ReminderScheduleState.partial);
      expect(os.pendingById.containsKey(r.notificationId), isFalse);
      expectNoDuplicateKeys();
      os.failCancelIds.clear();
      await s.reconcile();
      expect(pending(), desired());
    });

    test('failed cancels never push the list above the cap', () async {
      for (var id = 1; id <= ReminderLimits.maxPending; id++) {
        os.seedRaw(
          100000 + id,
          ReminderPayload(
            scope: otherScope,
            subscriptionId: uid(id),
            kind: ReminderKind.renewal,
            date: DateTime(2026, 12, 20),
            offset: 1,
            fingerprintVersion: 1,
            fingerprint: '0123456789abcdef',
          ).encode(),
        );
      }
      os.failEveryCancel = true;
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.partial);
      expect(os.calls('schedule'), isEmpty);
      expect(os.pendingById, hasLength(ReminderLimits.maxPending));
    });

    test('unreadable, malformed and foreign requests are cancelled', () async {
      os.seedRaw(7, 'garbage');
      os.seedRaw(8, null);
      os.seedRaw(9, '{"app":"billfern","v":2}');
      final foreign = ReminderPayload(
        scope: otherScope,
        subscriptionId: uid(1),
        kind: ReminderKind.renewal,
        date: DateTime(2026, 12, 10),
        offset: 1,
        fingerprintVersion: 1,
        fingerprint: '0123456789abcdef',
      );
      os.seedRaw(10, foreign.encode());
      await scheduler().reconcile();
      for (final id in [7, 8, 9, 10]) {
        expect(os.calls('cancel'), contains('cancel:$id'));
      }
      expect(pending(), desired());
    });

    test('the verify step removes duplicate keys', () async {
      os.duplicateOffset = 1000000;
      final status = await scheduler().reconcile();
      expect(pending(), desired());
      expectNoDuplicateKeys();
      expect(status.pendingCount, expected().reminders.length);
    });

    test('the verify step enforces the cap (unknown requests first)', () async {
      subs = [
        for (var n = 1; n <= 40; n++)
          rsub(n, anchor: DateTime(2026, 12, 1 + n % 28)),
      ];
      settings = repository(() => subs);
      target = ReminderTarget(settings: settings, subscriptions: () => subs);
      var added = false;
      // Something else posts requests while the run is scheduling.
      os.onSchedule = (_) async {
        if (added) return;
        added = true;
        for (var id = 1; id <= 5; id++) {
          os.seedRaw(200000 + id, 'garbage');
        }
      };
      await scheduler().reconcile();
      expect(os.pendingById, hasLength(ReminderLimits.maxPending));
      for (var id = 200001; id <= 200005; id++) {
        expect(os.pendingById.containsKey(id), isFalse, reason: '#$id');
        expect(os.calls('cancel'), contains('cancel:$id'));
      }
      expect(pending(), desired());
    });
  });

  group('time zones', () {
    test('an unresolved zone defers: no changes', () async {
      os.seedRaw(7, 'garbage');
      zones.resolution = const ZoneDeferred(ZoneDeferralReason.unavailable);
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.zoneDeferred);
      expect(os.mutations, isEmpty);
      expect(os.pendingById.keys, [7]);
    });

    test('database rules are checked at now and every fire time', () async {
      await scheduler().reconcile();
      expect(zones.checkedInstants.first, clock);
      expect(zones.checkedInstants.skip(1).toList(), [
        for (final r in expected().reminders) r.fireAt,
      ]);
    });

    test('a database mismatch uses the verified platform rules', () async {
      zones.resolution = const ZoneResolved(utc, ZoneSource.database);
      zones.agrees = false;
      zones.fallback = ZoneResolved(
        newYork,
        ZoneSource.platform,
        fallbackReason: ZoneFallbackReason.databaseMismatch,
      );
      final status = await scheduler().reconcile();
      expect(status.zoneSource, ZoneSource.platform);
      expect(status.zoneFallbackReason, ZoneFallbackReason.databaseMismatch);
      expect(pending(), desired(zone: newYork));
      // 09:00 in New York (EST) is 14:00 UTC.
      expect(os.fireAtById.values.first.hour, 14);
      expect(settings.settings.preferences.lastZoneId, 'America/New_York');
    });

    test('a mismatch without verified platform rules defers', () async {
      zones.agrees = false;
      final status = await scheduler().reconcile();
      expect(status.state, ReminderScheduleState.zoneDeferred);
      expect(os.mutations, isEmpty);
    });

    test('a zone change recalculates everything', () async {
      final s = scheduler();
      final first = await s.reconcile();
      expect(first.zoneChanged, isFalse);
      expect(settings.settings.preferences.lastZoneId, 'Etc/UTC');
      final count = os.pendingById.length;
      zones.resolution = const ZoneResolved(tokyo, ZoneSource.database);
      os.resetLog();
      final status = await s.reconcile();
      expect(status.zoneChanged, isTrue);
      expect(os.calls('schedule'), hasLength(count));
      expect(pending(), desired(zone: tokyo));
      expect(settings.settings.preferences.lastZoneId, 'Asia/Tokyo');
      // 09:00 in Tokyo is 00:00 UTC.
      expect(os.fireAtById.values.every((t) => t.hour == 0), isTrue);
    });

    test(
      'daylight saving: each fire time uses its own date\'s offset',
      () async {
        clock = DateTime.utc(2027, 3, 1, 9);
        subs = [
          rsub(
            1,
            name: 'Weekly',
            cycle: BillingCycle.weekly,
            anchor: DateTime(2027, 3, 3),
          ),
        ];
        settings = repository(() => subs, preferences: prefs(offsets: [1]));
        target = ReminderTarget(settings: settings, subscriptions: () => subs);
        zones.resolution = ZoneResolved(oslo, ZoneSource.database);
        await scheduler().reconcile();
        // 09:00 in Oslo: 08:00 UTC in winter (CET), 07:00 UTC after the
        // switch on 28 March (CEST); never today's offset projected forward.
        expect(os.fireAtById.values, contains(DateTime.utc(2027, 3, 23, 8)));
        expect(os.fireAtById.values, contains(DateTime.utc(2027, 3, 30, 7)));
        expect(pending(), desired(zone: oslo));
      },
    );
  });

  group('identity', () {
    late List<Subscription> otherSubs;
    late InMemoryNotificationPreferencesRepository otherSettings;

    setUp(() {
      otherSubs = [rsub(5, name: 'Hulu', anchor: DateTime(2026, 12, 5))];
      otherSettings = repository(
        () => otherSubs,
        preferences: prefs(scopeId: otherScope),
      );
    });

    void switchToOther() => target = ReminderTarget(
      settings: otherSettings,
      subscriptions: () => otherSubs,
    );

    test(
      'a switch clears pending and delivered before the store changes',
      () async {
        final s = scheduler();
        await s.reconcile();
        os.deliver(os.pendingById.keys.first);
        expect(os.deliveredById, isNotEmpty);
        os.resetLog();
        final before = s.generation;
        await s.changeIdentity(() async {
          os.log.add('switch');
          switchToOther();
        });
        expect(s.generation, before + 1);
        expect(os.log.indexOf('discardTaps'), 0);
        expect(os.log.indexOf('cancelAll'), lessThan(os.log.indexOf('switch')));
        expect(os.pendingById, isEmpty);
        expect(os.deliveredById, isEmpty);
        expect(s.isolationPending, isFalse);
        expect(device.isPending, isFalse);
        await s.reconcile();
        expect(os.pendingPayloads.every((p) => p!.scope == otherScope), isTrue);
        expect(os.pendingPayloads, isNotEmpty);
      },
    );

    test('an in-flight reconcile stops at the next check', () async {
      final s = scheduler();
      var scheduledForOld = 0;
      Future<void>? change;
      os.onSchedule = (reminder) async {
        if (reminder.payload.scope == scope) scheduledForOld++;
        change ??= s.changeIdentity(() async => switchToOther());
      };
      await s.reconcile();
      await change;
      expect(scheduledForOld, 1, reason: 'stops after the switch began');
      os.onSchedule = null;
      await s.reconcile();
      expect(os.pendingPayloads.any((p) => p!.scope == scope), isFalse);
      expect(os.pendingPayloads, isNotEmpty);
    });

    test(
      'a switch during the pending read schedules nothing for the old identity',
      () async {
        final s = scheduler();
        Future<void>? change;
        os.onPending = () async {
          change ??= s.changeIdentity(() async => switchToOther());
        };
        await s.reconcile();
        await change;
        expect(os.calls('schedule'), isEmpty);
        os.onPending = null;
        await s.reconcile();
        expect(os.pendingPayloads.every((p) => p!.scope == otherScope), isTrue);
      },
    );

    test(
      'cancelAll failing alone: leftovers are cancelled one by one',
      () async {
        final s = scheduler();
        await s.reconcile();
        os.failCancelAll = true;
        await s.changeIdentity(() async => switchToOther());
        expect(os.pendingById, isEmpty);
        expect(s.isolationPending, isFalse);
      },
    );

    test(
      'cancelAll keeping everything: leftovers are cancelled one by one',
      () async {
        final s = scheduler();
        await s.reconcile();
        os.cancelAllKeepsEverything = true;
        await s.changeIdentity(() async => switchToOther());
        expect(os.pendingById, isEmpty);
        expect(s.isolationPending, isFalse);
      },
    );

    test(
      'unverifiable cleanup: the switch completes, scheduling waits',
      () async {
        final s = scheduler();
        await s.reconcile();
        final oldIds = os.pendingById.keys.toSet();
        os.resetLog();
        os
          ..failCancelAll = true
          ..failEveryCancel = true;
        var switched = false;
        await s.changeIdentity(() async {
          switched = true;
          switchToOther();
        });
        expect(switched, isTrue, reason: 'never blocks the account operation');
        expect(s.isolationPending, isTrue);
        expect(device.isPending, isTrue, reason: 'persisted');
        var status = await s.reconcile();
        expect(status.state, ReminderScheduleState.isolationPending);
        expect(os.calls('schedule'), isEmpty);
        expect(os.pendingById.keys.toSet(), oldIds);
        // Later triggers retry; once cleanup is verified the new identity is
        // scheduled.
        os
          ..failCancelAll = false
          ..failEveryCancel = false;
        status = await s.reconcile();
        expect(status.state, ReminderScheduleState.scheduled);
        expect(s.isolationPending, isFalse);
        expect(device.isPending, isFalse);
        expect(os.pendingPayloads.every((p) => p!.scope == otherScope), isTrue);
      },
    );

    test('an unreadable list during cleanup keeps isolation pending', () async {
      final s = scheduler();
      await s.reconcile();
      os.failPending = true;
      await s.changeIdentity(() async => switchToOther());
      expect(s.isolationPending, isTrue);
      os.failPending = false;
      await s.reconcile();
      expect(s.isolationPending, isFalse);
    });

    test('isolation survives a restart and is restored first', () async {
      // The previous run was killed before cleanup was verified.
      device = InMemoryNotificationDeviceState(isPending: true);
      os.seedRaw(
        77,
        ReminderPayload(
          scope: otherScope,
          subscriptionId: uid(9),
          kind: ReminderKind.renewal,
          date: DateTime(2026, 12, 20),
          offset: 1,
          fingerprintVersion: 1,
          fingerprint: '0123456789abcdef',
        ).encode(),
      );
      os.deliveredById[78] = null;
      final s = scheduler();
      expect(s.isolationPending, isTrue);
      await s.reconcile();
      final cancel77 = os.log.indexOf('cancel:77');
      expect(cancel77, isNonNegative);
      expect(
        cancel77,
        lessThan(os.log.indexWhere((e) => e.startsWith('schedule:'))),
      );
      expect(os.deliveredById, isEmpty);
      expect(device.isPending, isFalse);
      expect(pending(), desired());
    });

    test('errors from the store switch propagate after cleanup', () async {
      final s = scheduler();
      await s.reconcile();
      await expectLater(
        s.changeIdentity(() async => throw StateError('disk')),
        throwsStateError,
      );
      expect(os.pendingById, isEmpty);
      expect(s.isChangingIdentity, isFalse);
    });

    test(
      'another scope\'s delivered notifications are removed; own kept',
      () async {
        final s = scheduler();
        await s.reconcile();
        final own = os.pendingById.keys.first;
        os.deliver(own);
        os.deliveredById[55] = ReminderPayload(
          scope: otherScope,
          subscriptionId: uid(9),
          kind: ReminderKind.renewal,
          date: DateTime(2026, 11, 20),
          offset: 1,
          fingerprintVersion: 1,
          fingerprint: '0123456789abcdef',
        ).encode();
        os.deliveredById[56] = 'garbage';
        await s.reconcile();
        expect(os.deliveredById.keys, [own]);
      },
    );

    test('erase: a new scope replaces every old-scope request', () async {
      final s = scheduler();
      await s.reconcile();
      // The erased file comes back with default preferences turned on
      // again, without a scope: a new one is generated.
      final fresh = repository(
        () => subs,
        preferences: NotificationPreferences(enabled: true),
      );
      await s.changeIdentity(
        () async =>
            target = ReminderTarget(settings: fresh, subscriptions: () => subs),
      );
      await s.reconcile();
      final scopeId = fresh.settings.preferences.scopeId;
      expect(scopeId, isNot(scope));
      expect(os.pendingPayloads.every((p) => p!.scope == scopeId), isTrue);
    });

    test('pending taps are dropped on a switch', () async {
      final s = scheduler();
      os.tap(1, expected().reminders.first.payload.encode());
      expect(os.tapBuffer.bufferedCount, 1);
      await s.changeIdentity(() async => switchToOther());
      expect(os.tapBuffer.bufferedCount, 0);
    });
  });

  group('serialization', () {
    test('operations never overlap', () async {
      final s = scheduler();
      await Future.wait([
        s.reconcile(),
        s.reconcile(),
        s.requestPermission(),
        s.changeIdentity(() async {}),
        s.reconcile(),
      ]);
      expect(os.maxInFlight, 1);
      expect(pending(), desired());
      expectNoDuplicateKeys();
    });

    test('work queued before a switch is dropped', () async {
      final s = scheduler();
      final first = s.reconcile();
      final change = s.changeIdentity(() async => target = null);
      await first;
      await change;
      expect(os.calls('schedule'), isEmpty);
      expect((await s.reconcile()).state, ReminderScheduleState.idle);
    });
  });
}
