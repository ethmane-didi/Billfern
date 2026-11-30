import 'package:sembast/sembast.dart';

import '../../../core/money/money.dart';
import '../../../shared/data/subscription_repository.dart';
import '../domain/insight.dart';
import '../domain/insight_feed.dart';
import '../domain/insight_state.dart';

/// Insight state for one identity: budget, review marks and dismissals.
///
/// Like `SubscriptionRepository`, [state] is a synchronous in-memory
/// snapshot and every change writes through.
abstract interface class InsightStateRepository {
  InsightState get state;

  Future<void> saveBudget(SubscriptionBudget budget);
  Future<void> removeBudget();

  Future<void> markForReview(String subscriptionId, DateTime now);
  Future<void> clearReview(String subscriptionId);

  Future<void> dismiss(Insight insight, DateTime now);
  Future<void> restore(String insightId);

  /// Applies [InsightHousekeeping] for [generated] insights.
  /// [currentSubscriptionIds] is ignored by repositories that know their own
  /// identity's subscriptions (the sembast one), so review marks are only
  /// ever checked against the same identity's data.
  Future<void> reconcile(
    List<Insight> generated,
    DateTime today, {
    required Set<String> currentSubscriptionIds,
  });
}

/// Holds state in memory only: sample mode (never persisted) and widget
/// tests without a local store.
class InMemoryInsightStateRepository implements InsightStateRepository {
  InMemoryInsightStateRepository([InsightState initial = InsightState.empty])
    : _state = initial;

  InsightState _state;

  @override
  InsightState get state => _state;

  @override
  Future<void> saveBudget(SubscriptionBudget budget) async =>
      _state = _state.copyWith(budget: budget);

  @override
  Future<void> removeBudget() async =>
      _state = _state.copyWith(clearBudget: true);

  @override
  Future<void> markForReview(String subscriptionId, DateTime now) async =>
      _state = _state.copyWith(
        reviews: {
          ..._state.reviews,
          subscriptionId: ReviewMark(
            subscriptionId: subscriptionId,
            markedAt: now,
          ),
        },
      );

  @override
  Future<void> clearReview(String subscriptionId) async => _state = _state
      .copyWith(reviews: {..._state.reviews}..remove(subscriptionId));

  @override
  Future<void> dismiss(Insight insight, DateTime now) async =>
      _state = _state.copyWith(
        dismissals: {
          ..._state.dismissals,
          insight.id: InsightStateCodec.dismissalFor(insight, now),
        },
      );

  @override
  Future<void> restore(String insightId) async => _state = _state.copyWith(
    dismissals: {..._state.dismissals}..remove(insightId),
  );

  @override
  Future<void> reconcile(
    List<Insight> generated,
    DateTime today, {
    required Set<String> currentSubscriptionIds,
  }) async {
    final plan = InsightHousekeeping.plan(
      generated: generated,
      state: _state,
      today: today,
      currentSubscriptionIds: currentSubscriptionIds,
    );
    if (plan.isEmpty) return;
    _state = InsightStateCodec.apply(_state, plan);
  }
}

/// Stores insight state in the identity's own sembast database (the same
/// file as its subscriptions), so isolation, erase and account deletion
/// follow the Phase 5 rules automatically. Nothing here is synced.
class SembastInsightStateRepository implements InsightStateRepository {
  SembastInsightStateRepository._(
    this._database,
    this._subscriptions,
    this._state,
  );

  static final StoreRef<String, Map<String, Object?>> budgetStore =
      stringMapStoreFactory.store('insight_budget');
  static final StoreRef<String, Map<String, Object?>> reviewStore =
      stringMapStoreFactory.store('insight_reviews');
  static final StoreRef<String, Map<String, Object?>> dismissalStore =
      stringMapStoreFactory.store('insight_dismissals');

  static const String _budgetKey = 'budget';

  final Database _database;
  final SembastSubscriptionRepository _subscriptions;
  InsightState _state;

  /// Loads the stored state once. Corrupt records are skipped, never
  /// deleted.
  static Future<SembastInsightStateRepository> open(
    Database database,
    SembastSubscriptionRepository subscriptions,
  ) async {
    final budgetRecord = await budgetStore.record(_budgetKey).get(database);
    final reviews = <String, ReviewMark>{};
    for (final record in await reviewStore.find(database)) {
      final mark = InsightStateCodec.reviewFromMap(record.value);
      if (mark != null) reviews[mark.subscriptionId] = mark;
    }
    final dismissals = <String, InsightDismissal>{};
    for (final record in await dismissalStore.find(database)) {
      final dismissal = InsightStateCodec.dismissalFromMap(record.value);
      if (dismissal != null) dismissals[dismissal.insightId] = dismissal;
    }
    return SembastInsightStateRepository._(
      database,
      subscriptions,
      InsightState(
        budget: budgetRecord == null
            ? null
            : InsightStateCodec.budgetFromMap(budgetRecord),
        reviews: Map.unmodifiable(reviews),
        dismissals: Map.unmodifiable(dismissals),
      ),
    );
  }

  @override
  InsightState get state => _state;

  @override
  Future<void> saveBudget(SubscriptionBudget budget) async {
    await budgetStore
        .record(_budgetKey)
        .put(_database, InsightStateCodec.budgetToMap(budget));
    _state = _state.copyWith(budget: budget);
  }

  @override
  Future<void> removeBudget() async {
    await budgetStore.record(_budgetKey).delete(_database);
    _state = _state.copyWith(clearBudget: true);
  }

  @override
  Future<void> markForReview(String subscriptionId, DateTime now) async {
    final mark = ReviewMark(subscriptionId: subscriptionId, markedAt: now);
    await reviewStore
        .record(subscriptionId)
        .put(_database, InsightStateCodec.reviewToMap(mark));
    _state = _state.copyWith(
      reviews: Map.unmodifiable({..._state.reviews, subscriptionId: mark}),
    );
  }

  @override
  Future<void> clearReview(String subscriptionId) async {
    await reviewStore.record(subscriptionId).delete(_database);
    _state = _state.copyWith(
      reviews: Map.unmodifiable({..._state.reviews}..remove(subscriptionId)),
    );
  }

  @override
  Future<void> dismiss(Insight insight, DateTime now) async {
    final dismissal = InsightStateCodec.dismissalFor(insight, now);
    await dismissalStore
        .record(insight.id)
        .put(_database, InsightStateCodec.dismissalToMap(dismissal));
    _state = _state.copyWith(
      dismissals: Map.unmodifiable({
        ..._state.dismissals,
        insight.id: dismissal,
      }),
    );
  }

  @override
  Future<void> restore(String insightId) async {
    await dismissalStore.record(insightId).delete(_database);
    _state = _state.copyWith(
      dismissals: Map.unmodifiable({..._state.dismissals}..remove(insightId)),
    );
  }

  @override
  Future<void> reconcile(
    List<Insight> generated,
    DateTime today, {
    required Set<String> currentSubscriptionIds,
  }) async {
    // Review marks are checked against THIS identity's subscriptions, never
    // against whatever the caller happens to hold.
    final plan = InsightHousekeeping.plan(
      generated: generated,
      state: _state,
      today: today,
      currentSubscriptionIds: {
        for (final sub in _subscriptions.fetchAll()) sub.id,
      },
    );
    if (plan.isEmpty) return;
    await _database.transaction((txn) async {
      for (final dismissal in plan.touchDismissals) {
        await dismissalStore
            .record(dismissal.insightId)
            .put(txn, InsightStateCodec.dismissalToMap(dismissal));
      }
      for (final id in plan.removeDismissals) {
        await dismissalStore.record(id).delete(txn);
      }
      for (final id in plan.removeReviews) {
        await reviewStore.record(id).delete(txn);
      }
    });
    _state = InsightStateCodec.apply(_state, plan);
  }
}

/// Map format of stored insight state. Money is integer minor units plus a
/// currency code; calendar dates are `YYYY-MM-DD`; timestamps are UTC
/// ISO-8601.
abstract final class InsightStateCodec {
  static InsightDismissal dismissalFor(Insight insight, DateTime now) =>
      InsightDismissal(
        insightId: insight.id,
        fingerprint: insight.fingerprint,
        priority: insight.priority,
        dismissedAt: now,
        lastSeenOn: DateTime(now.year, now.month, now.day),
        validUntil: insight.validUntil,
      );

  /// Applies [plan], replacing only the parts that change, so providers
  /// watching the untouched part don't recompute.
  static InsightState apply(InsightState state, InsightHousekeeping plan) {
    Map<String, InsightDismissal>? dismissals;
    if (plan.touchDismissals.isNotEmpty || plan.removeDismissals.isNotEmpty) {
      final next = {...state.dismissals};
      for (final dismissal in plan.touchDismissals) {
        next[dismissal.insightId] = dismissal;
      }
      plan.removeDismissals.forEach(next.remove);
      dismissals = Map.unmodifiable(next);
    }
    Map<String, ReviewMark>? reviews;
    if (plan.removeReviews.isNotEmpty) {
      final next = {...state.reviews};
      plan.removeReviews.forEach(next.remove);
      reviews = Map.unmodifiable(next);
    }
    return state.copyWith(reviews: reviews, dismissals: dismissals);
  }

  static Map<String, Object?> budgetToMap(SubscriptionBudget budget) => {
    'amountMinor': budget.amount.minorUnits,
    'currencyCode': budget.amount.currencyCode,
    'updatedAt': budget.updatedAt.toUtc().toIso8601String(),
  };

  static SubscriptionBudget? budgetFromMap(Map<String, Object?> map) {
    final minor = map['amountMinor'];
    final code = map['currencyCode'];
    final updated = DateTime.tryParse('${map['updatedAt']}');
    if (minor is! int || code is! String || updated == null) return null;
    final amount = Money(minor, code);
    if (SubscriptionBudget.validate(amount) != null) return null;
    return SubscriptionBudget(amount: amount, updatedAt: updated.toLocal());
  }

  static Map<String, Object?> reviewToMap(ReviewMark mark) => {
    'subscriptionId': mark.subscriptionId,
    'markedAt': mark.markedAt.toUtc().toIso8601String(),
  };

  static ReviewMark? reviewFromMap(Map<String, Object?> map) {
    final id = map['subscriptionId'];
    final marked = DateTime.tryParse('${map['markedAt']}');
    if (id is! String || id.isEmpty || marked == null) return null;
    return ReviewMark(subscriptionId: id, markedAt: marked.toLocal());
  }

  static Map<String, Object?> dismissalToMap(InsightDismissal d) => {
    'insightId': d.insightId,
    'fingerprint': d.fingerprint,
    'priority': d.priority.name,
    'dismissedAt': d.dismissedAt.toUtc().toIso8601String(),
    'lastSeenOn': _date(d.lastSeenOn),
    'validUntil': d.validUntil == null ? null : _date(d.validUntil!),
  };

  static InsightDismissal? dismissalFromMap(Map<String, Object?> map) {
    final id = map['insightId'];
    final fingerprint = map['fingerprint'];
    final priority = InsightPriority.values
        .where((p) => p.name == map['priority'])
        .firstOrNull;
    final dismissed = DateTime.tryParse('${map['dismissedAt']}');
    final lastSeen = _parseDate(map['lastSeenOn']);
    final validUntilRaw = map['validUntil'];
    final validUntil = validUntilRaw == null ? null : _parseDate(validUntilRaw);
    if (id is! String ||
        fingerprint is! String ||
        priority == null ||
        dismissed == null ||
        lastSeen == null ||
        (validUntilRaw != null && validUntil == null)) {
      return null;
    }
    return InsightDismissal(
      insightId: id,
      fingerprint: fingerprint,
      priority: priority,
      dismissedAt: dismissed.toLocal(),
      lastSeenOn: lastSeen,
      validUntil: validUntil,
    );
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDate(Object? value) {
    if (value is! String) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) return null;
    return DateTime(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }
}
