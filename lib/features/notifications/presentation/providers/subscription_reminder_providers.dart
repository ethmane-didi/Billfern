import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../domain/reminder_override.dart';
import 'notification_settings_providers.dart';
import 'reminder_scheduling_providers.dart';

/// The active identity's per-subscription reminder records (specification
/// section 14.3, N5), keyed by subscription id.
///
/// - Reads the identity's own `notification_overrides` store; a missing
///   entry means the legacy choice hasn't been imported yet, so
///   [effective] falls back to its legacy equivalent (D1).
/// - Writes go through `NotificationScheduler.setOverride`: serialized,
///   identity- and generation-checked, and only for the identity's own
///   current personal subscriptions. A successful write requests a
///   (debounced) reconcile. The legacy synced `Subscription.reminder`
///   field is never written (Q2).
/// - Rebuilt after every reconcile, so records the reconcile imported are
///   shown.
/// - Without a local store (widget tests), choices are kept in memory for
///   the session and nothing is scheduled.
class SubscriptionRemindersController
    extends Notifier<Map<String, ReminderOverride>> {
  Map<String, ReminderOverride> _session = const {};

  @override
  Map<String, ReminderOverride> build() {
    final store = ref.watch(activeLocalStoreProvider);
    ref.watch(reminderSchedulingProvider);
    if (store != null) {
      _session = const {};
      return store.notificationSettings.settings.overrides;
    }
    return _session;
  }

  /// The choice in force for [subscription]: its record, or before the
  /// import, its legacy equivalent.
  ReminderOverride effective(Subscription subscription) =>
      LegacyReminders.effective(subscription, state);

  /// Stores [override] for its subscription.
  Future<ReminderSaveResult> set(ReminderOverride override) async {
    final store = ref.read(activeLocalStoreProvider);
    if (store == null) {
      final id = override.subscriptionId;
      final exists = ref
          .read(personalSubscriptionRepositoryProvider)
          .fetchAll()
          .any((s) => s.id == id);
      if (!exists) return ReminderSaveResult.stale;
      _session = Map.unmodifiable({..._session, id: override});
      state = _session;
      return ReminderSaveResult.saved;
    }
    final scheduler = ref.read(notificationSchedulerProvider);
    final generation = scheduler.generation;
    final bool stored;
    try {
      stored = await scheduler.setOverride(
        expected: store.notificationSettings,
        generation: generation,
        override: override,
      );
    } on Object {
      return ReminderSaveResult.failed;
    }
    if (!stored ||
        !ref.mounted ||
        !identical(ref.read(activeLocalStoreProvider), store)) {
      return ReminderSaveResult.stale;
    }
    state = store.notificationSettings.settings.overrides;
    ref.read(reminderSchedulingProvider.notifier).request();
    return ReminderSaveResult.saved;
  }
}

final subscriptionRemindersProvider =
    NotifierProvider<
      SubscriptionRemindersController,
      Map<String, ReminderOverride>
    >(SubscriptionRemindersController.new);
