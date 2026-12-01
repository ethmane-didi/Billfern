import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../domain/insight.dart';
import '../../domain/insight_evidence.dart';
import '../../domain/savings_scenario.dart';
import 'insight_providers.dart';

/// Where an insight stands for the user right now.
enum InsightVisibility { visible, dismissed }

/// One insight by id, from every eligible insight of the **current**
/// identity, or `null` when it no longer exists (expired, evidence gone, or
/// another identity is active).
final insightByIdProvider =
    Provider.family<({Insight insight, InsightVisibility visibility})?, String>(
      (ref, id) {
        final feed = ref.watch(insightFeedProvider);
        for (final insight in feed.dismissed) {
          if (insight.id == id) {
            return (insight: insight, visibility: InsightVisibility.dismissed);
          }
        }
        for (final insight in ref.watch(generatedInsightsProvider)) {
          if (insight.id == id) {
            return (insight: insight, visibility: InsightVisibility.visible);
          }
        }
        return null;
      },
    );

/// The subscriptions a savings scenario starts from for [insight]: the ones
/// the existing evidence already assumes could go. Never modifies anything.
List<ScenarioSelection> scenarioSelectionsFor(Insight insight) =>
    switch (insight.evidence) {
      OverlapEvidence(:final cancel) => [
        for (final sub in cancel) ScenarioSelection.cancel(sub.id),
      ],
      LargestSubscriptionEvidence(:final subscription) ||
      RenewalEvidence(:final subscription) ||
      PriceChangeEvidence(
        :final subscription,
      ) => [ScenarioSelection.cancel(subscription.id)],
      _ => const [],
    };

/// Whether [insight] has a meaningful savings scenario.
bool offersScenario(Insight insight) =>
    scenarioSelectionsFor(insight).isNotEmpty;

/// The selections a savings scenario is computed for. Value equality, so
/// the same choices reuse the same computed scenario.
@immutable
class ScenarioRequest {
  ScenarioRequest(List<ScenarioSelection> selections)
    : selections = List.unmodifiable(selections);

  final List<ScenarioSelection> selections;

  @override
  bool operator ==(Object other) =>
      other is ScenarioRequest &&
      other.selections.length == selections.length &&
      [
        for (var i = 0; i < selections.length; i++)
          other.selections[i] == selections[i],
      ].every((same) => same);

  @override
  int get hashCode => Object.hashAll(selections);
}

/// The hypothetical scenario for [ScenarioRequest], from
/// `SavingsScenarioCalculator` (no calculation happens in widgets). It
/// follows the current identity's subscriptions, so selections that don't
/// belong to it are reported as skipped, never computed.
final savingsScenarioProvider = Provider.autoDispose
    .family<SavingsScenario, ScenarioRequest>(
      (ref, request) => SavingsScenarioCalculator.calculate(
        subscriptions: ref.watch(subscriptionsProvider),
        history: ref.watch(subscriptionHistoryProvider),
        selections: request.selections,
        today: ref.watch(todayProvider),
        converter: ref.watch(moneyConverterProvider),
      ),
    );

/// The overview's featured scenario: the highest-ranked visible overlap or
/// largest-subscription insight, with the cancellations its evidence
/// assumes. `null` when there is none.
final featuredSavingsProvider =
    Provider<({Insight insight, SavingsScenario scenario})?>((ref) {
      for (final insight in ref.watch(insightFeedProvider).visible) {
        final evidence = insight.evidence;
        if (evidence is! OverlapEvidence &&
            evidence is! LargestSubscriptionEvidence) {
          continue;
        }
        return (
          insight: insight,
          scenario: SavingsScenarioCalculator.calculate(
            subscriptions: ref.watch(subscriptionsProvider),
            history: ref.watch(subscriptionHistoryProvider),
            selections: scenarioSelectionsFor(insight),
            today: ref.watch(todayProvider),
            converter: ref.watch(moneyConverterProvider),
          ),
        );
      }
      return null;
    });

/// What the dashboard preview shows: the top-ranked visible insight of the
/// current identity (`null` when none) and how many insights are visible.
///
/// Built from selected fields of [insightFeedProvider], so the card rebuilds
/// only when the top insight or the count changes, not on every
/// recomputation.
typedef InsightPreview = ({Insight? top, int visibleCount});

final insightPreviewProvider = Provider<InsightPreview>((ref) {
  final top = ref.watch(
    insightFeedProvider.select((feed) => feed.visible.firstOrNull),
  );
  final count = ref.watch(
    insightFeedProvider.select((feed) => feed.visible.length),
  );
  return (top: top, visibleCount: count);
});
