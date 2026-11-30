import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../insight_copy.dart';
import '../insight_presentation.dart';
import '../providers/insight_ui_providers.dart';

/// Midnight card featuring the top evidence-based savings scenario, with
/// annualized savings and avoidable payments shown separately, and a way
/// into the scenario sheet.
class SavingsOverviewCard extends ConsumerWidget {
  const SavingsOverviewCard({super.key, required this.onExplore});

  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final featured = ref.watch(featuredSavingsProvider);
    final scenario = featured?.scenario;
    final complete = scenario != null && scenario.isComplete;
    final estimate = scenario?.isEstimate ?? false;

    final String headline;
    final String detail;
    if (scenario == null || scenario.isEmpty) {
      headline = 'Explore hypothetical savings';
      detail =
          'Pick subscriptions you are considering cancelling or pausing to '
          'see what it could change.';
    } else if (!complete) {
      headline = 'Potential savings';
      detail =
          'Some amounts have no exchange rate, so a combined figure isn\'t '
          'shown. Open the scenario to see each subscription.';
    } else {
      headline = InsightPresentation.money(
        scenario.annualizedSavings.total,
        estimate: estimate,
      );
      detail =
          'Potential annualized savings from '
          '${InsightCopy.title(featured!.insight).toLowerCase()}. Scheduled '
          'payments avoidable in the next 12 months: '
          '${InsightPresentation.money(scenario.avoidablePayments.total, estimate: estimate)}.';
    }

    return AppCard(
      gradient: AppGradients.midnight,
      semanticLabel: '$headline. $detail',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Potential savings · hypothetical',
            style: AppTypography.labelMedium.copyWith(color: AppColors.yellow),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            headline,
            style:
                (complete
                        ? AppTypography.amountMedium
                        : AppTypography.cardTitle)
                    .copyWith(color: AppColors.textOnDark),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            detail,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textOnDarkMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          PrimaryButton(
            label: 'Explore scenarios',
            icon: LucideIcons.slidersHorizontal,
            variant: PrimaryButtonVariant.accent,
            onPressed: onExplore,
          ),
        ],
      ),
    );
  }
}
