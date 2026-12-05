import 'package:billfern/features/notifications/application/reminder_schedule_status.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/presentation/reminder_settings_copy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Settings wording: preference, permission and scheduling stay distinct,
/// nothing promises delivery, and the preview never uses real data.
void main() {
  const scheduled = ReminderScheduleStatus(
    ReminderScheduleState.scheduled,
    pendingCount: 4,
    upcomingTotal: 4,
  );
  final on = NotificationPreferences(enabled: true);
  final off = NotificationPreferences();

  ReminderStatusKind kind({
    NotificationPreferences? preferences,
    NotificationPermission? permission = NotificationPermission.granted,
    bool unreadable = false,
    ReminderScheduleStatus status = scheduled,
    bool updating = false,
  }) => ReminderSettingsCopy.statusKind(
    preferences: preferences ?? on,
    permission: permission,
    permissionUnreadable: unreadable,
    status: status,
    updating: updating,
  );

  group('days phrase and summary', () {
    test('lists the chosen days', () {
      String? phrase(List<int> days, {bool renewalDay = false}) =>
          ReminderSettingsCopy.daysPhrase(
            NotificationPreferences(offsetsDays: days, renewalDay: renewalDay),
          );
      expect(phrase([1]), '1 day before');
      expect(phrase([3]), '3 days before');
      expect(phrase([1, 3]), '1 and 3 days before');
      expect(phrase([1, 3, 7]), '1, 3 and 7 days before');
      expect(phrase([1], renewalDay: true), '1 day before, and on the day');
      expect(phrase([], renewalDay: true), 'On the renewal day');
      expect(phrase([]), isNull);
    });

    test('the Settings row keeps preference and delivery apart', () {
      String summary(
        NotificationPreferences p,
        ReminderScheduleState state, {
        bool use24 = true,
      }) => ReminderSettingsCopy.summary(
        p,
        ReminderScheduleStatus(state),
        use24HourFormat: use24,
      );
      expect(summary(off, ReminderScheduleState.off), 'Off');
      expect(
        summary(on, ReminderScheduleState.scheduled),
        '1 and 3 days before · 09:00',
      );
      expect(
        summary(on, ReminderScheduleState.scheduled, use24: false),
        '1 and 3 days before · 9:00 AM',
      );
      expect(
        summary(on, ReminderScheduleState.blocked),
        "Blocked — reminders won't be delivered",
      );
      expect(
        summary(
          on.copyWith(offsetsDays: const []),
          ReminderScheduleState.scheduled,
        ),
        'No reminder days selected',
      );
      expect(
        summary(on, ReminderScheduleState.unsupported),
        'Not available on this device',
      );
    });

    test('an empty selection is always explained', () {
      final none = NotificationPreferences(offsetsDays: const []);
      expect(
        ReminderSettingsCopy.emptyDaysWarning(none),
        contains('only get the 30-day reminder'),
      );
      expect(
        ReminderSettingsCopy.emptyDaysWarning(
          none.copyWith(annualExtra: false),
        ),
        contains('get no reminders'),
      );
      expect(
        ReminderSettingsCopy.emptyDaysWarning(none.copyWith(renewalDay: true)),
        isNull,
      );
      expect(ReminderSettingsCopy.emptyDaysWarning(on), isNull);
    });
  });

  group('status', () {
    test('the switch alone never reads as working', () {
      expect(kind(preferences: off), ReminderStatusKind.off);
      expect(kind(permission: null), ReminderStatusKind.checkingPermission);
      expect(kind(unreadable: true), ReminderStatusKind.permissionUnreadable);
      expect(
        kind(permission: NotificationPermission.denied),
        ReminderStatusKind.blocked,
      );
      expect(
        kind(permission: NotificationPermission.notDetermined),
        ReminderStatusKind.permissionRequired,
      );
      expect(
        kind(permission: NotificationPermission.unsupported),
        ReminderStatusKind.unavailable,
      );
      expect(
        kind(
          status: const ReminderScheduleStatus(
            ReminderScheduleState.unsupported,
          ),
        ),
        ReminderStatusKind.unavailable,
      );
      expect(kind(updating: true), ReminderStatusKind.updating);
      expect(kind(), ReminderStatusKind.scheduled);
    });

    test('a result older than the settings shows as updating', () {
      for (final state in [
        ReminderScheduleState.idle,
        ReminderScheduleState.off,
        ReminderScheduleState.permissionRequired,
        ReminderScheduleState.blocked,
      ]) {
        expect(
          kind(status: ReminderScheduleStatus(state)),
          ReminderStatusKind.updating,
          reason: state.name,
        );
      }
    });

    test('every scheduling outcome has its own line', () {
      expect(
        kind(
          status: const ReminderScheduleStatus(ReminderScheduleState.scheduled),
        ),
        ReminderStatusKind.noneUpcoming,
      );
      expect(
        kind(
          status: const ReminderScheduleStatus(ReminderScheduleState.partial),
        ),
        ReminderStatusKind.partial,
      );
      expect(
        kind(
          status: const ReminderScheduleStatus(
            ReminderScheduleState.updateFailed,
          ),
        ),
        ReminderStatusKind.updateFailed,
      );
      expect(
        kind(
          status: const ReminderScheduleStatus(
            ReminderScheduleState.zoneDeferred,
          ),
        ),
        ReminderStatusKind.zoneDeferred,
      );
      expect(
        kind(
          status: const ReminderScheduleStatus(
            ReminderScheduleState.isolationPending,
          ),
        ),
        ReminderStatusKind.isolationPending,
      );
    });

    test('wording: recoverable, no promises, no internals', () {
      final titles = <String>{};
      for (final k in ReminderStatusKind.values) {
        final text = ReminderSettingsCopy.status(k, scheduled);
        titles.add(text.title);
        final all = '${text.title} ${text.message}'.toLowerCase();
        for (final banned in [
          'guarantee',
          'will be delivered',
          'will arrive',
          'never miss',
          'payload',
          'scope',
          'fingerprint',
          'exception',
        ]) {
          expect(all, isNot(contains(banned)), reason: '$k: $banned');
        }
      }
      expect(titles, hasLength(ReminderStatusKind.values.length - 1));
      expect(
        ReminderSettingsCopy.status(
          ReminderStatusKind.scheduled,
          scheduled,
        ).message,
        '4 reminders are set on this phone for the next 60 days.',
      );
      for (final k in [
        ReminderStatusKind.partial,
        ReminderStatusKind.updateFailed,
        ReminderStatusKind.zoneDeferred,
        ReminderStatusKind.isolationPending,
        ReminderStatusKind.permissionUnreadable,
      ]) {
        expect(ReminderSettingsCopy.status(k, scheduled).canRetry, isTrue);
      }
      expect(
        ReminderSettingsCopy.status(
          ReminderStatusKind.scheduled,
          scheduled,
        ).canRetry,
        isFalse,
      );
      expect(ReminderSettingsCopy.footnote, contains('saved on this device'));
      expect(ReminderSettingsCopy.footnote, contains('60 days'));
    });

    test('platform-specific guidance', () {
      expect(
        ReminderSettingsCopy.deniedSteps(TargetPlatform.iOS),
        'Settings → Notifications → Billfern → Allow Notifications',
      );
      expect(
        ReminderSettingsCopy.deniedSteps(TargetPlatform.android),
        'Settings → Apps → Billfern → Notifications',
      );
      expect(
        ReminderSettingsCopy.lockScreenCaption(TargetPlatform.iOS),
        contains('Show Previews'),
      );
      expect(
        ReminderSettingsCopy.lockScreenCaption(TargetPlatform.android),
        contains('Android'),
      );
    });
  });

  group('preview', () {
    final today = DateTime(2026, 11, 24);

    test('uses the notification wording with an illustrative service', () {
      final content = ReminderSettingsCopy.preview(
        on,
        today: today,
        currencyCode: 'USD',
      );
      expect(content.title, 'Example Music renews tomorrow');
      expect(content.body, startsWith(r'Expected charge: $9.99 on '));
    });

    test('follows the nearest chosen day and the renewal day', () {
      expect(
        ReminderSettingsCopy.preview(
          on.copyWith(offsetsDays: const [7, 14]),
          today: today,
          currencyCode: 'USD',
        ).title,
        'Example Music renews in 7 days',
      );
      final dayOnly = on.copyWith(offsetsDays: const [], renewalDay: true);
      expect(
        ReminderSettingsCopy.preview(
          dayOnly,
          today: today,
          currencyCode: 'USD',
        ).title,
        'Example Music renews today',
      );
    });

    test('hide details removes the name, price and date', () {
      final content = ReminderSettingsCopy.preview(
        on.copyWith(hideDetails: true),
        today: today,
        currencyCode: 'EUR',
      );
      expect(content.title, 'A subscription renews tomorrow');
      expect(content.body, 'Open Billfern for details.');
      expect('${content.title}${content.body}', isNot(contains('Example')));
      expect('${content.title}${content.body}', isNot(contains('9')));
    });
  });

  test('upcoming reminders compare by value', () {
    final a = UpcomingReminder(
      fireAt: DateTime.utc(2026, 12, 1, 9),
      title: 'Netflix renews tomorrow',
      kind: ReminderKind.renewal,
    );
    final b = UpcomingReminder(
      fireAt: DateTime.utc(2026, 12, 1, 9),
      title: 'Netflix renews tomorrow',
      kind: ReminderKind.renewal,
    );
    expect(a, b);
    expect(
      ReminderScheduleStatus(
        ReminderScheduleState.scheduled,
        upcoming: [a],
        upcomingTotal: 1,
      ),
      ReminderScheduleStatus(
        ReminderScheduleState.scheduled,
        upcoming: [b],
        upcomingTotal: 1,
      ),
    );
  });
}
