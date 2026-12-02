import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast.dart' show DatabaseException;

import '../../../../core/money/money.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../dashboard/domain/spending_calculator.dart';
import '../../data/insight_state_repository.dart';
import '../../domain/budget_status.dart';
import '../../domain/insight.dart';
import '../../domain/insight_engine.dart';
import '../../domain/insight_feed.dart';
import '../../domain/insight_identity.dart';
import '../../domain/insight_state.dart';

/// The deterministic, offline insight engine.
final insightEngineProvider = Provider<InsightEngine>(
  (ref) => const LocalInsightEngine(),
);

/// Insight state storage for the current identity and data mode:
/// - personal mode: the active identity's sembast database (guest or
///   account), so switching identity switches state with it;
/// - sample mode: a fresh in-memory repository, so nothing done with sample
///   data is ever persisted (or reaches a real identity's state);
/// - no local store (widget tests): in memory.
final insightStateRepositoryProvider = Provider<InsightStateRepository>(
  (ref) => switch (ref.watch(dataModeProvider)) {
    DataMode.sample => InMemoryInsightStateRepository(),
    DataMode.personal =>
      ref.watch(activeLocalStoreProvider)?.insightState ??
          InMemoryInsightStateRepository(),
  },
);

/// Budget, review marks and dismissals for the current identity, plus the
/// actions that change them.
///
/// Every action captures the repository **before** awaiting and publishes
/// the result only if that repository is still the current one. A write
/// that outlives an identity switch therefore lands in the old identity's
/// (now closed) database or is dropped; it can never reach another
/// identity's state.
class InsightStateController extends Notifier<InsightState> {
  @override
  InsightState build() => ref.watch(insightStateRepositoryProvider).state;

  DateTime get _now => ref.read(clockProvider)();

  /// Saves the monthly budget, or returns why [amount] was refused.
  Future<BudgetError?> setBudget(Money amount) async {
    final error = SubscriptionBudget.validate(amount);
    if (error != null) return error;
    final budget = SubscriptionBudget(amount: amount, updatedAt: _now);
    await _run((repo) => repo.saveBudget(budget));
    return null;
  }

  Future<void> removeBudget() => _run((repo) => repo.removeBudget());

  /// Marks a current subscription for review. Unknown or ended ids are
  /// ignored.
  Future<void> markForReview(String subscriptionId) async {
    final exists = ref
        .read(subscriptionsProvider)
        .any((sub) => sub.id == subscriptionId && !sub.isEnded);
    if (!exists) return;
    final now = _now;
    await _run((repo) => repo.markForReview(subscriptionId, now));
  }

  Future<void> clearReview(String subscriptionId) =>
      _run((repo) => repo.clearReview(subscriptionId));

  /// Hides [insight] until its evidence changes or its priority rises.
  Future<void> dismiss(Insight insight) {
    final now = _now;
    return _run((repo) => repo.dismiss(insight, now));
  }

  Future<void> restore(String insightId) =>
      _run((repo) => repo.restore(insightId));

  /// Tidies stored state against [generated] insights (see
  /// [InsightHousekeeping]). The caller supplies the inputs: this
  /// controller must not read providers derived from its own state.
  Future<void> reconcile({
    required List<Insight> generated,
    required DateTime today,
    required Set<String> currentSubscriptionIds,
  }) => _run(
    (repo) => repo.reconcile(
      generated,
      today,
      currentSubscriptionIds: currentSubscriptionIds,
    ),
  );

  Future<void> _run(
    Future<void> Function(InsightStateRepository) action,
  ) async {
    final repo = ref.read(insightStateRepositoryProvider);
    try {
      await action(repo);
    } on DatabaseException {
      // The identity's database was closed by a switch or erase while the
      // write was pending; the new identity is untouched.
      return;
    }
    if (!ref.mounted) return;
    if (identical(repo, ref.read(insightStateRepositoryProvider))) {
      state = repo.state;
    }
  }
}

final insightStateControllerProvider =
    NotifierProvider<InsightStateController, InsightState>(
      InsightStateController.new,
    );

/// The monthly budget of the current identity, if set.
final subscriptionBudgetProvider = Provider<SubscriptionBudget?>(
  (ref) => ref.watch(insightStateControllerProvider.select((s) => s.budget)),
);

/// Subscriptions the current identity marked for review.
final reviewedSubscriptionIdsProvider = Provider<Set<String>>(
  (ref) => ref
      .watch(insightStateControllerProvider.select((s) => s.reviews))
      .keys
      .toSet(),
);

/// **Every** eligible ranked insight for the current data, before
/// dismissals and before the visible limit (see [insightFeedProvider]).
///
/// Recomputes when subscriptions, history, the date, the display currency
/// or exchange rates (through the converter), review marks, the budget or
/// the data mode change. Every figure comes from the engine's existing
/// calculators.
final generatedInsightsProvider = Provider<List<Insight>>((ref) {
  final converter = ref.watch(moneyConverterProvider);
  final reviews = ref.watch(
    insightStateControllerProvider.select((s) => s.reviews),
  );
  final budget = ref.watch(subscriptionBudgetProvider);
  return ref
      .watch(insightEngineProvider)
      .generate(
        InsightInput(
          subscriptions: ref.watch(subscriptionsProvider),
          history: ref.watch(subscriptionHistoryProvider),
          today: ref.watch(todayProvider),
          converter: converter,
          rateStateKey: InsightIdentity.rateStateKey(converter.rateState),
          reviewedSubscriptionIds: reviews.keys.toSet(),
          budget: budget,
          isSample: ref.watch(dataModeProvider) == DataMode.sample,
        ),
        limit: null,
      );
});

/// Current monthly recurring spending against the budget (the same
/// spending total as the dashboard hero).
final budgetStatusProvider = Provider<BudgetStatus>((ref) {
  final converter = ref.watch(moneyConverterProvider);
  return BudgetCalculator.status(
    budget: ref.watch(subscriptionBudgetProvider),
    spending: SpendingCalculator.totalForMonth(
      ref.watch(subscriptionHistoryProvider),
      ref.watch(todayProvider),
      converter,
    ),
    converter: converter,
  );
});

/// Runs housekeeping after insights are recomputed (stale and obsolete
/// dismissals, review marks of removed subscriptions). Scheduled in a
/// microtask so it never writes during a build.
final insightHousekeepingProvider = Provider<void>((ref) {
  ref.listen<List<Insight>>(generatedInsightsProvider, (_, _) {
    scheduleMicrotask(() {
      if (!ref.mounted) return;
      // Read everything now, from one consistent provider state.
      final generated = ref.read(generatedInsightsProvider);
      final today = ref.read(todayProvider);
      final ids = {for (final sub in ref.read(subscriptionsProvider)) sub.id};
      unawaited(
        ref
            .read(insightStateControllerProvider.notifier)
            .reconcile(
              generated: generated,
              today: today,
              currentSubscriptionIds: ids,
            )
            // Housekeeping is best effort: a storage failure must never
            // stop insights from rendering, and the next recomputation
            // tries again.
            .catchError((Object _) {}),
      );
    });
  }, fireImmediately: true);
});

/// What the user sees: eligible insights minus dismissed ones, limited to
/// [InsightFeed.maxVisible] after filtering.
final insightFeedProvider = Provider<InsightFeed>((ref) {
  ref.watch(insightHousekeepingProvider);
  return InsightFeed.compose(
    ref.watch(generatedInsightsProvider),
    ref.watch(insightStateControllerProvider.select((s) => s.dismissals)),
  );
});
