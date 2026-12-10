import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/theme.dart';

/// The person's avatar: their initials on the midnight gradient, or a
/// neutral person icon when no display name is set. Decorative (the name
/// is announced next to it).
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.initials,
    this.size = AppSizes.avatar,
  });

  /// `null` shows the neutral icon.
  final String? initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = this.initials;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: AppGradients.midnight,
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.surface,
            width: AppSizes.hairline * 2,
          ),
          boxShadow: AppShadows.card,
        ),
        child: initials == null
            ? Icon(
                LucideIcons.user,
                key: const ValueKey('neutral-avatar'),
                size: size * 0.45,
                color: AppColors.textOnDark,
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xxs),
                  child: Text(
                    initials,
                    textScaler: TextScaler.noScaling,
                    style: AppTypography.monogram.copyWith(
                      color: AppColors.textOnDark,
                      fontSize: size * 0.34,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
