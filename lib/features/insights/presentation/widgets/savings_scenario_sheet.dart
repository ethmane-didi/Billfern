import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/money/money.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/choice_pill.dart';
import '../../../../shared/widgets/conversion_note.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../membership/domain/feature_access.dart';
import '../../../membership/presentation/widgets/pro_gate.dart';
import '../../domain/savings_scenario.dart';
import '../insight_presentation.dart';
import '../providers/insight_ui_providers.dart';

/// Opens the hypothetical savings scenario above the floating navigation.
/// [initial] pre-selects what an insight's evidence assumes. [onOpenDetails]
/// navigates to a subscription (after the sheet closes).
Future<void> showSavingsScenarioSheet(
  BuildContext context, {
  List<ScenarioSelection> initial = const [],
  required ValueChanged<String> onOpenDetails,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, controller) => ProGate(
        feature: ProFeature.savingsScenarios,
        child: SavingsScenarioSheet(
          initial: initial,
          scrollController: controller,
          onOpenDetails: (id) {
            Navigator.of(context).pop();
            onOpenDetails(id);
          },
        ),
      ),
    ),
  );
}

/// Pick subscriptions to cancel or pause hypothetically and compare the
/// effect. Selections are ephemeral UI state; every figure comes from
/// [savingsScenarioProvider]. Nothing here changes a subscription.
class SavingsScenarioSheet extends ConsumerStatefulWidget {
  const SavingsScenarioSheet({
    super.key,
    this.initial = const [],
    this.scrollController,
    required this.onOpenDetails,
  });

  final List<ScenarioSelection> initial;
  final ScrollController? scrollController;
  final ValueChanged<String> onOpenDetails;

  @override
  ConsumerState<SavingsScenarioSheet> createState() =>
      _SavingsScenarioSheetState();
}

class _SavingsScenarioSheetState extends ConsumerState<SavingsScenarioSheet> {
  late List<ScenarioSelection> _selections = [...widget.initial];

  void _choose(String id, ScenarioSelection? selection) => setState(() {
    _selections = [
      for (final current in _selections)
        if (current.subscriptionId != id) current,
      ?selection,
    ];
  });

  ScenarioSelection? _selectionFor(String id) {
    for (final selection in _selections) {
      if (selection.subscriptionId == id) return selection;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // A different identity or data mode means different subscriptions:
    // never carry selections across.
    ref.listen(activeLocalStoreProvider, (_, _) => _reset());
    ref.listen(dataModeProvider, (_, _) => _reset());

    final scenario = ref.watch(
      savingsScenarioProvider(ScenarioRequest(_selections)),
    );
    final converter = ref.watch(moneyConverterProvider);
    final active = [
      for (final sub in ref.watch(subscriptionsProvider))
        if (sub.isActive) sub,
    ];
    final lines = {
      for (final line in scenario.lines) line.subscription.id: line,
    };

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppSpacing.xs,
        AppSpacing.screenHorizontal,
        AppSpacing.xl,
      ),
      children: [
        ScreenHeader(
          title: 'Savings scenario',
          trailing: CircleIconButton(
            icon: LucideIcons.x,
            label: 'Close',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          ScenarioCopy.disclaimer,
          style: AppTypography.bodySmall.copyWith(color: AppColors.textMuted),
        ),
        const SizedBox(height: AppSpacing.md),
        _ScenarioSummary(scenario: scenario),
        if (scenario.isEstimate || !scenario.isComplete) ...[
          const SizedBox(height: AppSpacing.xs),
          ConversionNote(
            isEstimate: scenario.isEstimate,
            usesMockRates: converter.usesMockRates,
            ratesAreStale: converter.ratesAreStale,
            excludedCount:
                scenario.monthlySavings.excludedCount +
                scenario.currentMonthly.excludedCount,
            missingCurrencies: {
              ...scenario.currentMonthly.missingCurrencies,
              ...scenario.monthlySavings.missingCurrencies,
            },
          ),
        ],
        if (scenario.skipped.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          for (final MapEntry(key: id, value: reason)
              in scenario.skipped.entries)
            Text(
              'Not included: ${_nameFor(id)}: ${ScenarioCopy.skipReason(reason)}.',
              style: AppTypography.caption,
            ),
        ],
        const SizedBox(height: AppSpacing.lg),
        Semantics(
          container: true,
          header: true,
          child: Text('Your subscriptions', style: AppTypography.sectionTitle),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (active.isEmpty)
          Text(
            'There are no active subscriptions to model.',
            style: AppTypography.bodySmall,
          ),
        for (final sub in active) ...[
          _SubscriptionChoice(
            subscription: sub,
            selection: _selectionFor(sub.id),
            line: lines[sub.id],
            onChanged: (selection) => _choose(sub.id, selection),
            onOpenDetails: () => widget.onOpenDetails(sub.id),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }

  void _reset() {
    if (mounted && _selections.isNotEmpty) setState(() => _selections = []);
  }

  String _nameFor(String id) {
    for (final sub in ref.read(subscriptionHistoryProvider)) {
      if (sub.id == id) return sub.name;
    }
    return 'A subscription';
  }
}

class _ScenarioSummary extends StatelessWidget {
  const _ScenarioSummary({required this.scenario});

  final SavingsScenario scenario;

  @override
  Widget build(BuildContext context) {
    final estimate = scenario.isEstimate;
    final revised = scenario.revisedMonthly;
    String money(Money amount) =>
        InsightPresentation.money(amount, estimate: estimate);

    return AppCard(
      color: AppColors.cream,
      shadows: AppShadows.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Row(
            label: 'Current monthly recurring cost',
            value: money(scenario.currentMonthly.total),
          ),
          _Row(
            label: 'Hypothetical monthly cost',
            value: revised == null
                ? 'Not shown (missing exchange rates)'
                : money(revised),
          ),
          _Row(
            label: 'Monthly recurring savings',
            value: money(scenario.monthlySavings.total),
          ),
          const Divider(height: AppSpacing.lg),
          _Row(
            label: 'Annualized potential savings',
            value: money(scenario.annualizedSavings.total),
            emphasized: true,
          ),
          _Row(
            label: 'Scheduled payments avoided (cash, not recurring)',
            value: money(scenario.avoidablePayments.total),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                label,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: emphasized
                    ? AppTypography.statValue
                    : AppTypography.labelLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubscriptionChoice extends StatelessWidget {
  const _SubscriptionChoice({
    required this.subscription,
    required this.selection,
    required this.line,
    required this.onChanged,
    required this.onOpenDetails,
  });

  final Subscription subscription;
  final ScenarioSelection? selection;
  final ScenarioLine? line;
  final ValueChanged<ScenarioSelection?> onChanged;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final action = selection?.action;
    final months = selection?.pauseMonths ?? 0;
    final price =
        '${CurrencyFormatter.format(subscription.price)}/'
        '${subscription.billingCycle.shortLabel}';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            label: '${subscription.name}, $price',
            excludeSemantics: true,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    subscription.name,
                    style: AppTypography.cardTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(price, style: AppTypography.labelLarge),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ChoicePillRow(
            children: [
              ChoicePill(
                label: 'Keep',
                selected: action == null,
                onSelected: () => onChanged(null),
              ),
              ChoicePill(
                label: 'Cancel',
                selected: action == ScenarioAction.cancel,
                onSelected: () =>
                    onChanged(ScenarioSelection.cancel(subscription.id)),
              ),
              ChoicePill(
                label: 'Pause',
                selected: action == ScenarioAction.pause,
                onSelected: () => onChanged(
                  ScenarioSelection.pause(
                    subscription.id,
                    months > 0 ? months : 1,
                  ),
                ),
              ),
            ],
          ),
          if (action == ScenarioAction.pause) ...[
            const SizedBox(height: AppSpacing.sm),
            _PauseStepper(
              months: months,
              onChanged: (value) =>
                  onChanged(ScenarioSelection.pause(subscription.id, value)),
            ),
          ],
          if (line != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _LineDetails(line: line!),
          ],
          const SizedBox(height: AppSpacing.xs),
          Semantics(
            container: true,
            button: true,
            label: 'Open ${subscription.name} details',
            onTap: onOpenDetails,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenDetails,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSizes.minTapTarget,
                ),
                child: Row(
                  children: [
                    Text(
                      'Open details',
                      style: AppTypography.labelMedium.copyWith(
                        color: AppColors.textPrimary,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PauseStepper extends StatelessWidget {
  const _PauseStepper({required this.months, required this.onChanged});

  final int months;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            liveRegion: true,
            label: 'Pause for ${ScenarioCopy.pauseLength(months)}',
            excludeSemantics: true,
            child: Text(
              'Pause for ${ScenarioCopy.pauseLength(months)}',
              style: AppTypography.labelLarge,
            ),
          ),
        ),
        CircleIconButton(
          icon: LucideIcons.minus,
          label: 'Shorter pause',
          onPressed: () {
            if (months > ScenarioSelection.minPauseMonths) {
              onChanged(months - 1);
            }
          },
        ),
        const SizedBox(width: AppSpacing.xs),
        CircleIconButton(
          icon: LucideIcons.plus,
          label: 'Longer pause',
          onPressed: () {
            if (months < ScenarioSelection.maxPauseMonths) {
              onChanged(months + 1);
            }
          },
        ),
      ],
    );
  }
}

class _LineDetails extends StatelessWidget {
  const _LineDetails({required this.line});

  final ScenarioLine line;

  @override
  Widget build(BuildContext context) {
    final converted = line.convertedAnnualized;
    final annualized = converted == null
        ? '${CurrencyFormatter.format(line.annualized)} (no exchange rate '
              'for ${line.subscription.currencyCode})'
        : InsightPresentation.money(converted, estimate: line.isConverted);
    final first = line.firstAvoidablePayment;
    final style = AppTypography.caption.copyWith(color: AppColors.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Annualized potential savings: $annualized', style: style),
        Text(
          first == null
              ? 'No scheduled payment in this window.'
              : 'First avoidable payment: ${DateLabels.shortDate(first)}.',
          style: style,
        ),
        if (line.isLongCycle)
          Text(ScenarioCopy.alreadyPaid(line), style: style),
      ],
    );
  }
}
