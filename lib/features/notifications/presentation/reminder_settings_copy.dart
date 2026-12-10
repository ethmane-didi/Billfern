import 'package:flutter/foundation.dart';

import '../../../core/money/money.dart';
import '../../../core/utils/clock_time.dart';
import '../../../core/utils/plural.dart';
import '../../../shared/widgets/status_message.dart';
import '../application/reminder_schedule_status.dart';
import '../data/notification_gateway.dart';
import '../domain/notification_preferences.dart';
import '../domain/reminder_copy.dart';

/// A status line: a short title and an explanation.
@immutable
class ReminderStatusText {
  const ReminderStatusText(this.title, this.message, {this.canRetry = false});

  final String title;
  final String message;

  /// A recoverable failure: the screen offers "Try again".
  final bool canRetry;

  @override
  bool operator ==(Object other) =>
      other is ReminderStatusText &&
      other.title == title &&
      other.message == message &&
      other.canRetry == canRetry;

  @override
  int get hashCode => Object.hash(title, message, canRetry);
}

/// What the status card shows (specification sections 9.3 and 9.4).
enum ReminderStatusKind {
  unavailable,
  off,
  permissionRequired,
  blocked,
  checkingPermission,
  permissionUnreadable,
  updating,
  scheduled,
  noneUpcoming,
  partial,
  updateFailed,
  zoneDeferred,
  isolationPending,
}

/// All wording of the notification settings screen and the Settings row.
///
/// The preference ("on"), the OS permission and the scheduling result are
/// kept apart: reminders are only described as set when the last reconcile
/// confirmed them, never because the switch is on, and nothing promises
/// delivery.
abstract final class ReminderSettingsCopy {
  static const String title = 'Renewal reminders';
  static const String subtitle = "Get a heads-up before you're charged";
  static const String blockedSummary = "Blocked — reminders won't be delivered";
  static const String noDaysSummary = 'No reminder days selected';
  static const String sampleNote =
      'Reminders come from your own subscriptions, never from sample data.';
  static const String saveFailed = StatusCopy.saveFailed;
  static const String turnOnFailed = "Couldn't turn on reminders. Try again.";
  static const String unavailable =
      "Reminders aren't available on this device.";
  static const String openSettingsFailed =
      "Couldn't open Settings. Open the Settings app and find Billfern.";

  static const String explanationTitle = 'Turn on renewal reminders';
  static const String explanationMessage =
      'Billfern creates reminders on this phone before your subscriptions '
      "renew. Nothing is sent anywhere, and you can change or turn them off "
      'at any time.\n\nNext, your phone asks whether Billfern may send '
      'notifications.';

  static const String deniedTitle =
      "Notifications are turned off for Billfern — reminders won't be "
      'delivered';

  /// Where to allow notifications, per platform (section 14.4).
  static String deniedSteps(TargetPlatform platform) =>
      platform == TargetPlatform.iOS
      ? 'Settings → Notifications → Billfern → Allow Notifications'
      : 'Settings → Apps → Billfern → Notifications';

  /// The lock-screen caption (section 13.2).
  static String lockScreenCaption(TargetPlatform platform) =>
      platform == TargetPlatform.iOS
      ? 'Reminders say "A subscription renews…" without the name, price or '
            "date. iOS's Show Previews setting also applies."
      : 'Reminders say "A subscription renews…" without the name, price or '
            'date. On a secure lock screen, Android also hides their contents.';

  /// Subscriptions that keep the reminder chosen before reminders were
  /// delivered (section 5.3; shown while any remain).
  static String legacyNote(int count) =>
      '${Plural.count(count, 'subscription keeps', 'subscriptions keep')} '
      'the reminder you chose for it earlier instead of these defaults. '
      'Open a subscription and choose Default to follow these settings.';

  static const String footnote =
      'Reminder settings are saved on this device and are not synced. '
      'Reminders are set for the next 60 days (up to 48 at a time) and are '
      "refreshed whenever you open Billfern. If you don't open it for a long "
      'time, later reminders stop after one notice. After a time-zone change, '
      'reminders follow the new zone the next time Billfern is opened. '
      "Delivery also depends on your phone's notification, Focus and battery "
      'settings.';

  /// "1 day before", "1 and 3 days before", "1, 3 and 7 days before",
  /// optionally "… and on the day"; `null` when nothing is selected.
  static String? daysPhrase(NotificationPreferences preferences) {
    final days = preferences.offsetsDays;
    final renewalDay = preferences.renewalDay;
    if (days.isEmpty) return renewalDay ? 'On the renewal day' : null;
    final list = days.length == 1
        ? '${days.single}'
        : '${days.sublist(0, days.length - 1).join(', ')} and ${days.last}';
    final before =
        '$list ${days.length == 1 && days.single == 1 ? 'day' : 'days'} before';
    return renewalDay ? '$before, and on the day' : before;
  }

  /// The Settings row value (section 14.1).
  static String summary(
    NotificationPreferences preferences,
    ReminderScheduleStatus status, {
    required bool use24HourFormat,
  }) {
    if (status.state == ReminderScheduleState.unsupported) {
      return 'Not available on this device';
    }
    if (!preferences.enabled) return 'Off';
    if (status.state == ReminderScheduleState.blocked) return blockedSummary;
    final days = daysPhrase(preferences);
    if (days == null) return noDaysSummary;
    return '$days · ${time(preferences, use24HourFormat: use24HourFormat)}';
  }

  static String time(
    NotificationPreferences preferences, {
    required bool use24HourFormat,
  }) => ClockTime.format(
    preferences.reminderMinuteOfDay,
    use24HourFormat: use24HourFormat,
  );

  /// The warning when no reminder day is selected, or `null`.
  static String? emptyDaysWarning(NotificationPreferences preferences) {
    if (daysPhrase(preferences) != null) return null;
    return preferences.annualExtra
        ? 'No default reminder days selected. Subscriptions that use the '
              'default only get the 30-day reminder for yearly and other long '
              'plans.'
        : 'No default reminder days selected, so subscriptions that use the '
              'default get no reminders. Choose at least one day.';
  }

  /// Which status the card shows. [permission] is `null` while it is being
  /// read; [permissionUnreadable] when reading it failed.
  static ReminderStatusKind statusKind({
    required NotificationPreferences preferences,
    required NotificationPermission? permission,
    required bool permissionUnreadable,
    required ReminderScheduleStatus status,
    required bool updating,
  }) {
    if (permission == NotificationPermission.unsupported ||
        status.state == ReminderScheduleState.unsupported) {
      return ReminderStatusKind.unavailable;
    }
    if (!preferences.enabled) return ReminderStatusKind.off;
    if (permissionUnreadable) return ReminderStatusKind.permissionUnreadable;
    if (permission == null) return ReminderStatusKind.checkingPermission;
    if (permission == NotificationPermission.denied) {
      return ReminderStatusKind.blocked;
    }
    if (permission == NotificationPermission.notDetermined) {
      return ReminderStatusKind.permissionRequired;
    }
    if (updating) return ReminderStatusKind.updating;
    return switch (status.state) {
      ReminderScheduleState.scheduled =>
        status.upcomingTotal == 0
            ? ReminderStatusKind.noneUpcoming
            : ReminderStatusKind.scheduled,
      ReminderScheduleState.partial => ReminderStatusKind.partial,
      ReminderScheduleState.updateFailed => ReminderStatusKind.updateFailed,
      ReminderScheduleState.zoneDeferred => ReminderStatusKind.zoneDeferred,
      ReminderScheduleState.isolationPending =>
        ReminderStatusKind.isolationPending,
      // The last result predates the current settings or permission: the
      // next reconcile is on its way.
      ReminderScheduleState.idle ||
      ReminderScheduleState.off ||
      ReminderScheduleState.permissionRequired ||
      ReminderScheduleState.blocked ||
      ReminderScheduleState.unsupported => ReminderStatusKind.updating,
    };
  }

  static ReminderStatusText status(
    ReminderStatusKind kind,
    ReminderScheduleStatus status,
  ) => switch (kind) {
    ReminderStatusKind.unavailable => const ReminderStatusText(
      'Not available on this device',
      'Renewal reminders need notifications on iPhone or Android.',
    ),
    ReminderStatusKind.off => const ReminderStatusText(
      'Reminders are off',
      "Turn them on to get a heads-up before you're charged.",
    ),
    ReminderStatusKind.permissionRequired => const ReminderStatusText(
      'Allow notifications to get reminders',
      'Reminders are on, but Billfern needs permission to show '
          'notifications on this phone.',
    ),
    ReminderStatusKind.blocked => const ReminderStatusText(
      blockedSummary,
      'Reminders are on, but notifications are turned off for Billfern, so '
      'nothing is scheduled.',
    ),
    ReminderStatusKind.checkingPermission => const ReminderStatusText(
      'Checking notifications…',
      'Billfern is checking whether it may show notifications.',
    ),
    ReminderStatusKind.permissionUnreadable => const ReminderStatusText(
      "Couldn't check notifications",
      "Billfern couldn't read this phone's notification setting.",
      canRetry: true,
    ),
    ReminderStatusKind.updating => const ReminderStatusText(
      'Updating reminders…',
      'Billfern is updating the reminders on this phone.',
    ),
    ReminderStatusKind.scheduled => ReminderStatusText(
      'Reminders are on',
      status.upcomingTotal == 1
          ? '1 reminder is set on this phone for the next 60 days.'
          : '${status.upcomingTotal} reminders are set on this phone for the '
                'next 60 days.',
    ),
    ReminderStatusKind.noneUpcoming => const ReminderStatusText(
      'Reminders are on',
      'No reminders are due in the next 60 days with the days you chose.',
    ),
    ReminderStatusKind.partial => const ReminderStatusText(
      "Some reminders couldn't be set",
      'Billfern will try again.',
      canRetry: true,
    ),
    ReminderStatusKind.updateFailed => const ReminderStatusText(
      "Reminders couldn't be updated",
      'Billfern will try again.',
      canRetry: true,
    ),
    ReminderStatusKind.zoneDeferred => const ReminderStatusText(
      'Waiting for your time zone',
      "Billfern couldn't confirm this phone's time zone, so reminders "
          "weren't changed. It will try again.",
      canRetry: true,
    ),
    ReminderStatusKind.isolationPending => const ReminderStatusText(
      'Finishing a cleanup',
      "Reminders from a previous session couldn't all be removed yet. New "
          "reminders are set once that's done.",
      canRetry: true,
    ),
  };

  /// The illustrative preview (never a real subscription).
  static const String previewName = 'Example Music';

  /// The preview's offset: the nearest selected day (0 for the renewal day
  /// only), or 3 when nothing is selected.
  static int previewOffset(NotificationPreferences preferences) {
    if (preferences.offsetsDays.isNotEmpty) {
      return preferences.offsetsDays.first;
    }
    return preferences.renewalDay ? 0 : 3;
  }

  /// The preview text, built with the real notification wording.
  static ReminderContent preview(
    NotificationPreferences preferences, {
    required DateTime today,
    required String currencyCode,
  }) {
    final offset = previewOffset(preferences);
    return ReminderCopy.renewal(
      name: previewName,
      price: Money.fromMajor(9.99, currencyCode),
      renewalDate: DateTime(today.year, today.month, today.day + offset),
      offsetDays: offset,
      hideDetails: preferences.hideDetails,
    );
  }
}
