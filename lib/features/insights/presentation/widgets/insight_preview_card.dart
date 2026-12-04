import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/conversion_note.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../domain/insight.dart';
import '../insight_copy.dart';
import '../insight_presentation.dart';
import '../providers/insight_ui_providers.dart';
import 'insight_tile.dart';

/// The dashboard's insight preview: the single top-ranked, non-dismissed
/// insight of the current identity with its key figure, plus "See all
/// insights".
///
/// Everything comes from the shared insight feed (the same ranking and
/// wording as Analytics and the Insights screen); nothing is calculated
/// here. With no visible insight it shows a quiet line instead. Sample
/// insights are tagged "Sample data".
class InsightPreviewCard extends ConsumerWidget {
  const InsightPreviewCard({
    super.key,
    required this.onOpenInsight,
    required this.onSeeAll,
  });

  /// Opens the detail screen of the insight with this id.
  final ValueChanged<String> onOpenInsight;

  /// Opens the Insights overview.
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(insightPreviewProvider);
    final top = preview.top;
    if (top == null) return _QuietLine(onTap: onSeeAll);

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TopInsight(insight: top, onTap: () => onOpenInsight(top.id)),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            container: true,
            hint: preview.visibleCount > 1
                ? '${preview.visibleCount} insights'
                : null,
            child: SecondaryButton(
              label: 'See all insights',
              icon: LucideIcons.arrowRight,
              onPressed: onSeeAll,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopInsight extends ConsumerWidget {
  const _TopInsight({required this.insight, required this.onTap});

  final Insight insight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = InsightCopy.title(insight);
    final message = InsightCopy.message(insight);
    final priority = InsightPresentation.priorityLabel(insight.priority);
    final figure = InsightCopy.keyFigure(insight);
    final rates = ref.watch(
      moneyConverterProvider.select(
        (c) => (mock: c.usesMockRates, stale: c.ratesAreStale),
      ),
    );
    final note = figure != null && figure.isEstimate
        ? ConversionNote.describe(
            isEstimate: true,
            usesMockRates: rates.mock,
            ratesAreStale: rates.stale,
          )
        : null;

    final label = [
      'Top insight',
      title,
      priority,
      if (figure != null) '${figure.label}: ${figure.value}',
      ?note,
      message,
      if (insight.isSample) 'Sample data',
    ].join('. ');

    return Semantics(
      container: true,
      button: true,
      label: label,
      hint: 'Opens details',
      onTap: onTap,
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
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
                child: Icon(
                  InsightPresentation.icon(insight.kind),
                  size: AppSizes.iconLg,
                  color: AppColors.yellow,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Top insight',
                          style: AppTypography.caption.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                        PriorityLabel(priority: insight.priority),
                        if (insight.isSample) const _SampleTag(),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(title, style: AppTypography.titleSmall),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      message,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                    if (figure != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _KeyFigure(figure: figure),
                    ],
                    if (note != null) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      ConversionNote(
                        isEstimate: true,
                        usesMockRates: rates.mock,
                        ratesAreStale: rates.stale,
                      ),
                    ],
                  ],
                ),
              ),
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
          ),
        ),
      ),
    );
  }
}

class _KeyFigure extends StatelessWidget {
  const _KeyFigure({required this.figure});

  final InsightFigure figure;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          figure.label,
          style: AppTypography.caption.copyWith(color: AppColors.textMuted),
        ),
        Text(figure.value, style: AppTypography.statValue),
      ],
    );
  }
}

class _SampleTag extends StatelessWidget {
  const _SampleTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: AppSpacing.badgePadding,
      decoration: const BoxDecoration(
        color: AppColors.lavender,
        borderRadius: AppRadius.pillAll,
      ),
      child: Text(
        'Sample data',
        style: AppTypography.labelSmall.copyWith(color: AppColors.textPrimary),
      ),
    );
  }
}

/// Subscriptions exist but nothing needs attention: one calm line that
/// still leads to the Insights screen (budget, dismissed insights).
class _QuietLine extends StatelessWidget {
  const _QuietLine({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: 'No insights right now. Open insights',
      onTap: onTap,
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: Row(
            children: [
              const Icon(
                LucideIcons.circleCheck,
                size: AppSizes.iconMd,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'No insights right now',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              Text('Open insights', style: AppTypography.labelLarge),
              const SizedBox(width: AppSpacing.xxs),
              const Icon(
                LucideIcons.chevronRight,
                size: AppSizes.iconMd,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
