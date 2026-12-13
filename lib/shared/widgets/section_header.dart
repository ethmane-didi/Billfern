import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/theme.dart';
import 'pressable_scale.dart';

/// Title row introducing a content section, with an optional trailing action
/// such as "See all".
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  static const double _stackedTextScale = 1.5;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    final actionLabel = this.actionLabel;
    final onAction = this.onAction;

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(title, style: AppTypography.sectionTitle),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(subtitle, style: AppTypography.bodySmall),
        ],
      ],
    );
    final action = actionLabel != null && onAction != null
        ? _SectionAction(label: actionLabel, onPressed: onAction)
        : null;

    // At accessibility text sizes the action would squeeze the title to a
    // few letters a line, so it moves below.
    final isStacked =
        MediaQuery.textScalerOf(context).scale(1) >= _stackedTextScale;

    return Padding(
      padding: padding,
      child: isStacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                if (action != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: action,
                  ),
              ],
            )
          : Row(
              children: [
                Expanded(child: heading),
                ?action,
              ],
            ),
    );
  }
}

class _SectionAction extends StatelessWidget {
  const _SectionAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTypography.labelMedium.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),
              const Icon(
                LucideIcons.chevronRight,
                size: AppSizes.iconSm,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
