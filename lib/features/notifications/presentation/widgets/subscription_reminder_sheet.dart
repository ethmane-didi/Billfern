import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/models/billing_cycle.dart';
import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/choice_pill.dart';
import '../../../../shared/widgets/settings_toggle_row.dart';
import '../../data/notification_gateway.dart';
import '../../domain/notification_preferences.dart';
import '../../domain/reminder_override.dart';
import '../../domain/reminder_rules.dart';
import '../providers/notification_settings_providers.dart';
import '../providers/subscription_reminder_providers.dart';
import '../reminder_settings_copy.dart';
import '../subscription_reminder_copy.dart';

/// A reminder choice before it belongs to a stored subscription (the add
/// form has no id yet).
@immutable
class ReminderChoice {
  const ReminderChoice(
    this.mode, {
    this.offsetsDays = const [],
    this.renewalDay = false,
    this.origin = ReminderOverrideOrigin.user,
  });

  factory ReminderChoice.of(ReminderOverride override) => ReminderChoice(
    override.mode,
    offsetsDays: override.offsetsDays,
    renewalDay: override.renewalDay,
    origin: override.origin,
  );

  /// Default: follow the global preferences.
  static const ReminderChoice inherit = ReminderChoice(
    ReminderOverrideMode.inherit,
  );

  final ReminderOverrideMode mode;
  final List<int> offsetsDays;
  final bool renewalDay;
  final ReminderOverrideOrigin origin;

  /// The stored record for [subscriptionId] (always a user choice).
  ReminderOverride toOverride(String subscriptionId) => switch (mode) {
    ReminderOverrideMode.inherit => ReminderOverride.inherit(subscriptionId),
    ReminderOverrideMode.off => ReminderOverride.off(subscriptionId),
    ReminderOverrideMode.custom => ReminderOverride.custom(
      subscriptionId,
      offsetsDays: offsetsDays,
      renewalDay: renewalDay,
    ),
  };

  /// Whether choosing this changes nothing for [current] (an imported
  /// choice kept as is stays imported).
  bool sameAs(ReminderOverride current) =>
      mode == current.mode &&
      listEquals(offsetsDays, current.offsetsDays) &&
      renewalDay == current.renewalDay;

  @override
  bool operator ==(Object other) =>
      other is ReminderChoice &&
      other.mode == mode &&
      listEquals(other.offsetsDays, offsetsDays) &&
      other.renewalDay == renewalDay &&
      other.origin == origin;

  @override
  int get hashCode =>
      Object.hash(mode, Object.hashAll(offsetsDays), renewalDay, origin);
}

/// Opens a subscription's reminder control from its details (section
/// 14.3). Every change is stored immediately for the active identity and
/// reconciled; a failed write shows a snackbar and keeps the previous
/// choice.
Future<void> showSubscriptionReminderSheet(
  BuildContext context, {
  required Subscription subscription,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) => _ReminderSheet(
    subscriptionId: subscription.id,
    cycle: subscription.billingCycle,
    draft: null,
  ),
);

/// The add and edit form's reminder control: returns the chosen value
/// (stored by the form after the subscription is saved), or `null` when
/// dismissed.
Future<ReminderChoice?> pickSubscriptionReminder(
  BuildContext context, {
  required ReminderChoice initial,
  required BillingCycle cycle,
}) => showModalBottomSheet<ReminderChoice>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) =>
      _ReminderSheet(subscriptionId: null, cycle: cycle, draft: initial),
);

class _ReminderSheet extends ConsumerStatefulWidget {
  const _ReminderSheet({
    required this.subscriptionId,
    required this.cycle,
    required this.draft,
  });

  /// Details mode: the stored subscription whose choice is edited live.
  final String? subscriptionId;
  final BillingCycle cycle;

  /// Form mode: the initial choice, returned on "Done".
  final ReminderChoice? draft;

  @override
  ConsumerState<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<_ReminderSheet> {
  ReminderChoice? _draft;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
  }

  bool get _isForm => widget.subscriptionId == null;

  Future<void> _choose(ReminderChoice next, ReminderChoice current) async {
    if (_isForm) {
      setState(() => _draft = next);
      return;
    }
    if (_saving || next == current) return;
    setState(() => _saving = true);
    final result = await ref
        .read(subscriptionRemindersProvider.notifier)
        .set(next.toOverride(widget.subscriptionId!));
    if (!mounted) return;
    setState(() => _saving = false);
    if (result == ReminderSaveResult.failed) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text(SubscriptionReminderCopy.saveFailed)),
        );
    }
  }

  void _openSettings() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(AppRoutes.notifications);
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(notificationSettingsProvider);
    final permission = ref.watch(notificationPermissionProvider).value;
    final sample = ref.watch(dataModeProvider) == DataMode.sample;
    final Subscription? subscription;
    final ReminderChoice current;
    if (_isForm) {
      subscription = null;
      current = _draft ?? ReminderChoice.inherit;
    } else {
      ref.watch(subscriptionsProvider);
      subscription = ref
          .read(personalSubscriptionRepositoryProvider)
          .fetchAll()
          .where((s) => s.id == widget.subscriptionId)
          .firstOrNull;
      ref.watch(subscriptionRemindersProvider);
      current = subscription == null
          ? ReminderChoice.inherit
          : ReminderChoice.of(
              ref
                  .read(subscriptionRemindersProvider.notifier)
                  .effective(subscription),
            );
    }
    // Sample subscriptions (and ones that no longer exist) never get
    // reminders: the control is read-only then.
    final editable = _isForm || (!sample && subscription != null);
    final limit = ReminderRules.minimumCycleDays(widget.cycle);
    final available = [
      for (final day in ReminderOffsets.choices)
        if (day < limit) day,
    ];
    final unavailable = [
      for (final day in ReminderOffsets.choices)
        if (day >= limit) day,
    ];

    void select(ReminderOverrideMode mode) {
      if (mode == current.mode) return;
      _choose(switch (mode) {
        ReminderOverrideMode.custom => ReminderChoice(
          mode,
          // Start from the days in force, limited to this billing period.
          offsetsDays: [
            for (final day in preferences.offsetsDays)
              if (day < limit) day,
          ],
          renewalDay: preferences.renewalDay,
        ),
        _ => ReminderChoice(mode),
      }, current);
    }

    void toggleDay(int day) {
      final days = {...current.offsetsDays};
      if (!days.remove(day)) days.add(day);
      _choose(
        ReminderChoice(
          ReminderOverrideMode.custom,
          offsetsDays: (days.toList()..sort()),
          renewalDay: current.renewalDay,
        ),
        current,
      );
    }

    final custom = current.mode == ReminderOverrideMode.custom;
    final noDays = custom && current.offsetsDays.isEmpty && !current.renewalDay;
    final legacy = current.origin == ReminderOverrideOrigin.legacy;
    final blocked =
        preferences.enabled && permission == NotificationPermission.denied;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          0,
          AppSpacing.screenHorizontal,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              child: Text(
                subscription == null
                    ? SubscriptionReminderCopy.title
                    : '${SubscriptionReminderCopy.title} for '
                          '${subscription.name}',
                style: AppTypography.sectionTitle,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              SubscriptionReminderCopy.defaultSummary(preferences),
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            if (sample && !_isForm) ...[
              const SizedBox(height: AppSpacing.sm),
              const _Note(
                icon: LucideIcons.flaskConical,
                text: SubscriptionReminderCopy.sampleNote,
              ),
            ],
            if (legacy && editable) ...[
              const SizedBox(height: AppSpacing.sm),
              const _Note(
                icon: LucideIcons.history,
                text: SubscriptionReminderCopy.legacyNote,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (editable)
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final mode in ReminderOverrideMode.values)
                    ChoicePill(
                      label: SubscriptionReminderCopy.modeLabel(mode),
                      selected: current.mode == mode,
                      onSelected: () => select(mode),
                    ),
                ],
              ),
            if (editable && custom) ...[
              const SizedBox(height: AppSpacing.md),
              Text('Days before a renewal', style: AppTypography.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final day in available)
                    ChoicePill(
                      label: day == 1 ? '1 day' : '$day days',
                      selected: current.offsetsDays.contains(day),
                      onSelected: () => toggleDay(day),
                    ),
                ],
              ),
              if (unavailable.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  SubscriptionReminderCopy.clampCaption(unavailable),
                  style: AppTypography.bodySmall,
                ),
              ],
              const SizedBox(height: AppSpacing.xs),
              SettingsToggleRow(
                title: 'On the renewal day',
                value: current.renewalDay,
                onChanged: (on) => _choose(
                  ReminderChoice(
                    ReminderOverrideMode.custom,
                    offsetsDays: current.offsetsDays,
                    renewalDay: on,
                  ),
                  current,
                ),
              ),
              if (noDays)
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    SubscriptionReminderCopy.noneSelected,
                    style: AppTypography.bodySmall,
                  ),
                ),
            ],
            if (!preferences.enabled) ...[
              const SizedBox(height: AppSpacing.md),
              const _Note(
                icon: LucideIcons.bellOff,
                text: SubscriptionReminderCopy.globalOff,
              ),
            ] else if (blocked) ...[
              const SizedBox(height: AppSpacing.md),
              const _Note(
                icon: LucideIcons.bellOff,
                text: ReminderSettingsCopy.blockedSummary,
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            if (_isForm)
              PrimaryButton(
                label: 'Done',
                onPressed: () => Navigator.of(context).pop(current),
              )
            else
              PrimaryButton(
                label: 'Done',
                onPressed: () => Navigator.of(context).pop(),
              ),
            if (!_isForm) ...[
              const SizedBox(height: AppSpacing.sm),
              SecondaryButton(
                label: 'Reminder settings',
                icon: LucideIcons.settings2,
                onPressed: _openSettings,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                icon,
                size: AppSizes.iconSm,
                color: AppColors.textMuted,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: Text(text, style: AppTypography.bodySmall)),
        ],
      ),
    );
  }
}
