import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/confirmation_sheet.dart';
import '../../domain/notification_preferences.dart';
import '../providers/notification_providers.dart';
import '../providers/notification_settings_providers.dart';
import '../providers/reminder_scheduling_providers.dart';
import '../reminder_settings_copy.dart';

/// The deliberate turn-on and permission flow shared by the reminder
/// settings screen and the notification centre (sections 9.3 and 11).
///
/// - "Turn on reminders" reads permission without prompting; only when it
///   was never asked for does it show the explanation, and only "Continue"
///   there shows the system prompt.
/// - Nothing here runs on its own: every method is a user action.
/// - Buttons are disabled while [busy] (one flow at a time).
mixin ReminderPermissionFlow<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool _busy = false;

  /// A turn-on, turn-off or permission flow is in progress.
  bool get busy => _busy;

  NotificationSettingsController get _controller =>
      ref.read(notificationSettingsProvider.notifier);

  void showReminderSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Stores a preference change; a failure shows a snackbar.
  Future<void> updatePreferences(
    NotificationPreferences Function(NotificationPreferences) change,
  ) async {
    final result = await _controller.update(change);
    if (mounted && result == ReminderSaveResult.failed) {
      showReminderSnack(ReminderSettingsCopy.saveFailed);
    }
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Turn on reminders": the only path to the system prompt, after the
  /// explanation (section 11).
  Future<void> turnOnReminders() => _runBusy(() async {
    var result = await _controller.turnOn();
    if (result == ReminderEnableResult.needsPermission) {
      if (!await _explain()) return;
      result = await _controller.requestPermissionAndEnable();
    }
    if (mounted) _report(result);
  });

  /// "Allow notifications" while reminders are already on.
  Future<void> allowNotifications() => _runBusy(() async {
    if (!await _explain()) return;
    final result = await _controller.requestPermissionAndEnable();
    if (mounted) _report(result);
  });

  Future<bool> _explain() async {
    if (!mounted) return false;
    return showConfirmationSheet(
      context,
      title: ReminderSettingsCopy.explanationTitle,
      message: ReminderSettingsCopy.explanationMessage,
      confirmLabel: 'Continue',
      cancelLabel: 'Not now',
    );
  }

  void _report(ReminderEnableResult result) {
    switch (result) {
      case ReminderEnableResult.failed:
        showReminderSnack(ReminderSettingsCopy.turnOnFailed);
      case ReminderEnableResult.unsupported:
        showReminderSnack(ReminderSettingsCopy.unavailable);
      case ReminderEnableResult.enabled:
      case ReminderEnableResult.denied: // the denied card explains it
      case ReminderEnableResult.needsPermission:
      case ReminderEnableResult.stale:
        break;
    }
  }

  Future<void> turnOffReminders() => _runBusy(() async {
    final result = await _controller.turnOff();
    if (mounted && result == ReminderSaveResult.failed) {
      showReminderSnack(ReminderSettingsCopy.saveFailed);
    }
  });

  /// Opens the system's notification settings for Billfern, then re-reads
  /// permission (and again on resume).
  Future<void> openNotificationSettings() async {
    final opened = await ref
        .read(deviceGatewayProvider)
        .openNotificationSettings();
    if (!mounted) return;
    if (!opened) showReminderSnack(ReminderSettingsCopy.openSettingsFailed);
    ref.invalidate(notificationPermissionProvider);
  }

  /// "Try again" on a recoverable status.
  void retryReminders(ReminderStatusKind kind) {
    if (kind == ReminderStatusKind.permissionUnreadable) {
      ref.invalidate(notificationPermissionProvider);
    } else {
      ref.read(reminderSchedulingProvider.notifier).request();
    }
  }
}
