import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/plural.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../../shared/widgets/profile_avatar.dart';
import '../../../profile/presentation/profile_copy.dart';
import '../../../profile/presentation/providers/profile_providers.dart';
import '../providers/dashboard_providers.dart';

/// The wordmark, with add, notifications and the profile on the right.
class DashboardHeader extends ConsumerWidget {
  const DashboardHeader({
    super.key,
    required this.onAddSubscription,
    required this.onNotifications,
    required this.onProfile,
  });

  final VoidCallback onAddSubscription;
  final VoidCallback onNotifications;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initials = ref.watch(
      currentProfileProvider.select((profile) => profile.initials),
    );
    final dueSoon = ref.watch(dueSoonRenewalsProvider).length;
    final notificationsLabel = dueSoon > 0
        ? 'Notifications, $dueSoon '
              '${Plural.noun(dueSoon, 'renewal')} due soon'
        : 'Notifications';

    return Row(
      children: [
        const Expanded(child: _Wordmark()),
        const SizedBox(width: AppSpacing.xs),
        _HeaderButton(
          label: 'Add subscription',
          icon: LucideIcons.plus,
          filled: true,
          onPressed: onAddSubscription,
        ),
        _HeaderButton(
          label: notificationsLabel,
          icon: LucideIcons.bell,
          showDot: dueSoon > 0,
          onPressed: onNotifications,
        ),
        const SizedBox(width: AppSpacing.xxs),
        Semantics(
          container: true,
          button: true,
          label: ProfileCopy.settingsTitle,
          excludeSemantics: true,
          onTap: onProfile,
          child: PressableScale(
            onPressed: onProfile,
            child: ProfileAvatar(initials: initials),
          ),
        ),
      ],
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      header: true,
      label: AppConstants.appName,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          AppConstants.appName,
          maxLines: 1,
          style: AppTypography.headlineMedium,
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.filled = false,
    this.showDot = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool filled;
  final bool showDot;

  static const double _filledSize =
      AppSizes.buttonHeightCompact - AppSpacing.xxs;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: PressableScale(
        onPressed: onPressed,
        child: SizedBox.square(
          dimension: AppSizes.minTapTarget,
          child: Center(
            child: Container(
              width: _filledSize,
              height: _filledSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: filled ? AppColors.midnight : AppColors.transparent,
                shape: BoxShape.circle,
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    icon,
                    size: AppSizes.iconMd,
                    color: filled
                        ? AppColors.textOnDark
                        : AppColors.textPrimary,
                  ),
                  if (showDot)
                    Positioned(
                      top: -AppSpacing.xxs / 2,
                      right: -AppSpacing.xxs / 2,
                      child: Container(
                        width: AppSizes.badgeDot,
                        height: AppSizes.badgeDot,
                        decoration: BoxDecoration(
                          color: AppColors.danger,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.cream,
                            width: AppSizes.hairline * 1.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
