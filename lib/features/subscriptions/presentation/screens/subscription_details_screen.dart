import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../core/utils/date_math.dart';
import '../../../../shared/models/billing_cycle.dart';
import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/base_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/status_message.dart';
import '../../../../shared/widgets/confirmation_sheet.dart';
import '../../../../shared/widgets/conversion_note.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../../shared/widgets/subscription_logo.dart';
import '../../../account/domain/auth_models.dart';
import '../../../account/presentation/providers/account_providers.dart';
import '../../../notifications/data/notification_gateway.dart';
import '../../../notifications/presentation/providers/notification_settings_providers.dart';
import '../../../notifications/presentation/providers/subscription_reminder_providers.dart';
import '../../../notifications/presentation/subscription_reminder_copy.dart';
import '../../../notifications/presentation/widgets/subscription_reminder_sheet.dart';
import '../../domain/subscription_history_summary.dart';

/// Everything about one subscription, with edit, pause/resume and delete.
class SubscriptionDetailsScreen extends ConsumerWidget {
  const SubscriptionDetailsScreen({super.key, required this.subscriptionId});

  final String subscriptionId;

  void _back(BuildContext context) => context.canPop()
      ? context.pop()
      : context.go(AppDestination.subscriptions.path);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(subscriptionByIdProvider(subscriptionId));
    final sub =
        current ?? ref.watch(endedSubscriptionByIdProvider(subscriptionId));
    final ended = sub != null && sub.isEnded;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inset = math.max(
            AppSpacing.screenHorizontal,
            (constraints.maxWidth - AppSizes.contentMaxWidth) / 2,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(
              inset,
              AppSpacing.xs,
              inset,
              bottomInset + AppSpacing.xl,
            ),
            children: [
              ScreenHeader(
                title: sub?.name ?? 'Subscription',
                onBack: () => _back(context),
                trailing: sub == null || ended
                    ? null
                    : CircleIconButton(
                        icon: LucideIcons.pencil,
                        label: 'Edit ${sub.name}',
                        onPressed: () =>
                            context.push(AppRoutes.editSubscription(sub.id)),
                      ),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (sub == null)
                EmptyStateCard(
                  icon: LucideIcons.searchX,
                  title: 'Subscription not found',
                  message: 'It may have been deleted or removed from history.',
                  actions: [
                    SecondaryButton(
                      label: 'Back to subscriptions',
                      onPressed: () =>
                          context.go(AppDestination.subscriptions.path),
                    ),
                  ],
                )
              else if (ended) ...[
                _Hero(subscription: sub),
                const SizedBox(height: AppSpacing.md),
                _EndedFacts(subscription: sub),
                const SizedBox(height: AppSpacing.xl),
                _EndedActions(
                  subscription: sub,
                  onRemoved: () => _back(context),
                ),
              ] else ...[
                _Hero(subscription: sub),
                const SizedBox(height: AppSpacing.md),
                _Facts(subscription: sub),
                const SizedBox(height: AppSpacing.xl),
                _Actions(subscription: sub, onDeleted: () => _back(context)),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({required this.subscription});

  final Subscription subscription;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = subscription;
    final converter = ref.watch(moneyConverterProvider);
    // An ended subscription no longer costs anything: no monthly or yearly
    // estimates, only the last price it had.
    final foreign =
        !sub.isEnded && sub.currencyCode != converter.targetCurrency;
    final monthly = foreign
        ? converter.convert(sub.monthlyCost)
        : sub.monthlyCost;
    final annual = foreign ? converter.convert(sub.annualCost) : sub.annualCost;
    final approx = foreign ? '≈ ' : '';
    final price = CurrencyFormatter.format(sub.price);

    String? estimates;
    if (sub.isEnded) {
      estimates = 'Last price before it ended';
    } else if (monthly != null && annual != null) {
      final showMonthly =
          foreign || sub.billingCycle.kind != BillingCycleKind.monthly;
      estimates = [
        if (showMonthly)
          '$approx${CurrencyFormatter.format(monthly)} per month',
        '$approx${CurrencyFormatter.format(annual)} per year',
      ].join(' · ');
    }

    return AppCard(
      padding: AppSpacing.cardPaddingLarge,
      child: Column(
        children: [
          UserSubscriptionLogo(
            subscription: sub,
            size: SubscriptionLogoSize.large,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            sub.plan.isEmpty ? sub.category.label : sub.plan,
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _StatusPill(subscription: sub),
          const SizedBox(height: AppSpacing.md),
          Semantics(
            container: true,
            label: '$price ${sub.billingCycle.label.toLowerCase()}',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: price, style: AppTypography.amountLarge),
                    TextSpan(
                      text: '  ${sub.billingCycle.label}',
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
              ),
            ),
          ),
          if (estimates != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              estimates,
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall,
            ),
          ],
          if (foreign) ...[
            const SizedBox(height: AppSpacing.xxs),
            ConversionNote(
              isEstimate: monthly != null,
              usesMockRates: converter.usesMockRates,
              ratesAreStale: converter.ratesAreStale,
              excludedCount: monthly == null ? 1 : 0,
              missingCurrencies: monthly == null
                  ? {sub.currencyCode}
                  : const {},
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.subscription});

  final Subscription subscription;

  @override
  Widget build(BuildContext context) {
    final sub = subscription;
    final (label, background, foreground) = sub.isEnded
        ? ('Ended', AppColors.cream, AppColors.textPrimary)
        : sub.isActive
        ? ('Active', AppColors.mintSoft, AppColors.successStrong)
        : ('Paused', AppColors.lavender, AppColors.textPrimary);
    return Container(
      padding: AppSpacing.badgePadding,
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadius.pillAll,
        border: sub.isEnded ? Border.all(color: AppColors.borderStrong) : null,
      ),
      child: Text(
        label,
        style: AppTypography.labelMedium.copyWith(color: foreground),
      ),
    );
  }
}

class _Facts extends ConsumerWidget {
  const _Facts({required this.subscription});

  final Subscription subscription;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = subscription;
    final today = ref.watch(todayProvider);
    final renewal = sub.nextRenewal(today);
    final notes = sub.notes;

    final before = <(IconData, String, String)>[
      if (renewal != null)
        (
          LucideIcons.calendarDays,
          'Next renewal',
          '${DateLabels.weekdayDate(renewal)} · '
              '${DateLabels.relativeDays(DateMath.daysBetween(today, renewal))}',
        )
      else
        (
          LucideIcons.pause,
          'Paused since',
          DateLabels.weekdayDate(sub.pausedOn ?? today),
        ),
      (LucideIcons.repeat, 'Billing cycle', sub.billingCycle.label),
      (
        LucideIcons.wallet,
        'Charged in',
        '${sub.price.currency.name} (${sub.currencyCode})',
      ),
      (sub.category.icon, 'Category', sub.category.label),
    ];
    final after = <(IconData, String, String)>[
      if (sub.websiteDomain != null)
        (LucideIcons.globe, 'Website', sub.websiteDomain!),
      (
        LucideIcons.calendarClock,
        'Paying since',
        DateLabels.date(sub.startedOn),
      ),
      (LucideIcons.calendarPlus, 'Added', DateLabels.shortDate(sub.addedOn)),
    ];

    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xxs,
      ),
      child: Column(
        children: [
          for (var i = 0; i < before.length; i++) ...[
            if (i > 0) const Divider(),
            _FactRow(
              icon: before[i].$1,
              label: before[i].$2,
              value: before[i].$3,
            ),
          ],
          const Divider(),
          _ReminderFactRow(subscription: sub),
          for (final fact in after) ...[
            const Divider(),
            _FactRow(icon: fact.$1, label: fact.$2, value: fact.$3),
          ],
          if (notes != null) ...[
            const Divider(),
            _FactRow(
              icon: LucideIcons.stickyNote,
              label: 'Notes',
              value: notes,
            ),
          ],
        ],
      ),
    );
  }
}

/// The subscription's reminders (section 14.3): what is in force and where
/// it comes from; opens the Default / Off / Custom control.
class _ReminderFactRow extends ConsumerWidget {
  const _ReminderFactRow({required this.subscription});

  final Subscription subscription;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = subscription;
    final preferences = ref.watch(notificationSettingsProvider);
    final sample = ref.watch(dataModeProvider) == DataMode.sample;
    ref.watch(subscriptionRemindersProvider);
    final String value;
    final String caption;
    String? note;
    if (sample) {
      value = 'None for sample data';
      caption = 'Reminders come from your own subscriptions';
    } else {
      final choice = ref
          .read(subscriptionRemindersProvider.notifier)
          .effective(sub);
      // Read without prompting (never requests permission).
      final permission = ref.watch(notificationPermissionProvider).value;
      final summary = SubscriptionReminderCopy.summary(
        sub,
        preferences,
        choice,
        blocked: permission == NotificationPermission.denied,
      );
      value = summary.value;
      caption = summary.caption;
      note = summary.globalNote;
    }
    final label = [
      SubscriptionReminderCopy.title,
      value,
      caption,
      ?note,
    ].join('. ');
    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: () =>
          showSubscriptionReminderSheet(context, subscription: subscription),
      child: PressableScale(
        onPressed: () =>
            showSubscriptionReminderSheet(context, subscription: subscription),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  LucideIcons.bell,
                  size: AppSizes.iconMd,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        SubscriptionReminderCopy.title,
                        style: AppTypography.caption,
                      ),
                      Text(value, style: AppTypography.bodyMedium),
                      Text(caption, style: AppTypography.bodySmall),
                      if (note != null)
                        Text(note, style: AppTypography.bodySmall),
                    ],
                  ),
                ),
                const Icon(
                  LucideIcons.chevronRight,
                  size: AppSizes.iconMd,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: AppSizes.iconMd, color: AppColors.textMuted),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTypography.caption),
                  Text(value, style: AppTypography.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Actions extends ConsumerWidget {
  const _Actions({required this.subscription, required this.onDeleted});

  final Subscription subscription;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = subscription;
    final notifier = ref.read(subscriptionsProvider.notifier);

    Future<void> delete() async {
      final confirmed = await showConfirmationSheet(
        context,
        title: 'Delete ${sub.name}?',
        message:
            'This removes the subscription from your list, renewals and '
            'projections. If it counted in earlier months, it moves to '
            'Ended so that spending stays in your history. It does not '
            'cancel the service with the provider.',
        confirmLabel: 'Delete subscription',
        destructive: true,
      );
      if (!confirmed) return;
      final DeleteOutcome outcome;
      try {
        outcome = await notifier.delete(sub.id);
      } on Object {
        if (context.mounted) {
          showStatusMessage(context, DetailsCopy.changeFailed);
        }
        return;
      }
      if (!context.mounted) return;
      onDeleted();
      showStatusMessage(
        context,
        outcome == DeleteOutcome.ended
            ? '${sub.name} moved to Ended.'
            : '${sub.name} deleted.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SecondaryButton(
          label: sub.isActive ? 'Pause subscription' : 'Resume subscription',
          icon: sub.isActive ? LucideIcons.pause : LucideIcons.play,
          onPressed: () async {
            try {
              if (sub.isActive) {
                await notifier.pause(sub.id);
              } else {
                await notifier.resume(sub.id);
              }
            } on Object {
              if (context.mounted) {
                showStatusMessage(context, DetailsCopy.changeFailed);
              }
            }
          },
        ),
        if (sub.isActive) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Paused subscriptions stop counting towards future spending; '
            'past months stay in your history.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        BaseButton(
          label: 'Delete subscription',
          icon: LucideIcons.trash2,
          onPressed: delete,
          backgroundColor: AppColors.dangerSoft,
          foregroundColor: AppColors.dangerStrong,
        ),
      ],
    );
  }
}

/// Facts about an ended subscription: when it ran, the months it still
/// counts in and their estimated spending (never recorded payments).
class _EndedFacts extends ConsumerWidget {
  const _EndedFacts({required this.subscription});

  final Subscription subscription;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = subscription;
    final summary = SubscriptionHistorySummary.of(
      sub,
      today: ref.watch(todayProvider),
    );
    final notes = sub.notes;
    final facts = <(IconData, String, String)>[
      (LucideIcons.calendarX, 'Ended on', DateLabels.date(sub.endedOn!)),
      (
        LucideIcons.calendarClock,
        'Paying since',
        DateLabels.date(sub.startedOn),
      ),
      (LucideIcons.history, 'Counts in', EndedCopy.countedMonths(summary)),
      if (summary.hasHistory)
        (
          LucideIcons.wallet,
          'Estimated spending',
          EndedCopy.estimatedTotal(summary),
        ),
      (LucideIcons.repeat, 'Billing cycle', sub.billingCycle.label),
      (
        LucideIcons.banknote,
        'Charged in',
        '${sub.price.currency.name} (${sub.currencyCode})',
      ),
      (sub.category.icon, 'Category', sub.category.label),
      if (sub.websiteDomain != null)
        (LucideIcons.globe, 'Website', sub.websiteDomain!),
      if (notes != null) (LucideIcons.stickyNote, 'Notes', notes),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xxs,
          ),
          child: Column(
            children: [
              for (var i = 0; i < facts.length; i++) ...[
                if (i > 0) const Divider(),
                _FactRow(
                  icon: facts[i].$1,
                  label: facts[i].$2,
                  value: facts[i].$3,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          EndedCopy.estimateNote,
          style: AppTypography.caption.copyWith(
            color: AppColors.textMutedOnGradient,
          ),
        ),
      ],
    );
  }
}

class _EndedActions extends ConsumerStatefulWidget {
  const _EndedActions({required this.subscription, required this.onRemoved});

  final Subscription subscription;
  final VoidCallback onRemoved;

  @override
  ConsumerState<_EndedActions> createState() => _EndedActionsState();
}

class _EndedActionsState extends ConsumerState<_EndedActions> {
  bool _removing = false;

  Future<void> _remove() async {
    final sub = widget.subscription;
    final summary = SubscriptionHistorySummary.of(
      sub,
      today: ref.read(todayProvider),
    );
    final confirmed = await showConfirmationSheet(
      context,
      title: 'Remove ${sub.name} from history?',
      message: EndedCopy.removeConsequences(
        summary,
        sample: ref.read(dataModeProvider) == DataMode.sample,
        signedIn: ref.read(authControllerProvider) is SignedIn,
      ),
      confirmLabel: 'Remove from history',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _removing = true);
    final notifier = ref.read(subscriptionsProvider.notifier);
    bool removed;
    try {
      removed = await notifier.removeFromHistory(sub.id);
    } on Object {
      removed = false;
    }
    if (!mounted) return;
    setState(() => _removing = false);
    if (removed) {
      widget.onRemoved();
      showStatusMessage(context, '${sub.name} removed from history.');
    } else {
      showStatusMessage(context, EndedCopy.removeFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          EndedCopy.explanation,
          textAlign: TextAlign.center,
          style: AppTypography.caption.copyWith(
            color: AppColors.textMutedOnGradient,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        BaseButton(
          label: 'Remove from history',
          icon: LucideIcons.trash2,
          onPressed: _removing ? null : _remove,
          isLoading: _removing,
          backgroundColor: AppColors.dangerSoft,
          foregroundColor: AppColors.dangerStrong,
        ),
      ],
    );
  }
}

/// Wording for the details screen.
abstract final class DetailsCopy {
  static const changeFailed = "Couldn't save that change. Try again.";
}

/// Wording for ended subscriptions.
abstract final class EndedCopy {
  static const explanation =
      'Ended subscriptions stay here so earlier months keep the spending '
      'that counted then. They no longer renew, count towards your totals '
      'or need reminders.';

  static const estimateNote =
      'Estimated from the billing terms you entered. Billfern doesn\'t '
      'record actual payments.';

  static const removeFailed = "Couldn't remove it. Try again.";

  static String countedMonths(SubscriptionHistorySummary summary) {
    final range = monthRange(summary);
    if (range == null) return 'No months of spending';
    return '${months(summary.countedMonths)} · $range';
  }

  static String months(int count) => count == 1 ? '1 month' : '$count months';

  /// "Jan 2025 – Feb 2026", or one month; `null` without history.
  static String? monthRange(SubscriptionHistorySummary summary) {
    final first = summary.firstMonth;
    final last = summary.lastMonth;
    if (first == null || last == null) return null;
    return first == last
        ? DateLabels.monthYear(first)
        : '${DateLabels.monthYear(first)} – ${DateLabels.monthYear(last)}';
  }

  static String estimatedTotal(SubscriptionHistorySummary summary) => summary
      .estimatedTotals
      .map((total) => '≈ ${CurrencyFormatter.format(total)}')
      .join(' + ');

  static String removeConsequences(
    SubscriptionHistorySummary summary, {
    required bool sample,
    required bool signedIn,
  }) {
    final what = summary.hasHistory
        ? 'Its ${months(summary.countedMonths)} of estimated spending '
              '(${monthRange(summary)}) will no longer count in your '
              'dashboard, Analytics and Insights history.'
        : 'It will no longer appear in your history.';
    final where = sample
        ? 'Sample data changes are discarded when you leave sample data.'
        : signedIn
        ? 'It is also removed from your account, so your other devices '
              'remove it when they sync.'
        : 'It is removed from this device.';
    return '$what $where This can\'t be undone.';
  }
}
