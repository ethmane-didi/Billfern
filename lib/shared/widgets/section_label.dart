import 'package:flutter/widgets.dart';

import '../../core/theme/theme.dart';

/// A section label drawn on the screen background ("PREFERENCES",
/// "SCHEDULED REMINDERS"), in capitals and announced as a header.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.xs),
      child: Semantics(
        container: true,
        header: true,
        child: Text(
          text.toUpperCase(),
          style: AppTypography.labelSmall.copyWith(
            color: AppColors.textMutedOnGradient,
          ),
        ),
      ),
    );
  }
}
