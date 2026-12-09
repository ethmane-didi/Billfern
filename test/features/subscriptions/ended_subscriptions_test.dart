import 'package:billfern/core/money/currency_converter.dart';
import 'package:billfern/core/money/exchange_rate_repository.dart';
import 'package:billfern/core/money/exchange_rates.dart';
import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:billfern/features/membership/domain/subscription_limit.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/subscriptions/domain/subscription_history_summary.dart';
import 'package:billfern/features/subscriptions/domain/subscription_list_query.dart';
import 'package:billfern/features/subscriptions/presentation/providers/subscription_list_providers.dart';
import 'package:billfern/features/subscriptions/presentation/screens/subscription_details_screen.dart';
import 'package:billfern/shared/data/app_preference_store.dart';
import 'package:billfern/shared/data/subscription_repository.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixed_clock.dart';

// The fixed clock is Tue 24 Nov 2026.
Subscription _sub(
  String id, {
  int price = 1000,
  String currency = 'USD',
  DateTime? startedOn,
  DateTime? endedOn,
  SubscriptionStatus status = SubscriptionStatus.active,
  DateTime? pausedOn,
  List<PausePeriod> pauses = const [],
  List<PriceRevision> revisions = const [],
  SubscriptionCategory category = SubscriptionCategory.productivity,
}) => Subscription(
  id: id,
  name: id,
  plan: '',
  priceMinor: price,
  currencyCode: currency,
  billingCycle: BillingCycle.monthly,
  category: category,
  startedOn: startedOn ?? DateTime(2026, 1, 15),
  billingAnchor: DateTime(2026, 12, 15),
  status: status,
  pausedOn: pausedOn,
  pauseHistory: pauses,
  priceHistory: revisions,
  endedOn: endedOn,
);

MoneyConverter _converter() => MoneyConverter(
  targetCurrency: 'USD',
  rateState: RatesAvailable(
    MockExchangeRateSource(asOf: DateTime(2026, 11, 24)).snapshot(),
  ),
);

({ProviderContainer container, InMemorySubscriptionRepository repository})
_setup(List<Subscription> seed, {DataMode mode = DataMode.personal}) {
  final repository = InMemorySubscriptionRepository(seed);
  final container = ProviderContainer(
    overrides: [
      ...baseTestOverrides,
      personalSubscriptionRepositoryProvider.overrideWithValue(repository),
      appPreferenceStoreProvider.overrideWithValue(
        InMemoryAppPreferenceStore({
          PreferenceKeys.dataMode: mode.name,
          PreferenceKeys.onboardingCompleted: 'true',
        }),
      ),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, repository: repository);
}

void main() {
  final today = DateTime(2026, 11, 24);

  group('SubscriptionHistorySummary', () {
    test('counts the months an ended subscription counted in', () {
      final summary = SubscriptionHistorySummary.of(
        _sub('a', startedOn: DateTime(2026, 3, 10), endedOn: today),
        today: today,
      );
      expect(summary.countedMonths, 8); // March to October
      expect(summary.firstMonth, DateTime(2026, 3));
      expect(summary.lastMonth, DateTime(2026, 10));
      expect(summary.estimatedTotals, [const Money(8000, 'USD')]);
    });

    test('a month ended on its last day still counts until then', () {
      final endedOnFirst = SubscriptionHistorySummary.of(
        _sub(
          'a',
          startedOn: DateTime(2026, 1, 1),
          endedOn: DateTime(2026, 4, 1),
        ),
        today: today,
      );
      expect(endedOnFirst.lastMonth, DateTime(2026, 3));
      expect(endedOnFirst.countedMonths, 3);
    });

    test('paused months are not counted', () {
      final summary = SubscriptionHistorySummary.of(
        _sub(
          'a',
          startedOn: DateTime(2026, 1, 1),
          endedOn: DateTime(2026, 7, 1),
          pauses: [
            PausePeriod(
              from: DateTime(2026, 3, 10),
              until: DateTime(2026, 5, 5),
            ),
          ],
        ),
        today: today,
      );
      // January, February, May, June (March and April paused on their last
      // day).
      expect(summary.countedMonths, 4);
      expect(summary.estimatedTotals, [const Money(4000, 'USD')]);
    });

    test('a currency change gives separate totals, never mixed', () {
      final summary = SubscriptionHistorySummary.of(
        _sub(
          'a',
          price: 9900,
          currency: 'NOK',
          startedOn: DateTime(2026, 1, 1),
          endedOn: DateTime(2026, 5, 1),
          revisions: [
            PriceRevision(
              until: DateTime(2026, 3, 1),
              priceMinor: 1000,
              currencyCode: 'USD',
              billingCycle: BillingCycle.monthly,
            ),
          ],
        ),
        today: today,
      );
      expect(summary.estimatedTotals, [
        const Money(2000, 'USD'),
        const Money(19800, 'NOK'),
      ]);
      expect(
        EndedCopy.estimatedTotal(summary),
        allOf(contains(r'$20.00'), contains(' + ')),
      );
    });

    test('nothing counted gives no history', () {
      final summary = SubscriptionHistorySummary.of(
        _sub('a', startedOn: DateTime(2026, 11, 2), endedOn: today),
        today: today,
      );
      expect(summary.hasHistory, isFalse);
      expect(EndedCopy.countedMonths(summary), 'No months of spending');
      expect(EndedCopy.monthRange(summary), isNull);
    });
  });

  group('status filters', () {
    final subs = [
      _sub('active'),
      _sub(
        'paused',
        status: SubscriptionStatus.paused,
        pausedOn: DateTime(2026, 10, 1),
      ),
      _sub('old', endedOn: DateTime(2026, 6, 1)),
      _sub('older', endedOn: DateTime(2026, 4, 1)),
    ];

    List<String> ids(StatusFilter status) => [
      for (final sub in SubscriptionListQuery(
        status: status,
      ).apply(subs, converter: _converter(), today: today))
        sub.id,
    ];

    test('All is current only; Ended holds ended records', () {
      expect(ids(StatusFilter.all), ['active', 'paused']);
      expect(ids(StatusFilter.active), ['active']);
      expect(ids(StatusFilter.paused), ['paused']);
      expect(ids(StatusFilter.ended), ['old', 'older']); // most recent first
    });

    test('an ended record that was paused is ended, not paused', () {
      final endedWhilePaused = _sub(
        'x',
        status: SubscriptionStatus.paused,
        pausedOn: DateTime(2026, 2, 1),
        endedOn: DateTime(2026, 3, 1),
      );
      expect(StatusFilter.paused.matches(endedWhilePaused), isFalse);
      expect(StatusFilter.ended.matches(endedWhilePaused), isTrue);
      expect(StatusFilter.all.matches(endedWhilePaused), isFalse);
    });
  });

  group('notifier and providers', () {
    test('delete reports whether the record moved to Ended', () async {
      final s = _setup([
        _sub('old', startedOn: DateTime(2026, 2, 1)),
        _sub('new', startedOn: DateTime(2026, 11, 3)),
      ]);
      final notifier = s.container.read(subscriptionsProvider.notifier);
      expect(await notifier.delete('old'), DeleteOutcome.ended);
      expect(await notifier.delete('new'), DeleteOutcome.removed);
      expect(s.repository.fetchEnded().single.id, 'old');
    });

    test('counts and lists include Ended; categories follow the filter', () {
      final s = _setup([
        _sub('a'),
        _sub(
          'gone',
          endedOn: DateTime(2026, 6, 1),
          category: SubscriptionCategory.music,
        ),
      ]);
      final c = s.container;
      expect(c.read(statusCountsProvider)[StatusFilter.all], 1);
      expect(c.read(statusCountsProvider)[StatusFilter.ended], 1);
      expect(c.read(filteredSubscriptionsProvider).map((x) => x.id), ['a']);
      expect(c.read(usedCategoriesProvider), [
        SubscriptionCategory.productivity,
      ]);

      c
          .read(subscriptionListQueryProvider.notifier)
          .setStatus(StatusFilter.ended);
      expect(c.read(filteredSubscriptionsProvider).map((x) => x.id), ['gone']);
      expect(c.read(usedCategoriesProvider), [SubscriptionCategory.music]);
      expect(c.read(endedSubscriptionByIdProvider('gone'))?.id, 'gone');
      expect(c.read(endedSubscriptionByIdProvider('a')), isNull);
    });

    test('remove from history recomputes the history everywhere', () async {
      final s = _setup([
        _sub('keep', price: 1000),
        _sub('gone', price: 500, endedOn: DateTime(2026, 9, 1)),
      ]);
      final c = s.container;
      final before = c.read(spendingHistoryProvider).map((m) => m.total);
      expect(before.first, const Money(1500, 'USD'));

      final removed = await c
          .read(subscriptionsProvider.notifier)
          .removeFromHistory('gone');

      expect(removed, isTrue);
      expect(s.repository.fetchEnded(), isEmpty);
      expect(c.read(endedSubscriptionsProvider), isEmpty);
      expect(c.read(subscriptionHistoryProvider).map((x) => x.id), ['keep']);
      final after = c.read(spendingHistoryProvider).map((m) => m.total);
      expect(after.every((total) => total == const Money(1000, 'USD')), isTrue);
      // Current figures never included it.
      expect(
        c.read(spendingSummaryProvider).monthlyTotal,
        const Money(1000, 'USD'),
      );
    });

    test('remove from history refuses current and unknown ids', () async {
      final s = _setup([_sub('current')]);
      final notifier = s.container.read(subscriptionsProvider.notifier);
      expect(await notifier.removeFromHistory('current'), isFalse);
      expect(await notifier.removeFromHistory('missing'), isFalse);
      expect(s.repository.fetchAll().single.id, 'current');
    });

    test('in sample mode the personal records are never touched', () async {
      final s = _setup([
        _sub('mine', endedOn: DateTime(2026, 6, 1)),
      ], mode: DataMode.sample);
      final notifier = s.container.read(subscriptionsProvider.notifier);
      expect(await notifier.removeFromHistory('mine'), isFalse);
      expect(s.repository.fetchEnded().single.id, 'mine');
    });

    test('ended subscriptions never count towards the active limit', () {
      final s = _setup([
        for (var i = 0; i < 4; i++) _sub('a$i'),
        for (var i = 0; i < 3; i++) _sub('e$i', endedOn: DateTime(2026, 6, 1)),
      ]);
      final decision = s.container.read(
        subscriptionLimitProvider(LimitAction.add),
      );
      expect(decision.activeCount, 4);
    });

    test('removal wording names the months and where it applies', () {
      final summary = SubscriptionHistorySummary.of(
        _sub('a', startedOn: DateTime(2026, 3, 10), endedOn: today),
        today: today,
      );
      final signedIn = EndedCopy.removeConsequences(
        summary,
        sample: false,
        signedIn: true,
      );
      expect(signedIn, contains('8 months of estimated spending'));
      expect(signedIn, contains('(Mar 2026 – Oct 2026)'));
      expect(signedIn, contains('other devices'));
      expect(signedIn, contains("can't be undone"));
      expect(
        EndedCopy.removeConsequences(summary, sample: false, signedIn: false),
        contains('removed from this device'),
      );
      expect(
        EndedCopy.removeConsequences(summary, sample: true, signedIn: false),
        contains('Sample data changes are discarded'),
      );
    });
  });
}
