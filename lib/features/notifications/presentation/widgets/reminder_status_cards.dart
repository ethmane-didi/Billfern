import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/app_switch.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../application/reminder_schedule_status.dart';
import '../../domain/notification_preferences.dart';
import '../reminder_settings_copy.dart';

/// The reminder status card: master switch, the live status line and the
/// action for the current state (specification sections 9.4 and 14.2).
class ReminderStatusCard extends StatelessWidget {
  const ReminderStatusCard({
    super.key,
    required this.preferences,
    required this.kind,
    required this.status,
    required this.busy,
    required this.denied,
    required this.onToggle,
    required this.onTurnOn,
    required this.onAllow,
    required this.onRetry,
  });

  final NotificationPreferences preferences;
  final ReminderStatusKind kind;
  final ReminderScheduleStatus status;
  final bool busy;
  final bool denied;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTurnOn;
  final VoidCallback onAllow;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final text = ReminderSettingsCopy.status(kind, status);
    final unavailable = kind == ReminderStatusKind.unavailable;
    final problem = switch (kind) {
      ReminderStatusKind.blocked ||
      ReminderStatusKind.partial ||
      ReminderStatusKind.updateFailed ||
      ReminderStatusKind.permissionUnreadable => true,
      _ => false,
    };
    return AppCard(
      borderRadius: AppRadius.lgAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: AppSizes.subscriptionIconSm,
                height: AppSizes.subscriptionIconSm,
                decoration: BoxDecoration(
                  color: problem ? AppColors.dangerSoft : AppColors.lavender,
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(
                  problem ? LucideIcons.bellOff : LucideIcons.bell,
                  size: AppSizes.iconSm,
                  color: problem
                      ? AppColors.dangerStrong
                      : AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  ReminderSettingsCopy.title,
                  style: AppTypography.cardTitle,
                ),
              ),
              AppSwitch(
                value: preferences.enabled,
                semanticLabel: ReminderSettingsCopy.title,
                onChanged: unavailable || busy ? null : onToggle,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            container: true,
            liveRegion: true,
            label: '${text.title}. ${text.message}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text.title,
                  style: AppTypography.titleSmall.copyWith(
                    color: problem
                        ? AppColors.dangerStrong
                        : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(text.message, style: AppTypography.bodySmall),
              ],
            ),
          ),
          if (kind == ReminderStatusKind.off && !denied) ...[
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'Turn on reminders',
              icon: LucideIcons.bell,
              onPressed: busy ? null : onTurnOn,
            ),
          ],
          if (kind == ReminderStatusKind.permissionRequired) ...[
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'Allow notifications',
              icon: LucideIcons.bell,
              onPressed: busy ? null : onAllow,
            ),
          ],
          if (text.canRetry) ...[
            const SizedBox(height: AppSpacing.md),
            SecondaryButton(
              label: 'Try again',
              icon: LucideIcons.refreshCw,
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

/// Notifications are refused or turned off for Billfern (section 14.4).
class ReminderDeniedCard extends StatelessWidget {
  const ReminderDeniedCard({
    super.key,
    required this.platform,
    required this.onOpenSettings,
  });

  final TargetPlatform platform;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.cream,
      borderRadius: AppRadius.lgAll,
      shadows: AppShadows.none,
      border: Border.all(color: AppColors.border),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: AppSizes.subscriptionIconSm,
                  height: AppSizes.subscriptionIconSm,
                  decoration: const BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: AppRadius.smAll,
                  ),
                  child: const Icon(
                    LucideIcons.bellOff,
                    size: AppSizes.iconSm,
                    color: AppColors.dangerStrong,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ReminderSettingsCopy.deniedTitle,
                      style: AppTypography.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      ReminderSettingsCopy.deniedSteps(platform),
                      style: AppTypography.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          SecondaryButton(
            label: 'Open Settings',
            icon: LucideIcons.settings,
            onPressed: onOpenSettings,
          ),
        ],
      ),
    );
  }
}
