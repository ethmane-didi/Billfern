import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/data/local_store.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../application/notification_scheduler.dart';
import '../../application/reminder_schedule_status.dart';
import '../../data/notification_gateway.dart';
import '../../domain/notification_preferences.dart';
import '../../domain/reminder_override.dart';
import 'notification_providers.dart';

/// Creates the debounce and midnight timers. Tests replace it to fire
/// timers deterministically.
typedef ReminderTimerFactory = Timer Function(
  Duration duration,
  void Function() callback,
);

final reminderTimerFactoryProvider = Provider<ReminderTimerFactory>(
  (ref) => Timer.new,
);

/// Debounce for ordinary data and preference changes (section 8.2).
/// Identity changes are never debounced.
final reminderDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 500),
);

/// Whether a reconcile is waiting for its debounce or running, so the
/// settings screen can say "Updating reminders…" instead of showing a
/// result that is about to change.
class ReminderUpdating extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) {
    if (state != value) state = value;
  }
}

final reminderUpdatingProvider = NotifierProvider<ReminderUpdating, bool>(
  ReminderUpdating.new,
);

/// The serialized, identity-aware reconciler. Created once for the app's
/// lifetime: identity changes don't rebuild it (it reads the active store
/// when each run starts).
final notificationSchedulerProvider = Provider<NotificationScheduler>(
  (ref) => NotificationScheduler(
    gateway: ref.watch(notificationGatewayProvider),
    resolver: ref.watch(timeZoneResolverProvider),
    now: ref.watch(clockProvider),
    isolation: ref.watch(isolationFlagProvider),
    // Always the active identity's own store: its personal subscriptions,
    // never sample data, whatever the data mode (D5).
    target: () {
      final store = ref.read(activeLocalStoreProvider);
      if (store == null) return null;
      return ReminderTarget(
        settings: store.notificationSettings,
        subscriptions: store.subscriptions.fetchAll,
      );
    },
  ),
);

/// Drives the scheduler: triggers, debouncing, coalescing and the
/// foreground midnight timer (specification section 8.4).
///
/// Triggers: app start, resume, subscription changes (including sync pulls,
/// via [subscriptionDataRevisionProvider]), preference and permission
/// changes, and identity changes. Ordinary triggers are debounced (500 ms);
/// a trigger during a run marks "run again" and exactly one further run
/// follows. Identity changes invalidate immediately.
///
/// The midnight timer only runs while the app is running; it is **not**
/// background execution. Reminders beyond the window are scheduled the
/// next time Billfern is opened (section 9.6).
///
/// Permission is never requested here except through [requestPermission],
/// which only a deliberate user action calls (N4).
class ReminderSchedulingController extends Notifier<ReminderScheduleStatus> {
  Timer? _debounce;
  Timer? _midnight;
  bool _running = false;
  bool _again = false;

  NotificationScheduler get _scheduler =>
      ref.read(notificationSchedulerProvider);

  @override
  ReminderScheduleStatus build() {
    final scheduler = ref.watch(notificationSchedulerProvider);
    ref.onDispose(_cancelTimers);
    if (!scheduler.isSupported) {
      return const ReminderScheduleStatus(ReminderScheduleState.unsupported);
    }
    ref.listen<int>(subscriptionDataRevisionProvider, (_, _) => request());
    ref.listen<LocalStore?>(activeLocalStoreProvider, (previous, next) {
      if (identical(previous, next) || scheduler.isChangingIdentity) return;
      // A store switch that bypassed [changeIdentity]: invalidate now.
      unawaited(changeIdentity(() async {}));
    });
    scheduleMicrotask(() {
      if (ref.mounted) unawaited(_run());
    });
    return scheduler.status;
  }

  void _cancelTimers() {
    _debounce?.cancel();
    _debounce = null;
    _midnight?.cancel();
    _midnight = null;
  }

  /// An ordinary change: reconcile after the debounce. Repeated calls
  /// replace the timer, so there is never more than one.
  void request() {
    if (!ref.mounted || !_scheduler.isSupported) return;
    _debounce?.cancel();
    _debounce = ref.read(reminderTimerFactoryProvider)(
      ref.read(reminderDebounceProvider),
      () {
        _debounce = null;
        unawaited(_run());
      },
    );
    // Deferred: a trigger may arrive while another provider is building.
    scheduleMicrotask(_syncUpdating);
  }

  /// Publishes whether a run is pending or in progress.
  void _syncUpdating() {
    if (!ref.mounted) return;
    ref
        .read(reminderUpdatingProvider.notifier)
        .set(_running || _debounce != null);
  }

  /// The app returned to the foreground: permission, time zone and the
  /// window are re-read by the reconcile.
  void onResume() => request();

  /// Wraps an identity change (sign-in, sign-out, expiry, deletion,
  /// erase): immediate invalidation, then the store switch, then an
  /// immediate reconcile for the new identity. Notification cleanup
  /// failures never stop [switchStore].
  Future<void> changeIdentity(Future<void> Function() switchStore) async {
    final scheduler = _scheduler;
    _debounce?.cancel();
    _debounce = null;
    try {
      await scheduler.changeIdentity(switchStore);
    } finally {
      if (ref.mounted && scheduler.isSupported) unawaited(_run());
    }
  }

  /// Shows the system prompt. Only for a deliberate user action (N4).
  Future<NotificationPermission> requestPermission() async {
    final result = await _scheduler.requestPermission();
    request();
    return result;
  }

  /// Stores the active identity's global preferences, then reconciles.
  Future<void> savePreferences(NotificationPreferences preferences) async {
    final store = ref.read(activeLocalStoreProvider);
    if (store == null) return;
    await store.notificationSettings.savePreferences(preferences);
    request();
  }

  /// Stores a subscription's reminder choice, then reconciles.
  Future<void> setOverride(ReminderOverride override) async {
    final store = ref.read(activeLocalStoreProvider);
    if (store == null) return;
    await store.notificationSettings.setOverride(override);
    request();
  }

  /// Runs reconciles until no trigger arrived during the last one.
  Future<void> _run() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _syncUpdating();
    try {
      do {
        _again = false;
        final status = await _scheduler.reconcile();
        if (!ref.mounted) return;
        state = status;
      } while (_again);
    } finally {
      _running = false;
      _syncUpdating();
    }
    if (ref.mounted) _armMidnight();
  }

  /// One timer at the next local midnight (date change while open).
  void _armMidnight() {
    _midnight?.cancel();
    final now = ref.read(clockProvider)();
    final local = now.isUtc ? now.toLocal() : now;
    final midnight = DateTime(local.year, local.month, local.day + 1);
    final delay = midnight.difference(local) + const Duration(seconds: 1);
    _midnight = ref.read(reminderTimerFactoryProvider)(delay, () {
      _midnight = null;
      unawaited(_run());
    });
  }
}

final reminderSchedulingProvider =
    NotifierProvider<ReminderSchedulingController, ReminderScheduleStatus>(
      ReminderSchedulingController.new,
    );
