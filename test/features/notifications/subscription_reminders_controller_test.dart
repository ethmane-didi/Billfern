import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/notifications/data/notification_device_state.dart';
import 'package:billfern/features/notifications/data/notification_preferences_repository.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:billfern/features/notifications/domain/time_zone.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_settings_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/reminder_scheduling_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/subscription_reminder_providers.dart';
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

/// Override writes can be made to fail.
class _Settings implements NotificationPreferencesRepository {
  _Settings(this.inner);

  final NotificationPreferencesRepository inner;
  bool failOverrides = false;

  @override
  NotificationSettings get settings => inner.settings;

  @override
  Future<NotificationPreferences> savePreferences(NotificationPreferences p) =>
      inner.savePreferences(p);

  @override
  Future<NotificationPreferences> ensureScope() => inner.ensureScope();

  @override
  Future<void> setOverride(ReminderOverride override) async {
    if (failOverrides) throw StateError('disk full');
    await inner.setOverride(override);
  }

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
  final _Settings settings;

  SubscriptionRemindersController get controller =>
      container.read(subscriptionRemindersProvider.notifier);

  Map<String, ReminderOverride> get state =>
      container.read(subscriptionRemindersProvider);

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

  /// Subscription ids with a pending reminder.
  Set<String> get pendingSubscriptions => {
    for (final p in os.pendingPayloads)
      if (p != null && p.subscriptionId != ReminderPayload.noSubscription)
        p.subscriptionId,
  };
}

Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

Future<_Harness> _harness() async {
  final os = FakeNotificationGateway(now: () => fixedNow);
  final opener = memoryOpener(clock: () => fixedNow);
  final opened = await opener.open(LocalIdentity.guest);
  await opened.subscriptions.save(
    rsub(
      1,
      name: 'Netflix',
      anchor: DateTime(2026, 12, 10),
      reminder: ReminderPreference.oneWeekBefore,
    ),
  );
  await opened.subscriptions.save(
    rsub(2, name: 'Spotify', anchor: DateTime(2026, 12, 2)),
  );
  final settings = _Settings(opened.notificationSettings);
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
  container.listen(subscriptionRemindersProvider, (_, _) {});
  container.listen(notificationSettingsProvider, (_, _) {});
  await settle();
  // Reminders on (permission is granted in the fake OS).
  await container.read(notificationSettingsProvider.notifier).turnOn();
  await settle();
  final h = _Harness(container, os, timers, guest, settings);
  await h.fireDebounce();
  os.resetLog();
  return h;
}

void main() {
  test('legacy choices are imported by the reconcile and shown as such '
      '(never written back)', () async {
    final h = await _harness();
    final netflix = h.guest.subscriptions.fetchAll().firstWhere(
      (s) => s.id == uid(1),
    );
    final record = h.state[uid(1)];
    expect(record?.origin, ReminderOverrideOrigin.legacy);
    expect(record?.mode, ReminderOverrideMode.custom);
    expect(record?.offsetsDays, [7]);
    expect(h.controller.effective(netflix), record);
    expect(netflix.reminder, ReminderPreference.oneWeekBefore);
  });

  test('a choice is stored in the identity file, then reconciled', () async {
    final h = await _harness();
    expect(h.pendingSubscriptions, contains(uid(2)));
    final result = await h.controller.set(ReminderOverride.off(uid(2)));
    expect(result, ReminderSaveResult.saved);
    expect(h.state[uid(2)], ReminderOverride.off(uid(2)));
    expect(h.debounces, hasLength(1), reason: 'a reconcile was requested');
    await h.fireDebounce();
    expect(h.pendingSubscriptions, isNot(contains(uid(2))));

    final reopened = await SembastNotificationPreferencesRepository.open(
      h.guest.database,
      h.guest.subscriptions,
    );
    expect(reopened.settings.overrides[uid(2)], ReminderOverride.off(uid(2)));
    // The synced legacy field is untouched.
    expect(
      h.guest.subscriptions
          .fetchAll()
          .firstWhere((s) => s.id == uid(2))
          .reminder,
      ReminderPreference.oneDayBefore,
    );
  });

  test('Custom and back to Default', () async {
    final h = await _harness();
    await h.controller.set(
      ReminderOverride.custom(uid(1), offsetsDays: [1], renewalDay: true),
    );
    await h.fireDebounce();
    final offsets = {
      for (final p in h.os.pendingPayloads)
        if (p?.subscriptionId == uid(1)) p!.offset,
    };
    expect(offsets, {0, 1});
    await h.controller.set(ReminderOverride.inherit(uid(1)));
    await h.fireDebounce();
    expect(h.state[uid(1)], ReminderOverride.inherit(uid(1)));
    expect(
      {
        for (final p in h.os.pendingPayloads)
          if (p?.subscriptionId == uid(1)) p!.offset,
      },
      {1, 3},
    );
  });

  test('a failed write changes nothing and requests nothing', () async {
    final h = await _harness();
    final before = h.state[uid(2)];
    h.settings.failOverrides = true;
    expect(
      await h.controller.set(ReminderOverride.off(uid(2))),
      ReminderSaveResult.failed,
    );
    expect(h.state[uid(2)], before);
    expect(h.debounces, isEmpty);
  });

  test('unknown subscriptions (sample data, deleted) are refused', () async {
    final h = await _harness();
    expect(
      await h.controller.set(ReminderOverride.off('sub_demo_1')),
      ReminderSaveResult.stale,
    );
    expect(h.state.containsKey('sub_demo_1'), isFalse);
  });

  test('after signing in, a guest subscription is never written into the '
      'account', () async {
    final h = await _harness();
    final auth = h.container.read(authControllerProvider.notifier);
    await auth.requestCode('alex@example.test', createAccount: false);
    await auth.verifyCode('alex@example.test', '123456');
    await settle();
    final account = h.container.read(activeLocalStoreProvider)!;
    expect(account.identity, isNot(LocalIdentity.guest));
    expect(
      await h.controller.set(ReminderOverride.off(uid(2))),
      ReminderSaveResult.stale,
    );
    expect(account.notificationSettings.settings.overrides, isEmpty);
    expect(h.state, isEmpty);
  });

  test('without a local store, choices last for the session', () async {
    final container = ProviderContainer(
      overrides: [...baseTestOverrides, ...preferenceOverrides()],
    );
    addTearDown(container.dispose);
    await container
        .read(subscriptionsProvider.notifier)
        .add(rsub(5, anchor: DateTime(2026, 12, 5)));
    final controller = container.read(subscriptionRemindersProvider.notifier);
    expect(
      await controller.set(ReminderOverride.off(uid(5))),
      ReminderSaveResult.saved,
    );
    expect(
      container.read(subscriptionRemindersProvider)[uid(5)],
      ReminderOverride.off(uid(5)),
    );
    expect(
      await controller.set(ReminderOverride.off(uid(6))),
      ReminderSaveResult.stale,
    );
  });
}
