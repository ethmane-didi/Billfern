import '../../../shared/models/subscription.dart';
import '../../../shared/widgets/status_message.dart';
import '../domain/notification_preferences.dart';
import '../domain/reminder_override.dart';
import '../domain/reminder_rules.dart';
import 'reminder_settings_copy.dart';

/// What a subscription's reminder row says (specification section 14.3).
class SubscriptionReminderSummary {
  const SubscriptionReminderSummary({
    required this.value,
    required this.caption,
    this.globalNote,
  });

  /// "1 and 3 days before", "Off", "None while paused", …
  final String value;

  /// Where the choice comes from: Default, Custom, Off, or the earlier
  /// (imported) choice.
  final String caption;

  /// Set when reminders are turned off for the whole app.
  final String? globalNote;
}

/// All wording of the per-subscription reminder control.
abstract final class SubscriptionReminderCopy {
  static const String title = 'Reminders';
  static const String saveFailed = StatusCopy.saveFailed;
  static const String sampleNote =
      "Sample subscriptions never get reminders. Exit sample data to set "
      'reminders for your own subscriptions.';
  static const String globalOff =
      'Renewal reminders are off. Turn them on in Reminder settings.';
  static const String noneSelected =
      'No days selected, so this subscription gets no reminders.';

  static String modeLabel(ReminderOverrideMode mode) => switch (mode) {
    ReminderOverrideMode.inherit => 'Default',
    ReminderOverrideMode.off => 'Off',
    ReminderOverrideMode.custom => 'Custom',
  };

  /// "3 days before", "1 and 3 days before", "1, 3 and 30 days before, and
  /// on the day", "On the renewal day"; `null` for none.
  static String? phrase(Iterable<int> days) {
    final sorted = days.toSet().toList()..sort();
    final onTheDay = sorted.remove(ReminderOffsets.renewalDay);
    if (sorted.isEmpty) return onTheDay ? 'On the renewal day' : null;
    final list = sorted.length == 1
        ? '${sorted.single}'
        : '${sorted.sublist(0, sorted.length - 1).join(', ')} and '
              '${sorted.last}';
    final unit = sorted.length == 1 && sorted.single == 1 ? 'day' : 'days';
    final before = '$list $unit before';
    return onTheDay ? '$before, and on the day' : before;
  }

  /// "Default: 1 and 3 days before" (section 14.3).
  static String defaultSummary(NotificationPreferences preferences) {
    final days = phrase([
      ...preferences.offsetsDays,
      if (preferences.renewalDay) ReminderOffsets.renewalDay,
    ]);
    return 'Default: ${days ?? 'no days selected'}';
  }

  /// Where an imported (legacy) choice came from.
  static const String legacyNote =
      'Kept from the reminder you chose earlier. Choose Default to follow '
      'your reminder settings instead.';

  static SubscriptionReminderSummary summary(
    Subscription subscription,
    NotificationPreferences preferences,
    ReminderOverride choice, {
    bool blocked = false,
  }) {
    // 9.4: the row says when nothing will be delivered.
    final globalNote = !preferences.enabled
        ? globalOff
        : blocked
        ? ReminderSettingsCopy.blockedSummary
        : null;
    if (subscription.isPaused || subscription.isEnded) {
      return SubscriptionReminderSummary(
        value: subscription.isEnded ? 'None' : 'None while paused',
        caption: _caption(choice),
        globalNote: globalNote,
      );
    }
    final effective = ReminderRules.resolve(subscription, preferences, choice);
    final value = choice.mode == ReminderOverrideMode.off
        ? 'Off'
        : phrase([for (final offset in effective.offsets) offset.days]) ??
              'No reminders';
    return SubscriptionReminderSummary(
      value: value,
      caption: _caption(choice),
      globalNote: globalNote,
    );
  }

  static String _caption(ReminderOverride choice) {
    if (choice.origin == ReminderOverrideOrigin.legacy) {
      return 'Kept from your earlier reminder choice';
    }
    return switch (choice.mode) {
      ReminderOverrideMode.inherit => 'Default: follows your reminder settings',
      ReminderOverrideMode.off => 'Off for this subscription',
      ReminderOverrideMode.custom => 'Custom for this subscription',
    };
  }

  /// Offsets a Custom choice can't use with this billing cycle (section
  /// 6.4), with the caption explaining why.
  static String clampCaption(List<int> unavailable) =>
      'Not available for this billing period: ${phrase(unavailable)}.';
}
