import 'dart:async';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/notifications/application/reminder_schedule_status.dart';
import 'package:billfern/features/notifications/data/notification_device_state.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/reminder_scheduling_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';
import 'fake_notification_gateway.dart';
import 'notification_fixtures.dart' show rsub, uid, utc;

const String alex = 'alex@example.test';

/// Logs store opens and destroys into the fake OS's call log, so tests can
/// check that notifications are cleared before a store changes.
class _LoggingOpener implements LocalStoreOpener {
  _LoggingOpener(this._inner, this._log);

  final LocalStoreOpener _inner;
  final void Function(String entry) _log;

  static String _name(LocalIdentity identity) =>
      identity.isGuest ? 'guest' : 'account';

  @override
  Future<LocalStore> open(LocalIdentity identity) {
    _log('open:${_name(identity)}');
    return _inner.open(identity);
  }

  @override
  Future<void> destroy(LocalIdentity identity) {
    _log('destroy:${_name(identity)}');
    return _inner.destroy(identity);
  }
}

class _Harness {
  _Harness({
    required this.container,
    required this.os,
    required this.timers,
    required this.zones,
    required this.device,
    required this.guestScope,
  });

  final ProviderContainer container;
  final FakeNotificationGateway os;
  final FakeTimers timers;
  final FakeTimeZoneResolver zones;
  final InMemoryNotificationDeviceState device;
  final String? guestScope;

  ReminderSchedulingController get controller =>
      container.read(reminderSchedulingProvider.notifier);

  ReminderScheduleStatus get status =>
      container.read(reminderSchedulingProvider);

  Set<String?> get pendingScopes => {
    for (final p in os.pendingPayloads) p?.scope,
  };

  Set<String> get pendingSubscriptions => {
    for (final p in os.pendingPayloads)
      if (p != null && p.kind != ReminderKind.replenish) p.subscriptionId,
  };

  List<FakeTimer> get debounceTimers => [
    for (final t in timers.active)
      if (t.duration == const Duration(milliseconds: 500)) t,
  ];

  List<FakeTimer> get midnightTimers => [
    for (final t in timers.active)
      if (t.duration != const Duration(milliseconds: 500)) t,
  ];

  /// Fires the pending debounce timer, then lets the run finish.
  Future<void> fireDebounce() async {
    for (final timer in debounceTimers) {
      timer.fire();
    }
    await settle();
  }
}

/// Lets queued reconciles finish (the fake OS yields on every call).
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

Future<_Harness> _harness({
  bool supported = true,
  bool enabled = true,
  List<Subscription>? guestSeed,
  InMemoryNotificationDeviceState? device,
  void Function(FakeNotificationGateway os)? configure,
  bool start = true,
  bool disposeAfterTest = true,
}) async {
  final os = FakeNotificationGateway(
    now: () => fixedNow,
    isSupported: supported,
  );
  final opener = _LoggingOpener(
    memoryOpener(clock: () => fixedNow),
    (entry) => os.log.add(entry),
  );
  final guest = await opener.open(LocalIdentity.guest);
  for (final sub
      in guestSeed ??
          [
            rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10)),
            rsub(2, name: 'Spotify', anchor: DateTime(2026, 12, 1)),
          ]) {
    await guest.subscriptions.save(sub);
  }
  String? guestScope;
  if (enabled) {
    final stored = await guest.notificationSettings.savePreferences(
      NotificationPreferences(enabled: true),
    );
    guestScope = stored.scopeId;
  }
  os.resetLog();
  configure?.call(os);
  final timers = FakeTimers();
  final zones = FakeTimeZoneResolver(
    const ZoneResolved(utc, ZoneSource.database),
  );
  final state = device ?? InMemoryNotificationDeviceState();
  final container = ProviderContainer(
    overrides: [
      ...baseTestOverrides,
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      notificationGatewayProvider.overrideWithValue(os),
      timeZoneResolverProvider.overrideWithValue(zones),
      reminderTimerFactoryProvider.overrideWithValue(timers.call),
      isolationFlagProvider.overrideWithValue(state),
    ],
  );
  if (disposeAfterTest) addTearDown(container.dispose);
  final h = _Harness(
    container: container,
    os: os,
    timers: timers,
    zones: zones,
    device: state,
    guestScope: guestScope,
  );
  if (start) {
    container.read(reminderSchedulingProvider);
    await settle();
  }
  return h;
}

Future<void> signIn(ProviderContainer c) async {
  final auth = c.read(authControllerProvider.notifier);
  await auth.requestCode(alex, createAccount: false);
  await auth.verifyCode(alex, '123456');
}

void main() {
  group('triggers', () {
    test('start-up reconciles the personal reminders once', () async {
      final h = await _harness();
      expect(h.status.state, ReminderScheduleState.scheduled);
      expect(h.os.pendingById, isNotEmpty);
      expect(h.pendingSubscriptions, {uid(1), uid(2)});
      expect(h.pendingScopes, {h.guestScope});
      expect(h.zones.resolveCalls, 1);
    });

    test('unsupported platforms: no calls, no timers', () async {
      final h = await _harness(supported: false);
      expect(h.status.state, ReminderScheduleState.unsupported);
      await h.container
          .read(subscriptionsProvider.notifier)
          .add(rsub(3, anchor: DateTime(2026, 12, 5)));
      h.controller.onResume();
      await settle();
      expect(h.timers.created, isEmpty);
      expect(h.os.log, isEmpty);
    });

    test('subscription changes are debounced into one timer', () async {
      final h = await _harness();
      final notifier = h.container.read(subscriptionsProvider.notifier);
      await notifier.add(rsub(3, name: 'Hulu', anchor: DateTime(2026, 12, 5)));
      await notifier.add(rsub(4, name: 'Max', anchor: DateTime(2026, 12, 6)));
      expect(h.debounceTimers, hasLength(1));
      expect(h.pendingSubscriptions, isNot(contains(uid(3))));
      await h.fireDebounce();
      expect(h.pendingSubscriptions, containsAll([uid(3), uid(4)]));
    });

    test('a trigger during a run causes exactly one more run', () async {
      final gate = Completer<void>();
      final h = await _harness(
        start: false,
        configure: (os) => os.onPending = () => gate.future,
      );
      h.container.read(reminderSchedulingProvider);
      await settle();
      expect(h.zones.resolveCalls, 1);
      // Two triggers while the first run waits on the OS.
      h.controller.request();
      h.debounceTimers.single.fire();
      h.controller.request();
      h.debounceTimers.single.fire();
      h.os.onPending = null;
      gate.complete();
      await settle();
      expect(h.zones.resolveCalls, 2);
      expect(h.os.maxInFlight, 1);
    });

    test(
      'resume and preference changes reconcile after the debounce',
      () async {
        final h = await _harness();
        h.controller.onResume();
        h.controller.onResume();
        expect(h.debounceTimers, hasLength(1));
        await h.controller.savePreferences(
          NotificationPreferences(enabled: true, hideDetails: true),
        );
        expect(h.debounceTimers, hasLength(1));
        await h.fireDebounce();
        expect(
          h.os.pendingById.values.every((p) => !p.title!.contains('Netflix')),
          isTrue,
        );
      },
    );

    test('the midnight timer: one at a time, while the app runs', () async {
      final h = await _harness();
      expect(h.midnightTimers, hasLength(1));
      // 24 Nov 09:00 local → next local midnight, plus a second.
      expect(
        h.midnightTimers.single.duration,
        const Duration(hours: 15, seconds: 1),
      );
      h.midnightTimers.single.fire();
      await settle();
      expect(h.zones.resolveCalls, 2);
      expect(h.midnightTimers, hasLength(1));
      h.controller.onResume();
      await h.fireDebounce();
      expect(h.midnightTimers, hasLength(1));
    });

    test('disposal cancels every timer', () async {
      final h = await _harness(disposeAfterTest: false);
      h.controller.request();
      expect(h.debounceTimers, hasLength(1));
      expect(h.midnightTimers, hasLength(1));
      h.container.dispose();
      expect(h.timers.active, isEmpty);
    });

    test('a sync pull is noticed, even while sample data is shown', () async {
      final h = await _harness();
      await h.container.read(dataModeProvider.notifier).set(DataMode.sample);
      // What applyRemote does: write the store, then reload.
      final store = h.container.read(activeLocalStoreProvider)!;
      await store.subscriptions.save(
        rsub(3, name: 'Hulu', anchor: DateTime(2026, 12, 5)),
      );
      h.container.read(subscriptionsProvider.notifier).reload();
      await h.fireDebounce();
      expect(h.pendingSubscriptions, contains(uid(3)));
    });
  });

  group('sample isolation', () {
    test(
      'sample subscriptions are never scheduled; personal ones stay',
      () async {
        final h = await _harness();
        final before = Map.of(h.os.pendingById);
        await h.container.read(dataModeProvider.notifier).set(DataMode.sample);
        final shown = h.container.read(subscriptionsProvider);
        expect(shown, isNotEmpty);
        h.os.resetLog();
        h.controller.request();
        await h.fireDebounce();
        expect(h.os.mutations, isEmpty);
        expect(h.os.pendingById, before);
        expect(h.pendingSubscriptions, {uid(1), uid(2)});
        for (final sample in shown) {
          expect(h.pendingSubscriptions, isNot(contains(sample.id)));
        }
      },
    );
  });

  group('identity lifecycle', () {
    test(
      'sign-in clears the guest first, immediately; sign-out restores it',
      () async {
        final h = await _harness();
        expect(h.pendingScopes, {h.guestScope});
        h.os.resetLog();
        await signIn(h.container);
        await settle();
        final log = h.os.log;
        expect(log.indexOf('cancelAll'), isNonNegative);
        expect(log.indexOf('cancelAll'), lessThan(log.indexOf('open:account')));
        // No timer was fired: invalidation and the account's run are immediate.
        expect(h.os.pendingById, isEmpty);
        expect(h.os.deliveredById, isEmpty);
        expect(h.status.state, ReminderScheduleState.off);

        await h.container.read(authControllerProvider.notifier).signOut();
        await settle();
        expect(h.pendingScopes, {h.guestScope});
        expect(h.pendingSubscriptions, {uid(1), uid(2)});
      },
    );

    test(
      'the previous account\'s delivered notifications are removed',
      () async {
        final h = await _harness();
        h.os.deliver(h.os.pendingById.keys.first);
        await signIn(h.container);
        await settle();
        expect(h.os.deliveredById, isEmpty);
      },
    );

    test(
      'account deletion clears notifications before the file is destroyed',
      () async {
        final h = await _harness();
        await signIn(h.container);
        await settle();
        await h.controller.savePreferences(
          NotificationPreferences(enabled: true),
        );
        await h.container
            .read(subscriptionsProvider.notifier)
            .add(rsub(7, name: 'Account sub', anchor: DateTime(2026, 12, 4)));
        await h.fireDebounce();
        final accountScopes = h.pendingScopes;
        expect(accountScopes, isNotEmpty);
        expect(accountScopes, isNot(contains(h.guestScope)));
        h.os.resetLog();
        await h.container.read(authControllerProvider.notifier).deleteAccount();
        await settle();
        final log = h.os.log;
        expect(
          log.indexOf('cancelAll'),
          lessThan(log.indexOf('destroy:account')),
        );
        expect(h.pendingScopes.intersection(accountScopes), isEmpty);
        expect(h.pendingScopes, {h.guestScope});
      },
    );

    test('erase: the old scope is cleared and never scheduled again', () async {
      final h = await _harness();
      h.os.resetLog();
      await h.container.read(authControllerProvider.notifier).eraseThisDevice();
      await settle();
      final log = h.os.log;
      expect(log.indexOf('cancelAll'), lessThan(log.indexOf('destroy:guest')));
      expect(h.pendingScopes, isNot(contains(h.guestScope)));
      expect(h.os.pendingById, isEmpty);
      expect(h.status.state, ReminderScheduleState.off);
    });

    test('a cleanup failure never blocks sign-out or sign-in', () async {
      final h = await _harness();
      final guestIds = h.os.pendingById.keys.toSet();
      h.os.resetLog();
      h.os
        ..failCancelAll = true
        ..failEveryCancel = true;
      await signIn(h.container);
      await settle();
      expect(
        h.container.read(activeLocalStoreProvider)!.identity.isGuest,
        isFalse,
      );
      expect(h.device.isPending, isTrue);
      expect(h.status.state, ReminderScheduleState.isolationPending);
      expect(h.os.pendingById.keys.toSet(), guestIds);
      expect(h.os.calls('schedule'), isEmpty);

      await h.container.read(authControllerProvider.notifier).signOut();
      await settle();
      expect(
        h.container.read(activeLocalStoreProvider)!.identity.isGuest,
        isTrue,
      );
      // Cleanup works again: the next trigger verifies it and schedules.
      h.os
        ..failCancelAll = false
        ..failEveryCancel = false;
      h.controller.onResume();
      await h.fireDebounce();
      expect(h.device.isPending, isFalse);
      expect(h.status.state, ReminderScheduleState.scheduled);
    });

    test(
      'a store switch that bypasses the hook is still invalidated',
      () async {
        final h = await _harness();
        h.os.resetLog();
        await h.container
            .read(activeLocalStoreProvider.notifier)
            .switchTo(
              LocalIdentity.account('0a000000-0000-4000-8000-00000000000a'),
            );
        await settle();
        expect(h.os.log, contains('cancelAll'));
        expect(h.pendingScopes, isNot(contains(h.guestScope)));
      },
    );
  });

  group('permission', () {
    test(
      'never requested automatically; only through the explicit call',
      () async {
        final h = await _harness();
        await h.container
            .read(subscriptionsProvider.notifier)
            .add(rsub(3, anchor: DateTime(2026, 12, 5)));
        h.controller.onResume();
        await h.fireDebounce();
        await signIn(h.container);
        await h.container.read(authControllerProvider.notifier).signOut();
        await settle();
        expect(h.os.requestPermissionCalls, 0);

        await h.controller.requestPermission();
        expect(h.os.requestPermissionCalls, 1);
        expect(h.debounceTimers, hasLength(1), reason: 'reconciles afterwards');
      },
    );

    test('the defaults are hermetic and device-level', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(notificationDeviceStateProvider),
        isA<StoredNotificationDeviceState>(),
      );
      expect(
        identical(
          container.read(permissionRequestHistoryProvider),
          container.read(isolationFlagProvider),
        ),
        isTrue,
      );
      expect(
        container.read(reminderSchedulingProvider).state,
        ReminderScheduleState.unsupported,
      );
    });
  });
}
