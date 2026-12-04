import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/clock_time.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/billfern_logo.dart';
import '../../../../shared/widgets/choice_pill.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../../shared/widgets/sample_data_banner.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/settings_toggle_row.dart';
import '../../../../shared/widgets/time_of_day_sheet.dart';
import '../../application/reminder_schedule_status.dart';
import '../../data/notification_gateway.dart';
import '../../domain/notification_preferences.dart';
import '../../domain/reminder_override.dart';
import '../providers/notification_settings_providers.dart';
import '../providers/reminder_scheduling_providers.dart';
import '../providers/subscription_reminder_providers.dart';
import '../reminder_settings_copy.dart';
import '../widgets/reminder_permission_flow.dart';
import '../widgets/reminder_status_cards.dart';

/// Renewal-reminder settings (specification section 14.2): the master
/// switch with the deliberate permission flow, delivery status, reminder
/// days and time, the annual extra, lock-screen privacy, a preview, the
/// upcoming reminders and the limitations.
///
/// Opening it never asks for permission; it only reads the current status,
/// again whenever the app returns to the foreground.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen>
    with ReminderPermissionFlow {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(notificationPermissionProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _pickTime(NotificationPreferences preferences) async {
    final minute = await showTimeOfDaySheet(
      context,
      initialMinuteOfDay: preferences.reminderMinuteOfDay,
    );
    if (minute == null || !mounted) return;
    await updatePreferences(
      (current) => current.copyWith(reminderMinuteOfDay: minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(notificationSettingsProvider);
    final permissionValue = ref.watch(notificationPermissionProvider);
    final status = ref.watch(reminderSchedulingProvider);
    final updating = ref.watch(reminderUpdatingProvider);
    final sample = ref.watch(dataModeProvider) == DataMode.sample;
    // The device's platform (the cached theme may predate overrides).
    final platform = defaultTargetPlatform;
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    // Subscriptions that keep the reminder chosen before Phase 7 (section
    // 5.3): explained here, switched to Default from their details.
    ref.watch(subscriptionDataRevisionProvider);
    ref.watch(subscriptionRemindersProvider);
    final reminders = ref.read(subscriptionRemindersProvider.notifier);
    final legacyCount = ref
        .read(personalSubscriptionRepositoryProvider)
        .fetchAll()
        .where(
          (sub) =>
              !sub.isEnded &&
              reminders.effective(sub).origin == ReminderOverrideOrigin.legacy,
        )
        .length;

    final permission = permissionValue.value;
    final kind = ReminderSettingsCopy.statusKind(
      preferences: preferences,
      permission: permission,
      permissionUnreadable: permissionValue.hasError,
      status: status,
      updating: updating,
    );
    final denied = permission == NotificationPermission.denied;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.xs,
          AppSpacing.screenHorizontal,
          bottomInset + AppSpacing.xl,
        ),
        children: [
          ScreenHeader(
            title: ReminderSettingsCopy.title,
            onBack: () => context.canPop()
                ? context.pop()
                : context.go(AppDestination.settings.path),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            ReminderSettingsCopy.subtitle,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.textMuted,
            ),
          ),
          if (sample) ...[
            const SizedBox(height: AppSpacing.md),
            const SampleDataBanner(),
            const SizedBox(height: AppSpacing.xs),
            Text(
              ReminderSettingsCopy.sampleNote,
              style: AppTypography.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          ReminderStatusCard(
            preferences: preferences,
            kind: kind,
            status: status,
            busy: busy,
            denied: denied,
            onToggle: (on) => on ? turnOnReminders() : turnOffReminders(),
            onTurnOn: turnOnReminders,
            onAllow: allowNotifications,
            onRetry: () => retryReminders(kind),
          ),
          if (denied) ...[
            const SizedBox(height: AppSpacing.sm),
            ReminderDeniedCard(
              platform: platform,
              onOpenSettings: openNotificationSettings,
            ),
          ],
          const _SectionLabel('When'),
          _WhenCard(
            preferences: preferences,
            use24HourFormat: use24,
            onToggleDay: (day) => updatePreferences((current) {
              final days = {...current.offsetsDays};
              if (!days.remove(day)) days.add(day);
              return current.copyWith(offsetsDays: days);
            }),
            onRenewalDay: (on) => updatePreferences(
              (current) => current.copyWith(renewalDay: on),
            ),
            onPickTime: () => _pickTime(preferences),
          ),
          const _SectionLabel('Yearly plans'),
          AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            borderRadius: AppRadius.lgAll,
            child: SettingsToggleRow(
              title: 'Extra reminder 30 days before',
              caption:
                  'For yearly and other long plans, so there is time to '
                  'review them.',
              value: preferences.annualExtra,
              onChanged: (on) => updatePreferences(
                (current) => current.copyWith(annualExtra: on),
              ),
            ),
          ),
          const _SectionLabel('Lock screen'),
          AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            borderRadius: AppRadius.lgAll,
            child: SettingsToggleRow(
              title: 'Hide names and prices',
              caption: ReminderSettingsCopy.lockScreenCaption(platform),
              value: preferences.hideDetails,
              onChanged: (on) => updatePreferences(
                (current) => current.copyWith(hideDetails: on),
              ),
            ),
          ),
          const _SectionLabel('Preview'),
          _PreviewCard(
            preferences: preferences,
            platform: platform,
            use24HourFormat: use24,
          ),
          if (preferences.enabled &&
              kind != ReminderStatusKind.unavailable) ...[
            const _SectionLabel('Upcoming reminders'),
            _UpcomingCard(kind: kind, status: status, use24HourFormat: use24),
          ],
          if (legacyCount > 0) ...[
            const SizedBox(height: AppSpacing.lg),
            Semantics(
              container: true,
              child: Text(
                ReminderSettingsCopy.legacyNote(legacyCount),
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textMutedOnGradient,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          Text(
            ReminderSettingsCopy.footnote,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textMutedOnGradient,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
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

class _WhenCard extends StatelessWidget {
  const _WhenCard({
    required this.preferences,
    required this.use24HourFormat,
    required this.onToggleDay,
    required this.onRenewalDay,
    required this.onPickTime,
  });

  final NotificationPreferences preferences;
  final bool use24HourFormat;
  final ValueChanged<int> onToggleDay;
  final ValueChanged<bool> onRenewalDay;
  final VoidCallback onPickTime;

  @override
  Widget build(BuildContext context) {
    final warning = ReminderSettingsCopy.emptyDaysWarning(preferences);
    return AppCard(
      borderRadius: AppRadius.lgAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Days before a renewal', style: AppTypography.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              for (final day in ReminderOffsets.choices)
                ChoicePill(
                  label: day == 1 ? '1 day' : '$day days',
                  selected: preferences.offsetsDays.contains(day),
                  onSelected: () => onToggleDay(day),
                ),
            ],
          ),
          if (warning != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              container: true,
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ExcludeSemantics(
                    child: Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        LucideIcons.info,
                        size: AppSizes.iconSm,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(warning, style: AppTypography.bodySmall),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          SettingsToggleRow(
            title: 'On the renewal day',
            value: preferences.renewalDay,
            onChanged: onRenewalDay,
          ),
          const _Divider(),
          _TimeRow(
            value: ReminderSettingsCopy.time(
              preferences,
              use24HourFormat: use24HourFormat,
            ),
            onTap: onPickTime,
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: AppSpacing.xxs),
    child: SizedBox(
      height: AppSizes.hairline,
      child: ColoredBox(color: AppColors.border),
    ),
  );
}

class _TimeRow extends StatelessWidget {
  const _TimeRow({required this.value, required this.onTap});

  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: 'Reminder time, $value',
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: Row(
            children: [
              Expanded(
                child: Text('Reminder time', style: AppTypography.titleSmall),
              ),
              Text(
                value,
                style: AppTypography.titleSmall.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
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

class _PreviewCard extends ConsumerWidget {
  const _PreviewCard({
    required this.preferences,
    required this.platform,
    required this.use24HourFormat,
  });

  final NotificationPreferences preferences;
  final TargetPlatform platform;
  final bool use24HourFormat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = ReminderSettingsCopy.preview(
      preferences,
      today: ref.watch(todayProvider),
      currencyCode: ref.watch(preferredCurrencyProvider),
    );
    final offset = ReminderSettingsCopy.previewOffset(preferences);
    final time = ReminderSettingsCopy.time(
      preferences,
      use24HourFormat: use24HourFormat,
    );
    final when = offset == 0
        ? 'on the renewal day'
        : offset == 1
        ? '1 day before the renewal'
        : '$offset days before the renewal';
    final platformNote = platform == TargetPlatform.iOS
        ? "On the lock screen, iOS also follows your Show Previews setting."
        : 'On a secure lock screen, Android shows it without its contents.';
    return AppCard(
      color: AppColors.lavender,
      shadows: AppShadows.none,
      borderRadius: AppRadius.lgAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: 'Notification preview: ${content.title}. ${content.body}',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                borderRadius: AppRadius.lgAll,
                boxShadow: AppShadows.card,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BillfernLogo(
                    size: AppSizes.subscriptionIconSm,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'BILLFERN',
                                style: AppTypography.labelSmall,
                              ),
                            ),
                            Text(time, style: AppTypography.caption),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(content.title, style: AppTypography.titleSmall),
                        Text(content.body, style: AppTypography.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'An example, not one of your subscriptions. Reminders arrive at '
            '$time, $when. $platformNote',
            style: AppTypography.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _UpcomingCard extends StatelessWidget {
  const _UpcomingCard({
    required this.kind,
    required this.status,
    required this.use24HourFormat,
  });

  final ReminderStatusKind kind;
  final ReminderScheduleStatus status;
  final bool use24HourFormat;

  @override
  Widget build(BuildContext context) {
    final message = switch (kind) {
      ReminderStatusKind.blocked => 'Not scheduled: notifications are blocked.',
      ReminderStatusKind.permissionRequired =>
        'Not scheduled: allow notifications first.',
      ReminderStatusKind.checkingPermission ||
      ReminderStatusKind.updating => 'Updating…',
      ReminderStatusKind.noneUpcoming => 'None in the next 60 days.',
      _ when status.upcoming.isEmpty => 'None confirmed yet.',
      _ => null,
    };
    final more = status.upcomingTotal - status.upcoming.length;
    final later =
        status.hasRemindersBeyondWindow || status.unscheduledCount > 0;
    return AppCard(
      borderRadius: AppRadius.lgAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null)
            Text(message, style: AppTypography.bodyMedium)
          else ...[
            for (final reminder in status.upcoming)
              _UpcomingRow(
                reminder: reminder,
                use24HourFormat: use24HourFormat,
              ),
            if (more > 0)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  '$more more scheduled',
                  style: AppTypography.bodySmall,
                ),
              ),
          ],
          if (later && message == null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Later reminders are added whenever you open Billfern.',
              style: AppTypography.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _UpcomingRow extends StatelessWidget {
  const _UpcomingRow({required this.reminder, required this.use24HourFormat});

  final UpcomingReminder reminder;
  final bool use24HourFormat;

  @override
  Widget build(BuildContext context) {
    final local = reminder.fireAt.toLocal();
    final when =
        '${DateLabels.weekdayShortDate(local)} · '
        '${ClockTime.format(local.hour * 60 + local.minute, use24HourFormat: use24HourFormat)}';
    return Semantics(
      container: true,
      label: '$when. ${reminder.title}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(when, style: AppTypography.labelMedium),
            Text(reminder.title, style: AppTypography.bodySmall),
          ],
        ),
      ),
    );
  }
}
