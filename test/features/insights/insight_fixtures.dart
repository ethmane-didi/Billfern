import 'package:billfern/core/money/currency_converter.dart';
import 'package:billfern/core/money/exchange_rate_repository.dart';
import 'package:billfern/core/money/exchange_rates.dart';
import 'package:billfern/features/insights/domain/insight.dart';
import 'package:billfern/features/insights/domain/insight_engine.dart';
import 'package:billfern/features/insights/domain/insight_identity.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';

/// Tue 24 Nov 2026, matching `test/helpers/fixed_clock.dart`.
final DateTime today = DateTime(2026, 11, 24);

final ExchangeRateState mockRates = RatesAvailable(
  MockExchangeRateSource(asOf: today).snapshot(),
);

final MoneyConverter usd = MoneyConverter(
  targetCurrency: 'USD',
  rateState: mockRates,
);

Subscription sub(
  String id,
  int priceMinor, {
  String? name,
  String? catalogId,
  String currency = 'USD',
  SubscriptionCategory category = SubscriptionCategory.productivity,
  BillingCycle cycle = BillingCycle.monthly,
  DateTime? startedOn,
  DateTime? anchor,
  DateTime? pausedOn,
  DateTime? endedOn,
  List<PriceRevision> priceHistory = const [],
  List<PausePeriod> pauseHistory = const [],
}) => Subscription(
  id: id,
  name: name ?? id,
  plan: '',
  priceMinor: priceMinor,
  currencyCode: currency,
  billingCycle: cycle,
  category: category,
  startedOn: startedOn ?? DateTime(2026, 1, 1),
  billingAnchor: anchor,
  catalogId: catalogId,
  status: pausedOn == null
      ? SubscriptionStatus.active
      : SubscriptionStatus.paused,
  pausedOn: pausedOn,
  endedOn: endedOn,
  priceHistory: priceHistory,
  pauseHistory: pauseHistory,
);

/// Runs the local engine. [history] defaults to [subs] (no ended records).
List<Insight> generate(
  List<Subscription> subs, {
  List<Subscription>? history,
  DateTime? on,
  MoneyConverter? converter,
  Set<String> reviewed = const {},
  bool isSample = false,
}) {
  final conv = converter ?? usd;
  return const LocalInsightEngine().generate(
    InsightInput(
      subscriptions: subs,
      history: history ?? subs,
      today: on ?? today,
      converter: conv,
      rateStateKey: InsightIdentity.rateStateKey(conv.rateState),
      reviewedSubscriptionIds: reviewed,
      isSample: isSample,
    ),
  );
}

Iterable<Insight> ofKind(List<Insight> insights, InsightKind kind) =>
    insights.where((insight) => insight.kind == kind);
