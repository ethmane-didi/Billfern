import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../insights/domain/insight.dart';
import '../../../insights/presentation/insight_copy.dart';
import '../../../insights/presentation/insight_presentation.dart';
import '../../../insights/presentation/providers/insight_providers.dart';
import '../../../membership/domain/feature_access.dart';
import '../../../membership/presentation/widgets/pro_gate.dart';
import '../analytics_copy.dart';
import '../providers/analytics_providers.dart';

/// Local, rule-based savings suggestions, clearly labelled as such (not AI
/// analysis; no usage data).
///
/// The tiles show the top insights from the shared insight model
/// (`insightFeedProvider`), so Analytics and the Insights screen always
/// present the same ranking and wording. The potential-savings card keeps
/// the Phase 4 combined figure (each subscription counted once).
class SmartSuggestionsSection extends ConsumerWidget {
  const SmartSuggestionsSection({
    super.key,
    required this.onInsightTap,
    required this.onSeeAll,
  });

  /// How many insights Analytics previews.
  static const int previewCount = 3;

  final ValueChanged<String> onInsightTap;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = ref.watch(smartSuggestionsProvider);
    final insights = ref
        .watch(insightFeedProvider)
        .visible
        .take(previewCount)
        .toList();
    if (suggestions.isEmpty && insights.isEmpty) {
      return const _SuggestionTile(
        icon: LucideIcons.sparkles,
        title: 'No suggestions right now',
        message:
            'Nothing in your subscription list stands out. New suggestions '
            'appear as your subscriptions change.',
      );
    }
    final approx = AnalyticsCopy.approx(suggestions.isEstimate);
    final monthly = CurrencyFormatter.format(suggestions.monthlyPotential);
    final yearly = CurrencyFormatter.format(suggestions.yearlyPotential);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!suggestions.isEmpty)
          AppCard(
            gradient: AppGradients.mint,
            semanticLabel:
                'Potential savings if you acted on every suggestion: up to '
                '${suggestions.isEstimate ? 'about ' : ''}$monthly a month, '
                '$yearly a year',
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Potential savings',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Up to $approx$monthly/mo',
                          maxLines: 1,
                          style: AppTypography.amountSmall,
                        ),
                      ),
                      Text(
                        '$approx$yearly a year if you acted on every suggestion',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        // The first suggestion is free; the rest of the list is Pro.
        if (insights.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          _InsightTile(insight: insights.first, onTap: onInsightTap),
        ],
        if (insights.length > 1) ...[
          const SizedBox(height: AppSpacing.sm),
          ProGate(
            feature: ProFeature.fullSuggestions,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final insight in insights.skip(1)) ...[
                  _InsightTile(insight: insight, onTap: onInsightTap),
                  if (insight != insights.last)
                    const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        SecondaryButton(
          label: 'See all insights',
          icon: LucideIcons.lightbulb,
          onPressed: onSeeAll,
        ),
      ],
    );
  }
}

/// One insight as a suggestion tile; opens its details.
class _InsightTile extends StatelessWidget {
  const _InsightTile({required this.insight, required this.onTap});

  final Insight insight;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return _SuggestionTile(
      icon: InsightPresentation.icon(insight.kind),
      title: InsightCopy.title(insight),
      message: InsightCopy.message(insight),
      onTap: () => onTap(insight.id),
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.icon,
    required this.title,
    required this.message,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      semanticLabel: 'Smart suggestion. $title. $message',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: AppSizes.insightTile,
            height: AppSizes.insightTile,
            decoration: const BoxDecoration(
              color: AppColors.midnight,
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(icon, size: AppSizes.iconLg, color: AppColors.yellow),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTypography.titleSmall),
                const SizedBox(height: AppSpacing.xxs),
                Text(message, style: AppTypography.bodySmall),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpacing.xs),
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.md),
              child: Icon(
                LucideIcons.chevronRight,
                size: AppSizes.iconMd,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
