import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/clock_time.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../../shared/widgets/sample_data_banner.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/subscription_logo.dart';
import '../../application/reminder_schedule_status.dart';
import '../../data/notification_gateway.dart';
import '../../domain/planned_reminder.dart';
import '../providers/notification_settings_providers.dart';
import '../providers/reminder_scheduling_providers.dart';
import '../reminder_settings_copy.dart';
import '../widgets/reminder_permission_flow.dart';
import '../widgets/reminder_status_cards.dart';

/// Wording of the notification centre.
abstract final class NotificationCentreCopy {
  static const String title = 'Notifications';
  static const String subtitle =
      'Renewal reminders confirmed on this phone, and their status.';
  static const String scheduledTitle = 'Scheduled reminders';
  static const String purposeTitle = 'Know before you pay';
  static const String purposeMessage =
      'Turn on renewal reminders and Billfern lets you know a few days '
      'before a subscription renews, so there is time to review it. '
      'Reminders are created on this phone; nothing is sent anywhere.';
  static const String hiddenDetails =
      'Your notifications hide names and prices. They are shown here, '
      'inside Billfern, only.';
  static const String sampleNote =
      'Reminders come from your own subscriptions, never from sample data. '
      'Exit sample data to open them.';
  static const String noneTitle = 'No reminders in the next 60 days';
  static const String noneMessage =
      'None of your subscriptions renew in the next 60 days on the days you '
      'chose. Nothing is wrong: reminders are added as renewals come closer.';
  static const String later =
      'Later reminders are added whenever you open Billfern.';
  static const String about =
      'Scheduled reminders are waiting on this phone and haven\'t been shown '
      'yet. Upcoming renewals without a reminder are in Subscriptions. '
      'Notifications that were already shown are in your phone\'s '
      'notification centre: Billfern doesn\'t keep a history of them.';

  /// The list message for states without confirmed reminders, or `null`.
  static String? listMessage(ReminderStatusKind kind) => switch (kind) {
    ReminderStatusKind.unavailable =>
      "Reminders aren't available on this device.",
    ReminderStatusKind.blocked =>
      'Nothing is scheduled while notifications are turned off for '
          'Billfern.',
    ReminderStatusKind.permissionRequired =>
      'Nothing is scheduled until you allow notifications.',
    ReminderStatusKind.permissionUnreadable =>
      "Billfern couldn't check whether it may show notifications.",
    ReminderStatusKind.checkingPermission ||
    ReminderStatusKind.updating => 'Updating reminders…',
    ReminderStatusKind.updateFailed ||
    ReminderStatusKind.zoneDeferred ||
    ReminderStatusKind.isolationPending =>
      "Reminders couldn't be confirmed yet. Billfern will try again.",
    ReminderStatusKind.off ||
    ReminderStatusKind.noneUpcoming ||
    ReminderStatusKind.scheduled ||
    ReminderStatusKind.partial => null,
  };

  /// "3 days before", "On the renewal day", "30 days before · yearly plan".
  static String offset(UpcomingReminder reminder) {
    final days = reminder.offsetDays;
    final base = days == 0
        ? 'On the renewal day'
        : days == 1
        ? '1 day before'
        : '$days days before';
    return reminder.kind == ReminderKind.annualExtra
        ? '$base · yearly plan'
        : base;
  }
}

/// The notification centre (N5, an approved scope addition): reminder and
/// permission status, and the reminders the operating system has
/// **confirmed** as scheduled, with the subscription, its expected charge
/// in its own currency, the renewal date and when the reminder fires.
///
/// - Only confirmed reminders are listed (the last reconcile's verified
///   pending list); planned renewals are never shown as scheduled.
/// - There is no delivered-notification history: Billfern doesn't record
///   which notifications were shown, and says so.
/// - Opening it never asks for permission; it only reads the status, again
///   on resume. Turning reminders on uses the N4 flow.
/// - Subscriptions are looked up in the active identity's own personal
///   repository; sample data is never listed.
class NotificationCentreScreen extends ConsumerStatefulWidget {
  const NotificationCentreScreen({super.key});

  @override
  ConsumerState<NotificationCentreScreen> createState() =>
      _NotificationCentreScreenState();
}

class _NotificationCentreScreenState
    extends ConsumerState<NotificationCentreScreen>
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

  void _openSettings() => context.go(AppRoutes.notifications);

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(notificationSettingsProvider);
    final permissionValue = ref.watch(notificationPermissionProvider);
    final status = ref.watch(reminderSchedulingProvider);
    final updating = ref.watch(reminderUpdatingProvider);
    final sample = ref.watch(dataModeProvider) == DataMode.sample;
    // Personal subscriptions of the active identity, refreshed on every
    // change (including sync pulls), never sample data.
    ref.watch(subscriptionDataRevisionProvider);
    final personal = {
      for (final sub
          in ref.watch(personalSubscriptionRepositoryProvider).fetchAll())
        sub.id: sub,
    };
    final platform = defaultTargetPlatform;
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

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
            title: NotificationCentreCopy.title,
            onBack: () => context.canPop()
                ? context.pop()
                : context.go(AppDestination.home.path),
            trailing: CircleIconButton(
              icon: LucideIcons.settings2,
              label: 'Reminder settings',
              onPressed: _openSettings,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            NotificationCentreCopy.subtitle,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.textMuted,
            ),
          ),
          if (sample) ...[
            const SizedBox(height: AppSpacing.md),
            const SampleDataBanner(),
            const SizedBox(height: AppSpacing.xs),
            Text(NotificationCentreCopy.sampleNote, style: _onGradient),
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
          if (kind == ReminderStatusKind.off) ...[
            const SizedBox(height: AppSpacing.sm),
            const _PurposeCard(),
          ] else ...[
            const _SectionLabel(NotificationCentreCopy.scheduledTitle),
            _ScheduledSection(
              kind: kind,
              status: status,
              personal: personal,
              hideDetails: preferences.hideDetails,
              sample: sample,
              use24HourFormat: use24,
              onOpenSettings: _openSettings,
            ),
          ],
          const _SectionLabel('About notifications'),
          Text(NotificationCentreCopy.about, style: _onGradient),
          const SizedBox(height: AppSpacing.sm),
          Text(ReminderSettingsCopy.footnote, style: _onGradient),
          const SizedBox(height: AppSpacing.lg),
          SecondaryButton(
            label: 'Reminder settings',
            icon: LucideIcons.settings2,
            onPressed: _openSettings,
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

/// Small copy drawn directly on the background gradient (AA on its darker
/// stops).
TextStyle get _onGradient =>
    AppTypography.bodySmall.copyWith(color: AppColors.textMutedOnGradient);

class _PurposeCard extends StatelessWidget {
  const _PurposeCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.cream,
      shadows: AppShadows.none,
      borderRadius: AppRadius.lgAll,
      border: Border.all(color: AppColors.border),
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              NotificationCentreCopy.purposeTitle,
              style: AppTypography.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              NotificationCentreCopy.purposeMessage,
              style: AppTypography.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduledSection extends StatelessWidget {
  const _ScheduledSection({
    required this.kind,
    required this.status,
    required this.personal,
    required this.hideDetails,
    required this.sample,
    required this.use24HourFormat,
    required this.onOpenSettings,
  });

  final ReminderStatusKind kind;
  final ReminderScheduleStatus status;
  final Map<String, Subscription> personal;
  final bool hideDetails;
  final bool sample;
  final bool use24HourFormat;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final message = NotificationCentreCopy.listMessage(kind);
    if (message != null) {
      return AppCard(
        borderRadius: AppRadius.lgAll,
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Row(
            children: [
              const ExcludeSemantics(
                child: Icon(
                  LucideIcons.clock,
                  size: AppSizes.iconSm,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: Text(message, style: AppTypography.bodyMedium)),
            ],
          ),
        ),
      );
    }
    final reminders = status.scheduled;
    if (kind == ReminderStatusKind.noneUpcoming || reminders.isEmpty) {
      return EmptyStateCard(
        icon: LucideIcons.calendarCheck,
        title: NotificationCentreCopy.noneTitle,
        message: NotificationCentreCopy.noneMessage,
        actions: [
          SecondaryButton(
            label: 'Change reminder days',
            icon: LucideIcons.slidersHorizontal,
            onPressed: onOpenSettings,
          ),
        ],
      );
    }
    final later =
        status.hasRemindersBeyondWindow || status.unscheduledCount > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hideDetails) ...[
          Text(NotificationCentreCopy.hiddenDetails, style: _onGradient),
          const SizedBox(height: AppSpacing.xs),
        ],
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xxs,
          ),
          borderRadius: AppRadius.lgAll,
          child: Column(
            children: [
              for (var i = 0; i < reminders.length; i++) ...[
                if (i > 0) const Divider(),
                _ReminderRow(
                  reminder: reminders[i],
                  subscription: personal[reminders[i].subscriptionId],
                  canOpen: !sample,
                  use24HourFormat: use24HourFormat,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          reminders.length == 1
              ? '1 reminder confirmed for the next 60 days.'
              : '${reminders.length} reminders confirmed for the next 60 '
                    'days.',
          style: _onGradient,
        ),
        if (later) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(NotificationCentreCopy.later, style: _onGradient),
        ],
      ],
    );
  }
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow({
    required this.reminder,
    required this.subscription,
    required this.canOpen,
    required this.use24HourFormat,
  });

  final UpcomingReminder reminder;

  /// `null` when it is no longer in the list (removed since the last
  /// reconcile, which is already on its way).
  final Subscription? subscription;
  final bool canOpen;
  final bool use24HourFormat;

  @override
  Widget build(BuildContext context) {
    final sub = subscription;
    final local = reminder.fireAt.toLocal();
    final fires =
        '${DateLabels.weekdayShortDate(local)} · '
        '${ClockTime.format(local.hour * 60 + local.minute, use24HourFormat: use24HourFormat)}';
    final renewal = reminder.renewalDate;
    final name = sub?.name ?? 'A subscription';
    final renews = [
      if (renewal != null) 'Renews ${DateLabels.weekdayShortDate(renewal)}',
      if (sub != null) CurrencyFormatter.format(sub.price),
    ].join(' · ');
    final when = 'Reminder $fires · ${NotificationCentreCopy.offset(reminder)}';
    final open = canOpen && sub != null
        ? () => context.go(AppRoutes.subscriptionDetails(sub.id))
        : null;

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            if (sub != null)
              UserSubscriptionLogo(
                subscription: sub,
                size: SubscriptionLogoSize.small,
              )
            else
              Container(
                width: AppSizes.subscriptionIconSm,
                height: AppSizes.subscriptionIconSm,
                decoration: const BoxDecoration(
                  color: AppColors.lavender,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.bell,
                  size: AppSizes.iconSm,
                  color: AppColors.textPrimary,
                ),
              ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: AppTypography.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (renews.isNotEmpty)
                    Text(renews, style: AppTypography.bodySmall),
                  Text(
                    when,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (open != null) ...[
              const SizedBox(width: AppSpacing.xs),
              const Icon(
                LucideIcons.chevronRight,
                size: AppSizes.iconMd,
                color: AppColors.textMuted,
              ),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      button: open != null,
      label: '$name. ${renews.isEmpty ? '' : '$renews. '}$when',
      onTap: open,
      excludeSemantics: true,
      child: open == null ? row : PressableScale(onPressed: open, child: row),
    );
  }
}
