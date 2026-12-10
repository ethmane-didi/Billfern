// The read-only parts of an ended subscription's details screen: its
// history facts and "Remove from history".
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/base_button.dart';
import '../../../../shared/widgets/confirmation_sheet.dart';
import '../../../../shared/widgets/status_message.dart';
import '../../../account/domain/auth_models.dart';
import '../../../account/presentation/providers/account_providers.dart';
import '../../domain/subscription_history_summary.dart';
import '../ended_copy.dart';
import 'detail_fact_row.dart';

/// Facts about an ended subscription: when it ran, the months it still
/// counts in and their estimated spending (never recorded payments).
class EndedSubscriptionFacts extends ConsumerWidget {
  const EndedSubscriptionFacts({super.key, required this.subscription});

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
                DetailFactRow(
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

class EndedSubscriptionActions extends ConsumerStatefulWidget {
  const EndedSubscriptionActions({
    super.key,
    required this.subscription,
    required this.onRemoved,
  });

  final Subscription subscription;
  final VoidCallback onRemoved;

  @override
  ConsumerState<EndedSubscriptionActions> createState() =>
      _EndedSubscriptionActionsState();
}

class _EndedSubscriptionActionsState
    extends ConsumerState<EndedSubscriptionActions> {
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
