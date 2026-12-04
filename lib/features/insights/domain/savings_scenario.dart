import 'package:flutter/foundation.dart';

import '../../../core/money/currency_converter.dart';
import '../../../core/money/money.dart';
import '../../../core/utils/date_math.dart';
import '../../../shared/models/subscription.dart';
import '../../analytics/domain/smart_suggestion_engine.dart';
import '../../dashboard/domain/dashboard_models.dart';
import '../../dashboard/domain/spending_calculator.dart';

/// What the user is considering for a subscription. Billfern never claims a
/// provider supports pausing; it only models the effect.
enum ScenarioAction { cancel, pause }

/// One choice in a savings scenario.
@immutable
class ScenarioSelection {
  const ScenarioSelection.cancel(this.subscriptionId)
    : action = ScenarioAction.cancel,
      pauseMonths = 0;

  const ScenarioSelection.pause(this.subscriptionId, this.pauseMonths)
    : action = ScenarioAction.pause;

  static const int minPauseMonths = 1;
  static const int maxPauseMonths = 12;

  final String subscriptionId;
  final ScenarioAction action;

  /// 1–12 for [ScenarioAction.pause]; 0 for [ScenarioAction.cancel].
  final int pauseMonths;

  @override
  bool operator ==(Object other) =>
      other is ScenarioSelection &&
      other.subscriptionId == subscriptionId &&
      other.action == action &&
      other.pauseMonths == pauseMonths;

  @override
  int get hashCode => Object.hash(subscriptionId, action, pauseMonths);
}

/// Why a selection was left out of the scenario.
enum ScenarioSkipReason {
  /// No current subscription has this id.
  notFound,

  /// Paused or ended: it already costs nothing now.
  notActive,

  /// The subscription was already selected (each counts once).
  duplicate,

  /// The pause length is outside 1–12 months.
  invalidPauseLength,
}

/// One selected subscription and what it contributes. Amounts in the
/// subscription's own currency are exact; `converted*` amounts are in the
/// display currency (estimates when the currencies differ) or `null`
/// without a rate.
@immutable
class ScenarioLine {
  const ScenarioLine({
    required this.subscription,
    required this.selection,
    required this.monthly,
    required this.convertedMonthly,
    required this.annualized,
    required this.convertedAnnualized,
    required this.avoidablePayments,
    required this.avoidable,
    required this.convertedAvoidable,
    required this.firstAvoidablePayment,
  });

  final Subscription subscription;
  final ScenarioSelection selection;

  /// Recurring monthly equivalent (`Subscription.monthlyCost`).
  final Money monthly;
  final Money? convertedMonthly;

  /// Annualized potential savings: the annual cost for a cancellation, or
  /// the monthly equivalent × months for a pause. Hypothetical, not a
  /// guarantee.
  final Money annualized;
  final Money? convertedAnnualized;

  /// Projected payments that would not be charged: within 12 months for a
  /// cancellation, within the pause for a pause. Cash flow, not a recurring
  /// cost.
  final List<ProjectedPayment> avoidablePayments;
  final Money avoidable;
  final Money? convertedAvoidable;

  /// The first payment that could be avoided, or `null` when none falls in
  /// the window.
  final DateTime? firstAvoidablePayment;

  /// Billed every six months or less often: the current period may already
  /// be paid, so savings only start at the next renewal.
  bool get isLongCycle =>
      RuleBasedSuggestionEngine.isLongCycle(subscription.billingCycle);

  bool get isConverted =>
      convertedMonthly != null &&
      convertedMonthly!.currencyCode != subscription.currencyCode;
}

/// The result of a hypothetical scenario. Selections never modify, cancel
/// or delete anything.
@immutable
class SavingsScenario {
  const SavingsScenario({
    required this.currentMonthly,
    required this.lines,
    required this.skipped,
    required this.monthlySavings,
    required this.annualizedSavings,
    required this.avoidablePayments,
  });

  /// Current monthly recurring spending (the dashboard hero total).
  final ConvertedTotal currentMonthly;

  /// Each selected subscription once, in selection order.
  final List<ScenarioLine> lines;

  /// Selections left out, with the reason.
  final Map<String, ScenarioSkipReason> skipped;

  /// Sum of the selected monthly equivalents (display currency).
  final ConvertedTotal monthlySavings;

  /// Sum of annualized potential savings (display currency).
  final ConvertedTotal annualizedSavings;

  /// Sum of avoidable projected payments (display currency, cash flow).
  final ConvertedTotal avoidablePayments;

  bool get isEmpty => lines.isEmpty;

  /// Every figure includes every selected subscription and the full current
  /// spending (no missing exchange rates).
  bool get isComplete =>
      currentMonthly.isComplete &&
      monthlySavings.isComplete &&
      annualizedSavings.isComplete &&
      avoidablePayments.isComplete;

  /// Hypothetical monthly spending without the selections, or `null` when a
  /// missing rate would make it misleading.
  Money? get revisedMonthly =>
      isComplete ? currentMonthly.total - monthlySavings.total : null;

  bool get isEstimate =>
      currentMonthly.isConverted ||
      monthlySavings.isConverted ||
      annualizedSavings.isConverted ||
      avoidablePayments.isConverted;
}

/// Deterministic savings scenarios, built only on `Subscription` cost
/// equivalents, `SpendingCalculator` and the money converter.
abstract final class SavingsScenarioCalculator {
  /// Cancellations look this many months ahead for avoidable payments.
  static const int cancellationHorizonMonths = 12;

  /// [subscriptions] are the current ones; [history] adds ended ones (for
  /// the current monthly total, exactly as the dashboard computes it).
  static SavingsScenario calculate({
    required List<Subscription> subscriptions,
    required List<Subscription> history,
    required List<ScenarioSelection> selections,
    required DateTime today,
    required MoneyConverter converter,
  }) {
    final day = DateMath.dateOnly(today);
    final byId = {for (final sub in subscriptions) sub.id: sub};
    final skipped = <String, ScenarioSkipReason>{};
    final chosen = <({Subscription sub, ScenarioSelection selection})>[];
    final seen = <String>{};
    for (final selection in selections) {
      final id = selection.subscriptionId;
      final sub = byId[id];
      if (!seen.add(id)) {
        skipped.putIfAbsent(id, () => ScenarioSkipReason.duplicate);
        continue;
      }
      if (sub == null) {
        skipped[id] = ScenarioSkipReason.notFound;
      } else if (!sub.isActive) {
        skipped[id] = ScenarioSkipReason.notActive;
      } else if (selection.action == ScenarioAction.pause &&
          (selection.pauseMonths < ScenarioSelection.minPauseMonths ||
              selection.pauseMonths > ScenarioSelection.maxPauseMonths)) {
        skipped[id] = ScenarioSkipReason.invalidPauseLength;
      } else {
        chosen.add((sub: sub, selection: selection));
      }
    }

    final lines = [
      for (final entry in chosen)
        _line(entry.sub, entry.selection, day, converter),
    ];
    final selectedSubs = [for (final line in lines) line.subscription];
    final allPayments = [for (final line in lines) ...line.avoidablePayments];
    final annualizedOf = {
      for (final line in lines) line.subscription.id: line.annualized,
    };
    return SavingsScenario(
      currentMonthly: SpendingCalculator.totalForMonth(history, day, converter),
      lines: lines,
      skipped: skipped,
      monthlySavings: SpendingCalculator.convertedSum(
        selectedSubs,
        (sub) => sub.monthlyCost,
        converter,
      ),
      annualizedSavings: SpendingCalculator.convertedSum(
        selectedSubs,
        (sub) => annualizedOf[sub.id]!,
        converter,
      ),
      avoidablePayments: SpendingCalculator.convertedSum(
        allPayments.map((payment) => payment.subscription),
        (sub) => sub.price,
        converter,
      ),
    );
  }

  static ScenarioLine _line(
    Subscription sub,
    ScenarioSelection selection,
    DateTime today,
    MoneyConverter converter,
  ) {
    final isPause = selection.action == ScenarioAction.pause;
    final months = isPause ? selection.pauseMonths : cancellationHorizonMonths;
    // Payments from today up to (not including) the same day [months] later.
    final windowEnd = DateMath.addMonths(today, months);
    final payments = SpendingCalculator.projectedPayments(
      [sub],
      today,
      converter,
      withinDays: DateMath.daysBetween(today, windowEnd) - 1,
    );
    final annualized = isPause ? sub.monthlyCost * months : sub.annualCost;
    final avoidable = Money.sum(
      payments.map((payment) => payment.subscription.price),
      sub.currencyCode,
    );
    // Converted per payment, exactly like the scenario total, so lines and
    // totals always agree.
    final convertedAvoidable = SpendingCalculator.convertedSum(
      payments.map((payment) => payment.subscription),
      (sub) => sub.price,
      converter,
    );
    return ScenarioLine(
      subscription: sub,
      selection: selection,
      monthly: sub.monthlyCost,
      convertedMonthly: converter.convert(sub.monthlyCost),
      annualized: annualized,
      convertedAnnualized: converter.convert(annualized),
      avoidablePayments: payments,
      avoidable: avoidable,
      convertedAvoidable: convertedAvoidable.isComplete
          ? convertedAvoidable.total
          : null,
      firstAvoidablePayment: payments.isEmpty ? null : payments.first.date,
    );
  }
}
