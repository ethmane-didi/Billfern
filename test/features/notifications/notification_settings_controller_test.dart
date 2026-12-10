import 'dart:async';

import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/notifications/application/reminder_schedule_status.dart';
import 'package:billfern/features/notifications/data/notification_device_state.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/data/notification_preferences_repository.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_settings_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/reminder_scheduling_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';
import 'fake_notification_gateway.dart';
import 'notification_fixtures.dart' show rsub, uid, utc;

/// A settings repository whose writes can be made to fail.
class FailingSettings implements NotificationPreferencesRepository {
  FailingSettings(this.inner);

  final NotificationPreferencesRepository inner;
  bool failSaves = false;
  int saves = 0;

  @override
  NotificationSettings get settings => inner.settings;

  @override
  Future<NotificationPreferences> savePreferences(
    NotificationPreferences preferences,
  ) async {
    saves++;
    if (failSaves) throw StateError('disk full');
    return inner.savePreferences(preferences);
  }

  @override
  Future<NotificationPreferences> ensureScope() => inner.ensureScope();

  @override
  Future<void> setOverride(ReminderOverride override) =>
      inner.setOverride(override);

  @override
  Future<int> importLegacy() => inner.importLegacy();

  @override
  Future<int> removeStaleOverrides() => inner.removeStaleOverrides();

  @override
  Future<void> recordZone(String zoneId) => inner.recordZone(zoneId);
}

class _Harness {
  _Harness(this.container, this.os, this.timers, this.guest, this.settings);

  final ProviderContainer container;
  final FakeNotificationGateway os;
  final FakeTimers timers;
  final LocalStore guest;
  final FailingSettings settings;

  NotificationSettingsController get controller =>
      container.read(notificationSettingsProvider.notifier);

  NotificationPreferences get preferences =>
      container.read(notificationSettingsProvider);

  NotificationPreferences get stored => container
      .read(activeLocalStoreProvider)!
      .notificationSettings
      .settings
      .preferences;

  ReminderScheduleStatus get status =>
      container.read(reminderSchedulingProvider);

  List<FakeTimer> get debounces => [
    for (final t in timers.active)
      if (t.duration == const Duration(milliseconds: 500)) t,
  ];

  Future<void> fireDebounce() async {
    for (final timer in debounces) {
      timer.fire();
    }
    await settle();
  }
}

Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

Future<_Harness> _harness({
  NotificationPermission permission = NotificationPermission.granted,
  bool supported = true,
}) async {
  final os = FakeNotificationGateway(
    now: () => fixedNow,
    isSupported: supported,
  )..permissionValue = permission;
  final opener = memoryOpener(clock: () => fixedNow);
  final opened = await opener.open(LocalIdentity.guest);
  await opened.subscriptions.save(
    rsub(
      1,
      name: 'Netflix',
      anchor: DateTime(2026, 12, 10),
      reminder: ReminderPreference.threeDaysBefore,
    ),
  );
  for (var n = 2; n <= 8; n++) {
    await opened.subscriptions.save(
      rsub(n, name: 'Service $n', anchor: DateTime(2026, 12, n)),
    );
  }
  final settings = FailingSettings(opened.notificationSettings);
  final guest = LocalStore(
    identity: opened.identity,
    database: opened.database,
    subscriptions: opened.subscriptions,
    insightState: opened.insightState,
    notificationSettings: settings,
    membership: opened.membership,
    profile: opened.profile,
    sync: opened.sync,
  );
  final timers = FakeTimers();
  final container = ProviderContainer(
    overrides: [
      ...baseTestOverrides,
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      notificationGatewayProvider.overrideWithValue(os),
      timeZoneResolverProvider.overrideWithValue(
        FakeTimeZoneResolver(const ZoneResolved(utc, ZoneSource.database)),
      ),
      reminderTimerFactoryProvider.overrideWithValue(timers.call),
      isolationFlagProvider.overrideWithValue(
        InMemoryNotificationDeviceState(),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(reminderSchedulingProvider);
  container.listen(notificationSettingsProvider, (_, _) {});
  await settle();
  os.resetLog();
  return _Harness(container, os, timers, guest, settings);
}

/// Reads the (auto-disposed) permission provider while listening to it.
Future<NotificationPermission> _permission(ProviderContainer c) {
  final sub = c.listen(notificationPermissionProvider, (_, _) {});
  return c.read(notificationPermissionProvider.future).whenComplete(sub.close);
}

Future<void> _signIn(ProviderContainer c) async {
  final auth = c.read(authControllerProvider.notifier);
  await auth.requestCode('alex@example.test', createAccount: false);
  await auth.verifyCode('alex@example.test', '123456');
  await settle();
}

void main() {
  group('defaults and persistence', () {
    test('a new identity starts with the approved defaults, off', () async {
      final h = await _harness();
      expect(h.preferences.enabled, isFalse);
      expect(h.preferences.offsetsDays, [1, 3]);
      expect(h.preferences.reminderMinuteOfDay, 9 * 60);
      expect(h.preferences.annualExtra, isTrue);
      expect(h.preferences.renewalDay, isFalse);
      expect(h.preferences.hideDetails, isFalse);
      expect(h.status.state, ReminderScheduleState.off);
      expect(h.os.requestPermissionCalls, 0);
    });

    test('changes are stored in the identity file and reconcile', () async {
      final h = await _harness();
      final result = await h.controller.update(
        (p) => p.copyWith(offsetsDays: [7], reminderMinuteOfDay: 18 * 60),
      );
      expect(result, ReminderSaveResult.saved);
      expect(h.preferences.offsetsDays, [7]);
      expect(h.stored.offsetsDays, [7]);
      expect(h.stored.reminderMinuteOfDay, 18 * 60);
      // A debounced reconcile was requested.
      expect(h.debounces, hasLength(1));
      await pumpEventQueue();
      expect(h.container.read(reminderUpdatingProvider), isTrue);
      await h.fireDebounce();
      expect(h.container.read(reminderUpdatingProvider), isFalse);
    });

    test('settings survive a restart (a fresh controller)', () async {
      final h = await _harness();
      await h.controller.update((p) => p.copyWith(hideDetails: true));
      h.container.invalidate(notificationSettingsProvider);
      expect(h.preferences.hideDetails, isTrue);
      final reopened = await SembastNotificationPreferencesRepository.open(
        h.guest.database,
        h.guest.subscriptions,
      );
      expect(reopened.settings.preferences.hideDetails, isTrue);
    });

    test('rapid edits compose instead of overwriting each other', () async {
      final h = await _harness();
      await Future.wait([
        h.controller.update(
          (p) => p.copyWith(offsetsDays: [...p.offsetsDays, 7]),
        ),
        h.controller.update(
          (p) => p.copyWith(offsetsDays: [...p.offsetsDays, 14]),
        ),
        h.controller.update((p) => p.copyWith(renewalDay: true)),
      ]);
      expect(h.stored.offsetsDays, [1, 3, 7, 14]);
      expect(h.stored.renewalDay, isTrue);
      expect(h.preferences, h.stored);
    });

    test("a reconcile's own writes (scope, zone) are kept", () async {
      final h = await _harness();
      await h.controller.turnOn();
      await h.fireDebounce();
      final scope = h.stored.scopeId;
      expect(scope, isNotNull);
      expect(h.stored.lastZoneId, 'Etc/UTC');
      await h.controller.update((p) => p.copyWith(annualExtra: false));
      expect(h.stored.scopeId, scope);
      expect(h.stored.lastZoneId, 'Etc/UTC');
      expect(h.stored.annualExtra, isFalse);
    });

    test('an unchanged value writes nothing', () async {
      final h = await _harness();
      await h.controller.update((p) => p.copyWith(renewalDay: false));
      expect(h.settings.saves, 0);
    });

    test('an empty selection is allowed and stored', () async {
      final h = await _harness();
      await h.controller.turnOn();
      await h.controller.update((p) => p.copyWith(offsetsDays: const []));
      await h.fireDebounce();
      expect(h.stored.offsetsDays, isEmpty);
      expect(h.stored.enabled, isTrue);
      expect(h.status.state, ReminderScheduleState.scheduled);
      // Subscriptions with an imported choice of their own keep it (here
      // every one); only those using the default would get none.
      expect(h.status.upcomingTotal, greaterThan(0));
    });

    test('a failed write changes nothing and reports it', () async {
      final h = await _harness();
      h.settings.failSaves = true;
      final result = await h.controller.update(
        (p) => p.copyWith(hideDetails: true),
      );
      expect(result, ReminderSaveResult.failed);
      expect(h.preferences.hideDetails, isFalse);
      expect(h.stored.hideDetails, isFalse);
      expect(h.debounces, isEmpty);
      // Recoverable: the next attempt succeeds.
      h.settings.failSaves = false;
      expect(
        await h.controller.update((p) => p.copyWith(hideDetails: true)),
        ReminderSaveResult.saved,
      );
    });

    test('a failed turn-on leaves reminders off', () async {
      final h = await _harness();
      h.settings.failSaves = true;
      expect(await h.controller.turnOn(), ReminderEnableResult.failed);
      expect(h.preferences.enabled, isFalse);
    });

    test(
      'legacy per-subscription choices are kept, never written back',
      () async {
        final h = await _harness();
        await h.controller.turnOn();
        await h.fireDebounce();
        final overrides = h.guest.notificationSettings.settings.overrides;
        expect(
          overrides[uid(1)],
          ReminderOverride.custom(
            uid(1),
            offsetsDays: [3],
            origin: ReminderOverrideOrigin.legacy,
          ),
        );
        await h.controller.update((p) => p.copyWith(offsetsDays: [7]));
        await h.fireDebounce();
        expect(
          h.guest.notificationSettings.settings.overrides[uid(1)],
          overrides[uid(1)],
        );
        // The synced field is untouched.
        expect(
          h.guest.subscriptions
              .fetchAll()
              .firstWhere((s) => s.id == uid(1))
              .reminder,
          ReminderPreference.threeDaysBefore,
        );
      },
    );
  });

  group('permission', () {
    test('turning on with permission granted enables directly', () async {
      final h = await _harness();
      expect(await h.controller.turnOn(), ReminderEnableResult.enabled);
      expect(h.stored.enabled, isTrue);
      expect(h.os.requestPermissionCalls, 0);
      await h.fireDebounce();
      expect(h.status.state, ReminderScheduleState.scheduled);
      expect(h.status.upcoming, hasLength(UpcomingReminder.listLimit));
      expect(h.status.upcomingTotal, greaterThan(5));
      expect(h.status.upcoming.first.title, contains('renews'));
    });

    test(
      'never asked: nothing is requested until the user continues',
      () async {
        final h = await _harness(
          permission: NotificationPermission.notDetermined,
        );
        expect(
          await h.controller.turnOn(),
          ReminderEnableResult.needsPermission,
        );
        expect(h.os.requestPermissionCalls, 0);
        expect(h.stored.enabled, isFalse);

        h.os.requestResult = NotificationPermission.granted;
        expect(
          await h.controller.requestPermissionAndEnable(),
          ReminderEnableResult.enabled,
        );
        expect(h.os.requestPermissionCalls, 1);
        expect(h.stored.enabled, isTrue);
      },
    );

    test('a refusal keeps reminders off', () async {
      final h = await _harness(
        permission: NotificationPermission.notDetermined,
      );
      h.os.requestResult = NotificationPermission.denied;
      expect(
        await h.controller.requestPermissionAndEnable(),
        ReminderEnableResult.denied,
      );
      expect(h.stored.enabled, isFalse);
      expect(await _permission(h.container), NotificationPermission.denied);
    });

    test('already refused: no prompt, reminders stay off', () async {
      final h = await _harness(permission: NotificationPermission.denied);
      expect(await h.controller.turnOn(), ReminderEnableResult.denied);
      expect(h.os.requestPermissionCalls, 0);
      expect(h.stored.enabled, isFalse);
    });

    test(
      'a later revocation keeps the preference; status is blocked',
      () async {
        final h = await _harness();
        await h.controller.turnOn();
        await h.fireDebounce();
        h.os.permissionValue = NotificationPermission.denied;
        h.container.read(reminderSchedulingProvider.notifier).onResume();
        await h.fireDebounce();
        expect(h.stored.enabled, isTrue);
        expect(h.status.state, ReminderScheduleState.blocked);
        expect(h.os.pendingById, isEmpty);
      },
    );

    test('a second turn-on during the first never prompts twice', () async {
      final h = await _harness(
        permission: NotificationPermission.notDetermined,
      );
      final first = h.controller.requestPermissionAndEnable();
      final second = h.controller.requestPermissionAndEnable();
      expect(await second, ReminderEnableResult.stale);
      expect(await first, ReminderEnableResult.enabled);
      expect(h.os.requestPermissionCalls, 1);
    });

    test('unsupported platforms never prompt', () async {
      final h = await _harness(supported: false);
      expect(await h.controller.turnOn(), ReminderEnableResult.unsupported);
      expect(h.os.requestPermissionCalls, 0);
      expect(h.stored.enabled, isFalse);
      expect(
        await _permission(h.container),
        NotificationPermission.unsupported,
      );
    });

    test('reading the status never prompts', () async {
      final h = await _harness(
        permission: NotificationPermission.notDetermined,
      );
      expect(
        await _permission(h.container),
        NotificationPermission.notDetermined,
      );
      expect(h.os.requestPermissionCalls, 0);
    });

    test('an unreadable status is an error, not a state', () async {
      final h = await _harness();
      h.os.failPermission = true;
      h.container.invalidate(notificationPermissionProvider);
      await expectLater(
        _permission(h.container),
        throwsA(isA<NotificationGatewayException>()),
      );
      expect(await h.controller.turnOn(), ReminderEnableResult.failed);
    });
  });

  group('identity', () {
    test('a write that outlives a sign-in lands nowhere', () async {
      final h = await _harness();
      final scheduler = h.container.read(notificationSchedulerProvider);
      await h.controller.turnOn();
      // Hold the queue with a reconcile, queue an edit behind it, then
      // switch identity before either finishes.
      final gate = Completer<void>();
      h.os.onPending = () => gate.future;
      h.debounces.single.fire();
      await settle();
      final edit = h.controller.update((p) => p.copyWith(hideDetails: true));
      final before = scheduler.generation;
      final signIn = _signIn(h.container);
      for (var i = 0; i < 50 && scheduler.generation == before; i++) {
        await pumpEventQueue();
      }
      expect(scheduler.generation, greaterThan(before));
      h.os.onPending = null;
      gate.complete();
      expect(await edit, ReminderSaveResult.stale);
      await signIn;
      await settle();
      expect(
        h.container.read(activeLocalStoreProvider)!.identity.isGuest,
        isFalse,
      );
      expect(
        h.guest.notificationSettings.settings.preferences.hideDetails,
        isFalse,
      );
      expect(h.stored.hideDetails, isFalse, reason: 'the account');
      expect(h.preferences.hideDetails, isFalse);
      expect(h.preferences.enabled, isFalse);
    });

    test('the screen follows the active identity', () async {
      final h = await _harness();
      await h.controller.turnOn();
      await _signIn(h.container);
      expect(h.preferences.enabled, isFalse, reason: 'the account starts off');
      await h.controller.update((p) => p.copyWith(offsetsDays: [30]));
      expect(h.stored.offsetsDays, [30]);
      expect(h.guest.notificationSettings.settings.preferences.offsetsDays, [
        1,
        3,
      ]);
      expect(h.guest.notificationSettings.settings.preferences.enabled, isTrue);
    });

    test(
      'sample mode edits the personal identity, never sample data',
      () async {
        final h = await _harness();
        await h.container.read(dataModeProvider.notifier).set(DataMode.sample);
        await h.controller.turnOn();
        await h.fireDebounce();
        expect(h.stored.enabled, isTrue);
        final payloads = h.os.pendingPayloads.whereType<Object>();
        expect(payloads, isNotEmpty);
        expect(
          h.os.pendingPayloads.every(
            (p) =>
                p == null ||
                p.kind == ReminderKind.replenish ||
                p.subscriptionId.startsWith('00000000-0000-4000-8000-'),
          ),
          isTrue,
        );
      },
    );
  });
}
