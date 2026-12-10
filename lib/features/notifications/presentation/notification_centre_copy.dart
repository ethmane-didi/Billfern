import '../application/reminder_schedule_status.dart';
import '../domain/planned_reminder.dart';
import 'reminder_settings_copy.dart';

/// Wording of the notification centre.
abstract final class NotificationCentreCopy {
  static const String title = 'Notifications';
  static const String subtitle =
      'Renewal reminders confirmed on this phone, and their status.';
  static const String scheduledTitle = 'Scheduled reminders';
  static const String purposeTitle = 'Know before you pay';
  static const String purposeMessage =
      'Turn on renewal reminders and Billfern lets you know a few days '
      'before a subscription renews, so there is time to review it. '
      'Reminders are created on this phone; nothing is sent anywhere.';
  static const String hiddenDetails =
      'Your notifications hide names and prices. They are shown here, '
      'inside Billfern, only.';
  static const String sampleNote =
      'Reminders come from your own subscriptions, never from sample data. '
      'Exit sample data to open them.';
  static const String noneTitle = 'No reminders in the next 60 days';
  static const String noneMessage =
      'None of your subscriptions renew in the next 60 days on the days you '
      'chose. Nothing is wrong: reminders are added as renewals come closer.';
  static const String later =
      'Later reminders are added whenever you open Billfern.';
  static const String about =
      'Scheduled reminders are waiting on this phone and haven\'t been shown '
      'yet. Upcoming renewals without a reminder are in Subscriptions. '
      'Notifications that were already shown are in your phone\'s '
      'notification centre: Billfern doesn\'t keep a history of them.';

  /// The list message for states without confirmed reminders, or `null`.
  static String? listMessage(ReminderStatusKind kind) => switch (kind) {
    ReminderStatusKind.unavailable =>
      "Reminders aren't available on this device.",
    ReminderStatusKind.blocked =>
      'Nothing is scheduled while notifications are turned off for '
          'Billfern.',
    ReminderStatusKind.permissionRequired =>
      'Nothing is scheduled until you allow notifications.',
    ReminderStatusKind.permissionUnreadable =>
      "Billfern couldn't check whether it may show notifications.",
    ReminderStatusKind.checkingPermission ||
    ReminderStatusKind.updating => 'Updating reminders…',
    ReminderStatusKind.updateFailed ||
    ReminderStatusKind.zoneDeferred ||
    ReminderStatusKind.isolationPending =>
      "Reminders couldn't be confirmed yet. Billfern will try again.",
    ReminderStatusKind.off ||
    ReminderStatusKind.noneUpcoming ||
    ReminderStatusKind.scheduled ||
    ReminderStatusKind.partial => null,
  };

  /// "3 days before", "On the renewal day", "30 days before · yearly plan".
  static String offset(UpcomingReminder reminder) {
    final days = reminder.offsetDays;
    final base = days == 0
        ? 'On the renewal day'
        : days == 1
        ? '1 day before'
        : '$days days before';
    return reminder.kind == ReminderKind.annualExtra
        ? '$base · yearly plan'
        : base;
  }
}
