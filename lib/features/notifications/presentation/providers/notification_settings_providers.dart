import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/local_store_providers.dart';
import '../../data/notification_gateway.dart';
import '../../data/notification_preferences_repository.dart';
import '../../domain/notification_preferences.dart';
import 'reminder_scheduling_providers.dart';

/// The outcome of a settings change.
enum ReminderSaveResult {
  /// Stored, and a reconcile was requested.
  saved,

  /// Storage failed; nothing changed. The screen offers a retry.
  failed,

  /// The identity changed while saving, so nothing was written.
  stale,
}

/// What happened when the user asked to turn reminders on.
enum ReminderEnableResult {
  /// Reminders are on (permission granted).
  enabled,

  /// Permission has never been asked for: show the explanation first, then
  /// call [NotificationSettingsController.requestPermissionAndEnable].
  needsPermission,

  /// Notifications are refused or turned off for Billfern; reminders stay
  /// off and the denied guidance is shown.
  denied,

  /// The platform has no local notifications.
  unsupported,

  /// Permission couldn't be read, or the setting couldn't be stored.
  failed,

  /// The identity changed meanwhile; nothing was written.
  stale,
}

/// The active identity's global reminder preferences, as the settings
/// screen edits them (specification section 14.2).
///
/// - Every change is applied to the **latest** stored preferences inside
///   the scheduler's queue (`NotificationScheduler.updatePreferences`), so
///   rapid edits compose and a reconcile's own writes are never lost.
/// - The repository and identity generation are captured when the action
///   starts; a change that outlives an identity switch writes nothing and
///   publishes nothing (section 8.1).
/// - A successful write requests a (debounced) reconcile. A failed write
///   changes nothing and reports [ReminderSaveResult.failed].
/// - Turning reminders on is the only path to the permission prompt, and
///   only through [requestPermissionAndEnable] after the user confirmed the
///   explanation (section 11). A denial leaves reminders off; a later
///   revocation keeps the stored preference (the status says "Blocked").
/// - Without a local store (widget tests), changes are kept in memory for
///   the session and nothing is scheduled.
class NotificationSettingsController extends Notifier<NotificationPreferences> {
  NotificationPreferencesRepository? _sessionOnly;
  bool _enabling = false;

  @override
  NotificationPreferences build() {
    final store = ref.watch(activeLocalStoreProvider);
    if (store != null) {
      _sessionOnly = null;
      return store.notificationSettings.settings.preferences;
    }
    final session = _sessionOnly ??= InMemoryNotificationPreferencesRepository(
      subscriptions: () => const [],
    );
    return session.settings.preferences;
  }

  /// Whether a turn-on flow is in progress (repeated taps are ignored).
  bool get isEnabling => _enabling;

  /// Stores [change] applied to the latest preferences.
  Future<ReminderSaveResult> update(
    NotificationPreferences Function(NotificationPreferences current) change,
  ) async {
    final store = ref.read(activeLocalStoreProvider);
    final scheduler = ref.read(notificationSchedulerProvider);
    final generation = scheduler.generation;
    final NotificationPreferences? stored;
    try {
      if (store == null) {
        final session = _sessionOnly;
        if (session == null) return ReminderSaveResult.stale;
        stored = await session.savePreferences(
          change(session.settings.preferences),
        );
      } else {
        stored = await scheduler.updatePreferences(
          expected: store.notificationSettings,
          generation: generation,
          change: change,
        );
      }
    } on Object {
      return ReminderSaveResult.failed;
    }
    if (stored == null ||
        !ref.mounted ||
        !identical(ref.read(activeLocalStoreProvider), store)) {
      return ReminderSaveResult.stale;
    }
    state = stored;
    ref.read(reminderSchedulingProvider.notifier).request();
    return ReminderSaveResult.saved;
  }

  /// Turns reminders off. Never touches permission.
  Future<ReminderSaveResult> turnOff() =>
      update((current) => current.copyWith(enabled: false));

  /// The deliberate "Turn on reminders" action: reads the current
  /// permission without prompting and enables reminders only when it is
  /// granted.
  Future<ReminderEnableResult> turnOn() => _guarded(() async {
    final NotificationPermission permission;
    try {
      permission = await ref
          .read(notificationSchedulerProvider)
          .readPermission();
    } on Object {
      return ReminderEnableResult.failed;
    }
    _refreshPermission();
    return switch (permission) {
      NotificationPermission.granted => _enable(),
      NotificationPermission.notDetermined =>
        ReminderEnableResult.needsPermission,
      NotificationPermission.denied => ReminderEnableResult.denied,
      NotificationPermission.unsupported => ReminderEnableResult.unsupported,
    };
  });

  /// After the user tapped "Continue" in the explanation: shows the system
  /// prompt, then enables reminders only if it was granted.
  Future<ReminderEnableResult> requestPermissionAndEnable() => _guarded(
    () async {
      final NotificationPermission permission;
      try {
        permission = await ref
            .read(reminderSchedulingProvider.notifier)
            .requestPermission();
      } on Object {
        _refreshPermission();
        return ReminderEnableResult.failed;
      }
      _refreshPermission();
      return switch (permission) {
        NotificationPermission.granted => _enable(),
        NotificationPermission.denied ||
        NotificationPermission.notDetermined => ReminderEnableResult.denied,
        NotificationPermission.unsupported => ReminderEnableResult.unsupported,
      };
    },
  );

  Future<ReminderEnableResult> _enable() async =>
      switch (await update((current) => current.copyWith(enabled: true))) {
        ReminderSaveResult.saved => ReminderEnableResult.enabled,
        ReminderSaveResult.failed => ReminderEnableResult.failed,
        ReminderSaveResult.stale => ReminderEnableResult.stale,
      };

  /// One turn-on flow at a time: a second tap while the first is running is
  /// ignored (reported as stale), so the prompt is never shown twice.
  Future<ReminderEnableResult> _guarded(
    Future<ReminderEnableResult> Function() action,
  ) async {
    if (_enabling) return ReminderEnableResult.stale;
    _enabling = true;
    try {
      return await action();
    } finally {
      _enabling = false;
    }
  }

  void _refreshPermission() {
    if (ref.mounted) ref.invalidate(notificationPermissionProvider);
  }
}

final notificationSettingsProvider =
    NotifierProvider<NotificationSettingsController, NotificationPreferences>(
      NotificationSettingsController.new,
    );

/// The current notification permission, read **without prompting**.
/// Re-read when the settings screen opens, when the app resumes while it is
/// open (for example after "Open Settings") and after a permission request.
/// An error means the status couldn't be read.
///
/// No automatic retry: a failure is shown with "Try again" instead.
final notificationPermissionProvider =
    FutureProvider.autoDispose<NotificationPermission>(
      (ref) => ref.watch(notificationSchedulerProvider).readPermission(),
      retry: (_, _) => null,
    );
