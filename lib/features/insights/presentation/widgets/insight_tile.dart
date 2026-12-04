import 'package:flutter/widgets.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../domain/insight.dart';
import '../insight_copy.dart';
import '../insight_presentation.dart';

/// One insight: icon, title, concise description, its key figure (from
/// the evidence, specification section 12) and a text priority label.
/// Tapping opens its details.
class InsightTile extends StatelessWidget {
  const InsightTile({super.key, required this.insight, required this.onTap});

  final Insight insight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = InsightCopy.title(insight);
    final message = InsightCopy.message(insight);
    final priority = InsightPresentation.priorityLabel(insight.priority);
    final figure = InsightCopy.keyFigure(insight);
    return Semantics(
      container: true,
      button: true,
      label: [
        title,
        priority,
        if (figure != null) '${figure.label}: ${figure.value}',
        message,
      ].join('. '),
      hint: 'Opens details',
      onTap: onTap,
      excludeSemantics: true,
      child: AppCard(
        onTap: onTap,
        padding: AppSpacing.cardPadding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: AppSizes.insightTile,
              height: AppSizes.insightTile,
              decoration: BoxDecoration(
                color: InsightPresentation.priorityTint(insight.priority),
                borderRadius: AppRadius.mdAll,
              ),
              child: Icon(
                InsightPresentation.icon(insight.kind),
                size: AppSizes.iconMd,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTypography.cardTitle),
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
                    const SizedBox(height: AppSpacing.xs),
                    _TileFigure(figure: figure),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  PriorityLabel(priority: insight.priority),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The key figure as one compact line: "Potential savings  $119.88 a year".
class _TileFigure extends StatelessWidget {
  const _TileFigure({required this.figure});

  final InsightFigure figure;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          figure.label,
          style: AppTypography.caption.copyWith(color: AppColors.textMuted),
        ),
        Text(figure.value, style: AppTypography.labelLarge),
      ],
    );
  }
}

/// A small pill with the priority in words (never colour alone).
class PriorityLabel extends StatelessWidget {
  const PriorityLabel({super.key, required this.priority});

  final InsightPriority priority;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: AppSpacing.badgePadding,
      decoration: BoxDecoration(
        color: InsightPresentation.priorityTint(priority),
        borderRadius: AppRadius.pillAll,
      ),
      child: Text(
        InsightPresentation.priorityLabel(priority),
        style: AppTypography.labelSmall.copyWith(color: AppColors.textPrimary),
      ),
    );
  }
}
