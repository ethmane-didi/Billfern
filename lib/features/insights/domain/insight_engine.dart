import 'package:flutter/foundation.dart';

import '../../../core/money/currency_converter.dart';
import '../../../core/money/money.dart';
import '../../../core/utils/date_math.dart';
import '../../../shared/models/subscription.dart';
import '../../analytics/domain/smart_suggestion_engine.dart';
import '../../dashboard/domain/dashboard_models.dart';
import '../../dashboard/domain/spending_calculator.dart';
import 'insight.dart';
import 'insight_evidence.dart';
import 'insight_identity.dart';
import 'insight_math.dart';
import 'insight_state.dart';
import 'insight_ranking.dart';
import 'insight_rules/budget_rule.dart';
import 'insight_rules/price_change_rule.dart';
import 'insight_rules/renewal_rules.dart';
import 'insight_rules/spending_growth_rule.dart';
import 'insight_rules/suggestion_rules.dart';

/// Everything the insight rules may look at. All of it is local.
@immutable
class InsightInput {
  const InsightInput({
    required this.subscriptions,
    required this.history,
    required this.today,
    required this.converter,
    required this.rateStateKey,
    this.reviewedSubscriptionIds = const {},
    this.budget,
    this.isSample = false,
  });

  /// Current subscriptions (active and paused), as from
  /// `subscriptionsProvider`.
  final List<Subscription> subscriptions;

  /// Current plus ended subscriptions, as from `subscriptionHistoryProvider`.
  final List<Subscription> history;

  final DateTime today;
  final MoneyConverter converter;

  /// `InsightIdentity.rateStateKey` of the converter's rate state.
  final String rateStateKey;

  /// Subscriptions the user marked for review (identity-scoped state,
  /// stored in milestone A2).
  final Set<String> reviewedSubscriptionIds;

  /// The identity's monthly budget, if set (stored in milestone A2).
  final SubscriptionBudget? budget;

  final bool isSample;
}

/// Shared, precomputed figures for the rules.
class InsightContext {
  InsightContext(this.input)
    : today = DateMath.dateOnly(input.today),
      monthlyTotal = SpendingCalculator.totalForMonth(
        input.history,
        input.today,
        input.converter,
      );

  final InsightInput input;
  final DateTime today;

  /// Current monthly recurring spending: the dashboard hero total.
  final ConvertedTotal monthlyTotal;

  MoneyConverter get converter => input.converter;
  String get displayCurrency => input.converter.targetCurrency;

  /// Shares of monthly spending are only meaningful when every subscription
  /// could be converted and the total isn't zero.
  bool get sharesAreReliable =>
      monthlyTotal.excludedCount == 0 && !monthlyTotal.total.isZero;

  /// The share of [convertedAmount] in monthly spending, in basis points, or
  /// `null` when shares aren't reliable.
  int? shareOfMonthly(Money? convertedAmount) {
    if (!sharesAreReliable || convertedAmount == null) return null;
    return InsightMath.shareOf(convertedAmount, monthlyTotal.total);
  }
}

/// An insight before ranking: the rule supplies the facts, the engine
/// assigns priority, id and fingerprint.
@immutable
class InsightDraft {
  const InsightDraft({
    required this.kind,
    required this.evidence,
    required this.subscriptions,
    this.scope,
    this.validUntil,
    this.extraFingerprint = const [],
    this.idSubscriptionIds,
  });

  final InsightKind kind;
  final InsightEvidence evidence;

  /// Subscriptions the insight is about.
  final List<Subscription> subscriptions;

  /// Part of the stable id (e.g. the renewal date).
  final String? scope;

  final DateTime? validUntil;

  /// Evidence facts beyond the subscriptions themselves.
  final List<String> extraFingerprint;

  /// Ids used for the stable id when they differ from [subscriptions]
  /// (spending growth uses none, so its id survives driver changes).
  final List<String>? idSubscriptionIds;
}

/// Produces ranked insights from local data.
abstract interface class InsightEngine {
  /// Ranked insights, at most [limit] (`null` = every eligible insight).
  ///
  /// Callers that apply dismissals ask for every eligible insight and limit
  /// what they display afterwards, so dismissed insights never take a
  /// visible slot and dismissals of lower-ranked insights are not forgotten.
  List<Insight> generate(InsightInput input, {int? limit});
}

/// The deterministic, offline insight engine.
///
/// It **extends** Phase 4 rather than duplicating it: duplicate, overlap,
/// annual-renewal and largest-subscription insights come from
/// [RuleBasedSuggestionEngine]; new rules cover price and terms changes,
/// high-cost renewals, renewal clusters, review reminders and spending
/// growth. Every figure comes from `SpendingCalculator`,
/// `AnalyticsCalculator` and `Money`.
///
/// Pipeline: rules → priority, id and fingerprint → drop expired → merge
/// renewal insights for the same payment → rank → one per (kind,
/// subscription set) → at most `limit` ([maxInsights] by default).
class LocalInsightEngine implements InsightEngine {
  const LocalInsightEngine({
    this.suggestions = const RuleBasedSuggestionEngine(),
  });

  /// The most insights shown at once.
  static const int maxInsights = 20;

  final SmartSuggestionEngine suggestions;

  @override
  List<Insight> generate(InsightInput input, {int? limit = maxInsights}) {
    final context = InsightContext(input);
    final drafts = <InsightDraft>[
      ...SuggestionRules.drafts(context, suggestions),
      ...PriceChangeRule.drafts(context),
      ...RenewalRules.highCostRenewals(context),
      ...RenewalRules.cluster(context),
      ...RenewalRules.reviewReminders(context),
      ...SpendingGrowthRule.drafts(context),
      ...BudgetRule.drafts(context),
    ];

    final built = [
      for (final draft in drafts)
        if (!_isExpired(draft, context.today)) _build(draft, context),
    ];
    final ranked = InsightRanking.sorted(_mergeRenewals(built));

    final seen = <String>{};
    final result = <Insight>[];
    for (final insight in ranked) {
      final sorted = [...insight.subscriptionIds]..sort();
      if (!seen.add('${insight.kind.name}:${sorted.join(',')}')) continue;
      result.add(insight);
      if (limit != null && result.length >= limit) break;
    }
    return result;
  }

  static bool _isExpired(InsightDraft draft, DateTime today) {
    final until = draft.validUntil;
    return until != null && today.isAfter(DateMath.dateOnly(until));
  }

  Insight _build(InsightDraft draft, InsightContext context) {
    final ids = [for (final sub in draft.subscriptions) sub.id];
    return Insight(
      id: InsightIdentity.id(
        draft.kind,
        draft.idSubscriptionIds ?? ids,
        draft.scope,
      ),
      kind: draft.kind,
      priority: InsightPriorities.of(draft.kind, draft.evidence, context.today),
      evidence: draft.evidence,
      subscriptionIds: ids,
      fingerprint: InsightIdentity.fingerprint([
        draft.kind.name,
        ?draft.scope,
        for (final sub in draft.subscriptions)
          InsightIdentity.subscriptionKey(sub),
        ...draft.extraFingerprint,
        context.displayCurrency,
        context.input.rateStateKey,
      ]),
      validUntil: draft.validUntil == null
          ? null
          : DateMath.dateOnly(draft.validUntil!),
      isSample: context.input.isSample,
    );
  }

  /// Renewal insights about the **same payment** (subscription and date)
  /// are merged into the highest-priority one, so a high-cost annual renewal
  /// the user also marked for review appears once.
  static const List<InsightKind> _renewalPreference = [
    InsightKind.upcomingHighCostRenewal,
    InsightKind.annualRenewal,
    InsightKind.reviewReminder,
  ];

  static List<Insight> _mergeRenewals(List<Insight> insights) {
    final best = <String, Insight>{};
    final others = <Insight>[];
    for (final insight in insights) {
      final evidence = insight.evidence;
      if (evidence is! RenewalEvidence) {
        others.add(insight);
        continue;
      }
      final key =
          '${evidence.subscription.id}@'
          '${InsightIdentity.dateKey(evidence.date)}';
      final current = best[key];
      if (current == null || _beats(insight, current)) best[key] = insight;
    }
    return [...others, ...best.values];
  }

  static bool _beats(Insight a, Insight b) {
    if (a.priority != b.priority) return a.priority.index > b.priority.index;
    return _renewalPreference.indexOf(a.kind) <
        _renewalPreference.indexOf(b.kind);
  }
}
