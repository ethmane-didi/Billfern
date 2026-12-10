import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../membership_copy.dart';

/// The Free and Pro comparison table (rows from [MembershipCopy.comparison]).
class PlanComparison extends StatelessWidget {
  const PlanComparison({super.key});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            header: true,
            child: Text('Compare plans', style: AppTypography.titleSmall),
          ),
          const SizedBox(height: AppSpacing.sm),
          ExcludeSemantics(
            child: Row(
              children: [
                const Expanded(flex: 4, child: SizedBox.shrink()),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Free',
                    textAlign: TextAlign.center,
                    style: AppTypography.labelMedium,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Pro',
                    textAlign: TextAlign.center,
                    style: AppTypography.labelMedium,
                  ),
                ),
              ],
            ),
          ),
          for (final row in MembershipCopy.comparison) _ComparisonLine(row),
        ],
      ),
    );
  }
}

class _ComparisonLine extends StatelessWidget {
  const _ComparisonLine(this.row);

  final ComparisonRow row;

  static String _spoken(String? cell) => switch (cell) {
    null => 'not included',
    ComparisonRow.included => 'included',
    final value => value,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label:
          '${row.title}: Free, ${_spoken(row.free)}; '
          'Pro, ${_spoken(row.pro)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Text(row.title, style: AppTypography.bodySmall),
            ),
            Expanded(flex: 3, child: _Cell(row.free)),
            Expanded(flex: 3, child: _Cell(row.pro, premium: true)),
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.value, {this.premium = false});

  final String? value;
  final bool premium;

  @override
  Widget build(BuildContext context) {
    return switch (value) {
      null => const Icon(
        LucideIcons.minus,
        size: AppSizes.iconSm,
        color: AppColors.textMuted,
      ),
      ComparisonRow.included => Icon(
        LucideIcons.check,
        size: AppSizes.iconSm,
        color: premium ? AppColors.textPrimary : AppColors.successStrong,
      ),
      final text => Text(
        text,
        textAlign: TextAlign.center,
        style: AppTypography.labelSmall.copyWith(color: AppColors.textPrimary),
      ),
    };
  }
}
