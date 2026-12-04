import 'package:flutter/foundation.dart';

import '../../../core/utils/date_math.dart';
import 'insight.dart';
import 'insight_state.dart';

/// Generated insights split into what the user sees and what they
/// dismissed (shown in the expanded view so they can be restored).
@immutable
class InsightFeed {
  const InsightFeed({required this.visible, required this.dismissed});

  static const InsightFeed empty = InsightFeed(visible: [], dismissed: []);

  /// The most insights shown at once (dismissed ones don't count).
  static const int maxVisible = 20;

  /// Ranked, at most [maxVisible].
  final List<Insight> visible;

  /// Every dismissed insight that is still eligible, ranked.
  final List<Insight> dismissed;

  /// Applies [dismissals] to every ranked eligible insight in [generated],
  /// then keeps the first [limit] visible ones (specification sections 6.9
  /// and 7.2). Filtering before limiting means dismissed insights never take
  /// a visible slot.
  ///
  /// An insight stays hidden only while **both** hold:
  /// - its fingerprint equals the dismissed one (same evidence), and
  /// - its priority is not higher than when dismissed.
  ///
  /// So new evidence, or the same evidence becoming more urgent, is never
  /// suppressed. Expired insights are never generated, so never shown.
  static InsightFeed compose(
    List<Insight> generated,
    Map<String, InsightDismissal> dismissals, {
    int limit = maxVisible,
  }) {
    final visible = <Insight>[];
    final dismissed = <Insight>[];
    for (final insight in generated) {
      final dismissal = dismissals[insight.id];
      if (dismissal != null && hides(dismissal, insight)) {
        dismissed.add(insight);
      } else if (visible.length < limit) {
        visible.add(insight);
      }
    }
    return InsightFeed(visible: visible, dismissed: dismissed);
  }

  static bool hides(InsightDismissal dismissal, Insight insight) =>
      dismissal.insightId == insight.id &&
      dismissal.fingerprint == insight.fingerprint &&
      insight.priority.index <= dismissal.priority.index;
}

/// Changes that keep stored insight state tidy, computed purely from the
/// current insights; the repository applies them in one transaction.
@immutable
class InsightHousekeeping {
  const InsightHousekeeping({
    this.touchDismissals = const [],
    this.removeDismissals = const [],
    this.removeReviews = const [],
  });

  /// Dismissals have no meaning this long after their insight was last
  /// generated.
  static const int staleAfterDays = 30;

  /// Dismissals whose insight was generated today (update `lastSeenOn`).
  final List<InsightDismissal> touchDismissals;

  /// Insight ids whose dismissals are obsolete.
  final List<String> removeDismissals;

  /// Subscription ids whose review marks are obsolete.
  final List<String> removeReviews;

  bool get isEmpty =>
      touchDismissals.isEmpty &&
      removeDismissals.isEmpty &&
      removeReviews.isEmpty;

  /// [generated] must be **every** eligible insight (not just the visible
  /// ones), so a dismissal is never forgotten just because its insight
  /// ranks outside the visible limit.
  ///
  /// Rules (specification section 7):
  /// - generated with **different evidence** → the dismissal is obsolete
  ///   (the insight is shown again; dismissing again records the new
  ///   evidence);
  /// - generated with the same evidence → remember it was seen [today];
  /// - not generated and past its own `validUntil` → removed (expired);
  /// - not generated for more than [staleAfterDays] days → removed;
  /// - review marks for subscriptions that no longer exist or have ended
  ///   (not in [currentSubscriptionIds]) → removed.
  static InsightHousekeeping plan({
    required List<Insight> generated,
    required InsightState state,
    required DateTime today,
    required Set<String> currentSubscriptionIds,
  }) {
    final day = DateMath.dateOnly(today);
    final byId = {for (final insight in generated) insight.id: insight};
    final touch = <InsightDismissal>[];
    final remove = <String>[];
    for (final dismissal in state.dismissals.values) {
      final insight = byId[dismissal.insightId];
      if (insight != null) {
        if (insight.fingerprint != dismissal.fingerprint) {
          remove.add(dismissal.insightId);
        } else if (dismissal.lastSeenOn != day) {
          touch.add(dismissal.seenOn(day));
        }
        continue;
      }
      final until = dismissal.validUntil;
      if (until != null && day.isAfter(DateMath.dateOnly(until))) {
        remove.add(dismissal.insightId);
      } else if (DateMath.daysBetween(dismissal.lastSeenOn, day) >
          staleAfterDays) {
        remove.add(dismissal.insightId);
      }
    }
    return InsightHousekeeping(
      touchDismissals: touch,
      removeDismissals: remove,
      removeReviews: [
        for (final id in state.reviews.keys)
          if (!currentSubscriptionIds.contains(id)) id,
      ],
    );
  }
}
