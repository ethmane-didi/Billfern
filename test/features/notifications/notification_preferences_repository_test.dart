import 'dart:io';
import 'dart:math';

import 'package:billfern/features/notifications/data/notification_preferences_repository.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_io.dart';

import '../../helpers/fake_cloud.dart';
import 'notification_fixtures.dart';

/// Specification section 16.4 and the approved refinement: preferences and
/// explicit per-subscription records persist in the identity's own file,
/// legacy import is idempotent, and the legacy synced field is only read.
void main() {
  const alexId = '0a000000-0000-4000-8000-00000000000a';

  final monthly = rsub(1, anchor: DateTime(2026, 12, 10));
  final none = rsub(
    2,
    anchor: DateTime(2026, 12, 11),
    reminder: ReminderPreference.none,
  );
  final week = rsub(
    3,
    anchor: DateTime(2026, 12, 12),
    reminder: ReminderPreference.oneWeekBefore,
  );

  Future<LocalStore> seeded(
    LocalStoreOpener opener, [
    LocalIdentity identity = LocalIdentity.guest,
    List<Subscription>? subs,
  ]) async {
    final store = await opener.open(identity);
    for (final sub in subs ?? [monthly, none, week]) {
      await store.subscriptions.save(sub);
    }
    return store;
  }

  test('a fresh identity starts with the defaults and no records', () async {
    final store = await memoryOpener().open(LocalIdentity.guest);
    final settings = store.notificationSettings.settings;
    expect(settings.preferences, NotificationPreferences.defaults);
    expect(settings.overrides, isEmpty);
    await store.close();
  });

  test(
    'preferences, scope and zone survive a restart (file database)',
    () async {
      final dir = await Directory.systemTemp.createTemp('billfern_reminders');
      addTearDown(() => dir.delete(recursive: true));
      final opener = SembastLocalStoreOpener(databaseFactoryIo, dir.path);

      var store = await opener.open(LocalIdentity.guest);
      final saved = await store.notificationSettings.savePreferences(
        NotificationPreferences(
          enabled: true,
          offsetsDays: const [7, 14],
          renewalDay: true,
          reminderMinuteOfDay: 20 * 60 + 15,
          annualExtra: false,
          hideDetails: true,
        ),
      );
      expect(ReminderScope.isValid(saved.scopeId!), isTrue);
      await store.notificationSettings.recordZone('Europe/Oslo');
      await store.close();

      store = await opener.open(LocalIdentity.guest);
      final p = store.notificationSettings.settings.preferences;
      expect(p.enabled, isTrue);
      expect(p.offsetsDays, [7, 14]);
      expect(p.renewalDay, isTrue);
      expect(p.reminderMinuteOfDay, 1215);
      expect(p.annualExtra, isFalse);
      expect(p.hideDetails, isTrue);
      expect(p.scopeId, saved.scopeId);
      expect(p.lastZoneId, 'Europe/Oslo');
      await store.close();
    },
  );

  test('the stored scope always wins and is generated once', () async {
    final opener = memoryOpener();
    final store = await opener.open(LocalIdentity.guest);
    final repo = store.notificationSettings;
    final first = await repo.ensureScope();
    expect(await repo.ensureScope(), first);
    final again = await repo.savePreferences(
      NotificationPreferences(enabled: true, scopeId: otherScope),
    );
    expect(again.scopeId, first.scopeId);
    await store.close();
  });

  group('legacy import (idempotent, never overriding a record)', () {
    test('imports each legacy choice once and records the import', () async {
      final opener = memoryOpener();
      var store = await seeded(opener);
      final repo = store.notificationSettings;
      expect(await repo.importLegacy(), 3);
      final o = repo.settings.overrides;
      expect(o[monthly.id]!.offsetsDays, [1]);
      expect(o[none.id]!.mode, ReminderOverrideMode.off);
      expect(o[week.id]!.offsetsDays, [7]);
      expect(
        o.values.every((r) => r.origin == ReminderOverrideOrigin.legacy),
        isTrue,
      );
      expect(repo.settings.preferences.legacySeedVersion, 1);
      expect(ReminderScope.isValid(repo.settings.preferences.scopeId!), isTrue);

      // Repeated imports, before and after a restart, change nothing.
      expect(await repo.importLegacy(), 0);
      await store.close();
      store = await opener.open(LocalIdentity.guest);
      expect(store.notificationSettings.settings.overrides, o);
      expect(await store.notificationSettings.importLegacy(), 0);
      await store.close();
    });

    test(
      'a later change to the legacy field never overrides the record',
      () async {
        final opener = memoryOpener();
        final store = await seeded(opener);
        final repo = store.notificationSettings;
        await repo.importLegacy();
        // For example, another device syncs "No reminder".
        await store.subscriptions.save(
          rsub(
            1,
            anchor: DateTime(2026, 12, 10),
            reminder: ReminderPreference.none,
          ),
        );
        expect(await repo.importLegacy(), 0);
        expect(repo.settings.overrides[monthly.id]!.offsetsDays, [1]);
        await store.close();
      },
    );

    test('new subscriptions are imported later; ended ones never', () async {
      final opener = memoryOpener();
      final store = await seeded(opener);
      final repo = store.notificationSettings;
      await repo.importLegacy();
      final added = rsub(
        4,
        anchor: DateTime(2026, 12, 20),
        reminder: ReminderPreference.threeDaysBefore,
      );
      final ended = rsub(
        5,
        anchor: DateTime(2026, 12, 20),
        endedOn: DateTime(2026, 11, 20),
      );
      await store.subscriptions.save(added);
      await store.subscriptions.save(ended);
      expect(await repo.importLegacy(), 1);
      expect(repo.settings.overrides[added.id]!.offsetsDays, [3]);
      expect(repo.settings.overrides.containsKey(ended.id), isFalse);
      await store.close();
    });

    test('the legacy synced field is never written back', () async {
      final opener = memoryOpener();
      final store = await seeded(opener);
      final before = store.subscriptions.fetchAll();
      final repo = store.notificationSettings;
      await repo.importLegacy();
      await repo.setOverride(ReminderOverride.inherit(none.id));
      await repo.setOverride(
        ReminderOverride.custom(week.id, offsetsDays: const [14]),
      );
      expect(store.subscriptions.fetchAll(), before);
      expect(store.subscriptions.fetchAll().map((s) => s.reminder), [
        ReminderPreference.oneDayBefore,
        ReminderPreference.none,
        ReminderPreference.oneWeekBefore,
      ]);
      await store.close();
    });
  });

  group('explicit Default, Custom and Off', () {
    test('Custom → Default and Off → Default persist across restarts and '
        'repeated imports', () async {
      final opener = memoryOpener();
      var store = await seeded(opener);
      await store.notificationSettings.importLegacy();
      // monthly: legacy Custom {1}; none: legacy Off.
      await store.notificationSettings.setOverride(
        ReminderOverride.inherit(monthly.id),
      );
      await store.notificationSettings.setOverride(
        ReminderOverride.inherit(none.id),
      );
      await store.close();

      store = await opener.open(LocalIdentity.guest);
      final repo = store.notificationSettings;
      expect(await repo.importLegacy(), 0);
      for (final id in [monthly.id, none.id]) {
        final record = repo.settings.overrides[id]!;
        expect(record.mode, ReminderOverrideMode.inherit);
        expect(record.origin, ReminderOverrideOrigin.user);
        expect(
          LegacyReminders.effective(
            store.subscriptions.fetchAll().firstWhere((s) => s.id == id),
            repo.settings.overrides,
          ).mode,
          ReminderOverrideMode.inherit,
        );
      }
      await store.close();
    });

    test('Default → Custom → Off round trip', () async {
      final opener = memoryOpener();
      var store = await seeded(opener);
      final repo = store.notificationSettings;
      await repo.setOverride(ReminderOverride.inherit(week.id));
      await repo.setOverride(
        ReminderOverride.custom(
          week.id,
          offsetsDays: const [3, 30],
          renewalDay: true,
        ),
      );
      await store.close();
      store = await opener.open(LocalIdentity.guest);
      expect(
        store.notificationSettings.settings.overrides[week.id],
        ReminderOverride.custom(
          week.id,
          offsetsDays: const [3, 30],
          renewalDay: true,
        ),
      );
      await store.notificationSettings.setOverride(
        ReminderOverride.off(week.id),
      );
      await store.close();
      store = await opener.open(LocalIdentity.guest);
      expect(
        store.notificationSettings.settings.overrides[week.id],
        ReminderOverride.off(week.id),
      );
      await store.close();
    });
  });

  test('housekeeping removes records of removed and ended subscriptions, '
      'never paused ones', () async {
    final opener = memoryOpener();
    final store = await seeded(opener);
    final repo = store.notificationSettings;
    await repo.importLegacy();
    await store.subscriptions.save(
      rsub(3, anchor: DateTime(2026, 12, 12), pausedOn: DateTime(2026, 11, 20)),
    );
    await store.subscriptions.delete(monthly.id);
    await store.subscriptions.save(
      rsub(2, anchor: DateTime(2026, 12, 11), endedOn: DateTime(2026, 11, 20)),
    );
    expect(await repo.removeStaleOverrides(), 2);
    expect(repo.settings.overrides.keys, [week.id]);
    await store.close();
    final reopened = await opener.open(LocalIdentity.guest);
    expect(reopened.notificationSettings.settings.overrides.keys, [week.id]);
    await reopened.close();
  });

  group('corrupt records are skipped and left in place', () {
    test('unreadable preferences load as the defaults', () async {
      final opener = memoryOpener();
      var store = await opener.open(LocalIdentity.guest);
      final raw = {'schema': 1, 'enabled': 'maybe'};
      await SembastNotificationPreferencesRepository.preferencesStore
          .record(SembastNotificationPreferencesRepository.preferencesKey)
          .put(store.database, raw);
      await store.close();

      store = await opener.open(LocalIdentity.guest);
      expect(
        store.notificationSettings.settings.preferences,
        NotificationPreferences.defaults,
      );
      expect(
        await SembastNotificationPreferencesRepository.preferencesStore
            .record(SembastNotificationPreferencesRepository.preferencesKey)
            .get(store.database),
        raw,
      );
      await store.close();
    });

    test('an unreadable record is neither imported over nor removed', () async {
      final opener = memoryOpener();
      var store = await seeded(opener);
      final raw = {'schema': 1, 'subscriptionId': monthly.id, 'mode': '??'};
      final orphan = {'schema': 1, 'mode': 'off'};
      final overrides = SembastNotificationPreferencesRepository.overrideStore;
      await overrides.record(monthly.id).put(store.database, raw);
      await overrides.record('gone').put(store.database, orphan);
      await store.close();

      store = await opener.open(LocalIdentity.guest);
      final repo = store.notificationSettings;
      expect(repo.settings.overrides.containsKey(monthly.id), isFalse);
      expect(await repo.importLegacy(), 2, reason: 'none and week only');
      expect(await repo.removeStaleOverrides(), 0);
      expect(await overrides.record(monthly.id).get(store.database), raw);
      expect(await overrides.record('gone').get(store.database), orphan);
      // An explicit user choice replaces it.
      await repo.setOverride(ReminderOverride.inherit(monthly.id));
      expect(
        repo.settings.overrides[monthly.id]!.mode,
        ReminderOverrideMode.inherit,
      );
      await store.close();
    });
  });

  group('identity isolation', () {
    test('each identity has its own scope and records', () async {
      final opener = memoryOpener();
      final guest = await seeded(opener);
      await guest.notificationSettings.importLegacy();
      await guest.notificationSettings.setOverride(
        ReminderOverride.off(week.id),
      );
      final guestScope =
          guest.notificationSettings.settings.preferences.scopeId;
      await guest.close();

      final alex = await opener.open(LocalIdentity.account(alexId));
      final repo = alex.notificationSettings;
      expect(repo.settings.overrides, isEmpty);
      expect(repo.settings.preferences, NotificationPreferences.defaults);
      final alexScope = (await repo.ensureScope()).scopeId;
      expect(alexScope, isNot(guestScope));
      // Alex's import sees only Alex's subscriptions (none).
      expect(await repo.importLegacy(), 0);
      await alex.close();

      final guestAgain = await opener.open(LocalIdentity.guest);
      expect(
        guestAgain.notificationSettings.settings.preferences.scopeId,
        guestScope,
      );
      expect(
        guestAgain.notificationSettings.settings.overrides[week.id]!.mode,
        ReminderOverrideMode.off,
      );
      await guestAgain.close();
    });

    test(
      'erasing the identity removes everything; the next scope is new',
      () async {
        final opener = memoryOpener();
        var store = await seeded(opener);
        await store.notificationSettings.importLegacy();
        final oldScope =
            store.notificationSettings.settings.preferences.scopeId;
        await store.close();
        await opener.destroy(LocalIdentity.guest);

        store = await opener.open(LocalIdentity.guest);
        expect(store.notificationSettings.settings.overrides, isEmpty);
        final fresh = await store.notificationSettings.ensureScope();
        expect(fresh.scopeId, isNot(oldScope));
        await store.close();
      },
    );
  });

  group('in-memory repository (sample sessions, tests)', () {
    test('behaves like the stored one and persists nothing', () async {
      var subs = [monthly, none];
      final repo = InMemoryNotificationPreferencesRepository(
        subscriptions: () => subs,
        random: Random(3),
      );
      expect(await repo.importLegacy(), 2);
      expect(await repo.importLegacy(), 0);
      await repo.setOverride(ReminderOverride.inherit(monthly.id));
      expect(await repo.importLegacy(), 0);
      expect(
        repo.settings.overrides[monthly.id]!.mode,
        ReminderOverrideMode.inherit,
      );
      final scoped = await repo.ensureScope();
      expect(ReminderScope.isValid(scoped.scopeId!), isTrue);
      subs = [monthly];
      expect(await repo.removeStaleOverrides(), 1);
      expect(repo.settings.overrides.keys, [monthly.id]);
    });
  });
}
