import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/date_math.dart';
import '../../core/utils/uuid.dart';
import '../../features/membership/domain/subscription_limit.dart';
import '../../features/membership/presentation/providers/pro_access_providers.dart';
import '../data/app_preference_store.dart';
import '../data/subscription_repository.dart';
import '../models/subscription.dart';
import 'clock_provider.dart';
import 'local_store_providers.dart';

/// Whose data the app shows.
enum DataMode {
  /// The user's own subscriptions, persisted on the device.
  personal,

  /// Read-only-in-spirit sample subscriptions held in memory; changes are
  /// discarded on restart and never touch personal data.
  sample,
}

/// Small settings store. `main` overrides this with `shared_preferences`.
final appPreferenceStoreProvider = Provider<AppPreferenceStore>(
  (ref) => InMemoryAppPreferenceStore(),
);

class DataModeNotifier extends Notifier<DataMode> {
  @override
  DataMode build() {
    final saved = ref
        .watch(appPreferenceStoreProvider)
        .read(PreferenceKeys.dataMode);
    return DataMode.values.firstWhere(
      (mode) => mode.name == saved,
      orElse: () => DataMode.personal,
    );
  }

  Future<void> set(DataMode mode) async {
    state = mode;
    await ref
        .read(appPreferenceStoreProvider)
        .write(PreferenceKeys.dataMode, mode.name);
  }
}

final dataModeProvider = NotifierProvider<DataModeNotifier, DataMode>(
  DataModeNotifier.new,
);

/// The user's own subscriptions: the active identity's sembast database
/// (guest or signed-in account). Without a local store (widget tests) an
/// in-memory repository keeps tests hermetic.
final personalSubscriptionRepositoryProvider = Provider<SubscriptionRepository>(
  (ref) =>
      ref.watch(activeLocalStoreProvider)?.subscriptions ??
      InMemorySubscriptionRepository(),
);

/// Sample subscriptions, built relative to today.
final sampleSubscriptionRepositoryProvider = Provider<SubscriptionRepository>(
  (ref) => DemoSubscriptionRepository(today: ref.watch(todayProvider)),
);

/// The repository for the current [DataMode].
final subscriptionRepositoryProvider = Provider<SubscriptionRepository>(
  (ref) => switch (ref.watch(dataModeProvider)) {
    DataMode.personal => ref.watch(personalSubscriptionRepositoryProvider),
    DataMode.sample => ref.watch(sampleSubscriptionRepositoryProvider),
  },
);

/// Generates unique subscription ids: random UUID v4, so ids stay unique
/// across devices and accounts (older `sub_…` ids remain valid). Override
/// in tests for stable ids.
final subscriptionIdGeneratorProvider = Provider<String Function()>(
  (ref) => Uuid.v4,
);

/// Advances whenever subscriptions are written or re-read (local edits,
/// sync pulls, guest-data merges, erase), in either data mode. Renewal
/// reminders listen to it and reconcile from the **personal** repository,
/// so a sync pull is noticed even while sample data is shown.
class SubscriptionDataRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final subscriptionDataRevisionProvider =
    NotifierProvider<SubscriptionDataRevision, int>(
      SubscriptionDataRevision.new,
    );

/// Every tracked subscription, de-duplicated by id (first occurrence wins),
/// plus the mutations the app performs on them.
///
/// This is the single source of truth: the dashboard, subscription list,
/// details and (future) analytics all derive from it, so every change shows
/// up everywhere at once.
class SubscriptionsNotifier extends Notifier<List<Subscription>> {
  @override
  List<Subscription> build() =>
      _dedupe(ref.watch(subscriptionRepositoryProvider).fetchAll());

  SubscriptionRepository get _repository =>
      ref.read(subscriptionRepositoryProvider);

  static List<Subscription> _dedupe(List<Subscription> all) {
    final seen = <String>{};
    return List.unmodifiable(all.where((sub) => seen.add(sub.id)));
  }

  void _refresh() {
    state = _dedupe(_repository.fetchAll());
    ref.read(subscriptionDataRevisionProvider.notifier).bump();
  }

  /// Re-reads the repository after changes made outside this notifier
  /// (e.g. remote changes applied by synchronization).
  void reload() => _refresh();

  /// Adds the user's own subscription. Adding from sample mode switches to
  /// personal mode first, so sample data is never mixed with real data.
  ///
  /// Returns the free-limit decision; when it isn't allowed nothing was
  /// saved. It is always allowed while Pro enforcement is off.
  Future<LimitDecision> add(Subscription subscription) => _oneAtATime(() async {
    if (ref.read(dataModeProvider) == DataMode.sample) {
      await ref.read(dataModeProvider.notifier).set(DataMode.personal);
    }
    final decision = _checkLimit(LimitAction.add);
    if (!decision.isAllowed) return decision;
    await _repository.save(subscription);
    _refresh();
    return decision;
  });

  /// Replaces an existing subscription (matched by id).
  ///
  /// When the price, currency or billing cycle changes, the previous terms
  /// are recorded in [Subscription.priceHistory] so earlier months keep the
  /// price that applied then. The stored history always comes from the
  /// existing record, so an edit can never drop it.
  Future<void> update(Subscription subscription) async {
    final previous = byId(subscription.id);
    final next = previous == null
        ? subscription
        : subscription.revisedFrom(previous, _today);
    await _repository.save(next);
    _refresh();
  }

  Future<void> pause(String id) => _change(id, (s) => s.pause(_today));

  /// Resumes a paused subscription. Returns the free-limit decision, like
  /// [add]; when it isn't allowed nothing changed.
  Future<LimitDecision> resume(String id) => _oneAtATime(() async {
    final decision = _checkLimit(LimitAction.resume);
    if (!decision.isAllowed) return decision;
    await _change(id, (s) => s.resume(_today));
    return decision;
  });

  /// Removes a subscription from the user's list.
  ///
  /// When it already counted towards an earlier month it is kept as an
  /// ended record so the spending history does not change
  /// ([DeleteOutcome.ended]); one added this month has no history and is
  /// deleted outright ([DeleteOutcome.removed]).
  Future<DeleteOutcome> delete(String id) async {
    final current = byId(id);
    final monthStart = DateMath.monthStart(_today);
    final DeleteOutcome outcome;
    if (current != null && current.startedOn.isBefore(monthStart)) {
      await _repository.save(current.end(_today));
      outcome = DeleteOutcome.ended;
    } else {
      await _repository.delete(id);
      outcome = DeleteOutcome.removed;
    }
    _refresh();
    return outcome;
  }

  /// Permanently removes an **ended** subscription and the spending history
  /// it carries (dashboard history, Analytics and Insights recompute).
  ///
  /// Uses the repository's normal delete, so an account records one delete
  /// operation and the server keeps its usual tombstone. Returns `false`
  /// (and changes nothing) when [id] isn't an ended subscription of the
  /// current repository: current subscriptions go through [delete] first.
  Future<bool> removeFromHistory(String id) async {
    final repository = _repository;
    final record = repository.fetchEnded().where((sub) => sub.id == id);
    if (record.isEmpty) return false;
    await repository.delete(id);
    _refresh();
    return true;
  }

  DateTime get _today => ref.read(todayProvider);

  /// The free limit, checked against the repository's latest list.
  LimitDecision _checkLimit(LimitAction action) =>
      ref.read(subscriptionLimitGuardProvider)(action, _repository.fetchAll());

  // Adds and resumes run one at a time, so two quick taps can't both pass
  // the free limit on the same list.
  Future<void> _activations = Future.value();

  Future<T> _oneAtATime<T>(Future<T> Function() action) {
    final result = _activations.then((_) => action());
    _activations = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _change(
    String id,
    Subscription Function(Subscription) edit,
  ) async {
    final current = byId(id);
    if (current == null) return;
    await update(edit(current));
  }

  Subscription? byId(String id) {
    for (final sub in state) {
      if (sub.id == id) return sub;
    }
    return null;
  }
}

/// What [SubscriptionsNotifier.delete] did.
enum DeleteOutcome {
  /// Kept as an ended record, because it counted in earlier months.
  ended,

  /// Removed outright (it had no history yet).
  removed,
}

final subscriptionsProvider =
    NotifierProvider<SubscriptionsNotifier, List<Subscription>>(
      SubscriptionsNotifier.new,
    );

/// Removed subscriptions kept only for spending history (see
/// [SubscriptionsNotifier.delete]). Recomputed after every mutation.
final endedSubscriptionsProvider = Provider<List<Subscription>>((ref) {
  ref.watch(subscriptionsProvider);
  return ref.watch(subscriptionRepositoryProvider).fetchEnded();
});

/// Every subscription that can affect spending history: current ones plus
/// ended ones. History calculations (monthly totals of past months) use
/// this; lists, renewals, categories and projections use
/// [subscriptionsProvider].
final subscriptionHistoryProvider = Provider<List<Subscription>>((ref) {
  return List.unmodifiable([
    ...ref.watch(subscriptionsProvider),
    ...ref.watch(endedSubscriptionsProvider),
  ]);
});

/// Subscriptions that are currently charging.
final activeSubscriptionsProvider = Provider<List<Subscription>>((ref) {
  return List.unmodifiable(
    ref.watch(subscriptionsProvider).where((sub) => sub.isActive),
  );
});

/// One subscription by id, or `null` once it has been deleted.
final subscriptionByIdProvider = Provider.family<Subscription?, String>((
  ref,
  id,
) {
  for (final sub in ref.watch(subscriptionsProvider)) {
    if (sub.id == id) return sub;
  }
  return null;
});

/// One ended subscription by id (current repository only), or `null`.
final endedSubscriptionByIdProvider = Provider.family<Subscription?, String>((
  ref,
  id,
) {
  for (final sub in ref.watch(endedSubscriptionsProvider)) {
    if (sub.id == id) return sub;
  }
  return null;
});
