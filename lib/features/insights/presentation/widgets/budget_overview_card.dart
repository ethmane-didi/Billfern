import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/conversion_note.dart';
import '../../domain/budget_status.dart';
import '../insight_presentation.dart';
import '../providers/insight_providers.dart';

/// Monthly budget progress, or a prompt to set one. All figures come from
/// [budgetStatusProvider]; the level is always stated in words.
class BudgetOverviewCard extends ConsumerWidget {
  const BudgetOverviewCard({super.key, required this.onEdit});

  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(budgetStatusProvider);
    final level = BudgetCopy.levelLabel(status.level);
    final summary = BudgetCopy.summary(status);
    final amount = status.hasBudget ? BudgetCopy.budgetAmount(status) : null;
    final rates = ref.watch(
      moneyConverterProvider.select(
        (c) => (mock: c.usesMockRates, stale: c.ratesAreStale),
      ),
    );
    // Converted budgets or spending say how they were converted (mock rates
    // are always labelled as mock), and excluded subscriptions are reported.
    final showNote =
        status.hasBudget && (status.isEstimate || status.spendingIncomplete);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: amount == null
                ? '$level. $summary'
                : 'Monthly budget $amount. $level. $summary',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        amount ?? 'Monthly budget',
                        style: amount == null
                            ? AppTypography.cardTitle
                            : AppTypography.amountSmall,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    _LevelChip(level: status.level, label: level),
                  ],
                ),
                if (status.isComplete) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _ProgressBar(
                    basisPoints: status.usedBasisPoints!,
                    level: status.level,
                  ),
                ],
                const SizedBox(height: AppSpacing.xs),
                Text(
                  summary,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (showNote) ...[
            const SizedBox(height: AppSpacing.xs),
            ConversionNote(
              isEstimate: status.isEstimate,
              usesMockRates: rates.mock,
              ratesAreStale: rates.stale,
              excludedCount: status.spending.excludedCount,
              missingCurrencies: status.spending.missingCurrencies,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          SecondaryButton(
            label: status.hasBudget ? 'Edit budget' : 'Set a monthly budget',
            icon: status.hasBudget ? LucideIcons.pencil : LucideIcons.plus,
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }
}

class _LevelChip extends StatelessWidget {
  const _LevelChip({required this.level, required this.label});

  final BudgetLevel level;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: AppSpacing.badgePadding,
      decoration: BoxDecoration(
        color: level.tint,
        borderRadius: AppRadius.pillAll,
      ),
      child: Text(
        label,
        style: AppTypography.labelSmall.copyWith(color: AppColors.textPrimary),
      ),
    );
  }
}

/// Share of the budget used. Capped visually at 100%; the exact figure is
/// in the text next to it.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.basisPoints, required this.level});

  final int basisPoints;
  final BudgetLevel level;

  @override
  Widget build(BuildContext context) {
    final fraction = (basisPoints.clamp(0, 10000)) / 10000;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: AppRadius.pillAll,
        child: SizedBox(
          height: AppSpacing.xs,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: AppColors.lavender),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fraction,
                child: ColoredBox(
                  color: level == BudgetLevel.over
                      ? AppColors.dangerStrong
                      : AppColors.midnight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
