import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/conversion_note.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/section_header.dart';
import '../../../../shared/widgets/subscription_logo.dart';
import '../../domain/insight.dart';
import '../../domain/insight_evidence.dart';
import '../insight_copy.dart';
import '../providers/insight_providers.dart';
import '../providers/insight_ui_providers.dart';
import '../widgets/evidence_facts.dart';
import '../widgets/insight_tile.dart';
import '../widgets/savings_scenario_sheet.dart';

/// One insight with its evidence, related subscriptions and actions
/// (review, dismiss or restore, explore a scenario). Reads the insight by id
/// from the current identity's providers, so after an account switch it
/// shows "no longer current" rather than another identity's data.
class InsightDetailScreen extends ConsumerWidget {
  const InsightDetailScreen({super.key, required this.insightId});

  final String insightId;

  void _back(BuildContext context) =>
      context.canPop() ? context.pop() : context.go(AppRoutes.insights);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = ref.watch(insightByIdProvider(insightId));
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
                title: entry == null
                    ? 'Insight'
                    : InsightCopy.title(entry.insight),
                onBack: () => _back(context),
              ),
              const SizedBox(height: AppSpacing.md),
              if (entry == null)
                EmptyStateCard(
                  icon: LucideIcons.circleCheck,
                  title: 'This insight is no longer current',
                  message:
                      'Its evidence changed, it expired, or it belongs to '
                      'data that is no longer shown.',
                  actions: [
                    SecondaryButton(
                      label: 'Back to insights',
                      onPressed: () => context.go(AppRoutes.insights),
                    ),
                  ],
                )
              else
                _InsightBody(
                  insight: entry.insight,
                  dismissed: entry.visibility == InsightVisibility.dismissed,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _InsightBody extends ConsumerWidget {
  const _InsightBody({required this.insight, required this.dismissed});

  final Insight insight;
  final bool dismissed;

  Future<void> _guard(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on Object {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that change. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(insightStateControllerProvider.notifier);
    final reviewed = ref.watch(reviewedSubscriptionIdsProvider);
    final current = {
      for (final sub in ref.watch(subscriptionsProvider)) sub.id: sub,
    };
    final related = [for (final id in insight.subscriptionIds) ?current[id]];
    final single = related.length == 1 ? related.single : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dismissed) ...[
          AppCard(
            color: AppColors.cream,
            shadows: AppShadows.none,
            child: Text(
              'You dismissed this insight. It returns if its evidence '
              'changes or it becomes more urgent.',
              style: AppTypography.bodySmall,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PriorityLabel(priority: insight.priority),
              const SizedBox(height: AppSpacing.sm),
              Text(
                InsightCopy.message(insight),
                style: AppTypography.bodyMedium,
              ),
              if (insight.isSample) ...[
                const SizedBox(height: AppSpacing.xs),
                Text('Sample data', style: AppTypography.caption),
              ],
              if (insight.evidence is OverlapEvidence) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Billfern can\'t see how you use these services. They may '
                  'serve different needs; keep any you value.',
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(title: 'Evidence'),
        const SizedBox(height: AppSpacing.sm),
        EvidenceFacts(evidence: insight.evidence),
        _EvidenceConversionNote(evidence: insight.evidence),
        if (related.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: 'Related subscriptions'),
          for (final sub in related) ...[
            const SizedBox(height: AppSpacing.sm),
            _RelatedSubscription(subscription: sub),
          ],
        ],
        const SizedBox(height: AppSpacing.xl),
        if (offersScenario(insight)) ...[
          PrimaryButton(
            label: 'Explore scenario',
            icon: LucideIcons.slidersHorizontal,
            onPressed: () => showSavingsScenarioSheet(
              context,
              initial: scenarioSelectionsFor(insight),
              onOpenDetails: (id) =>
                  context.go(AppRoutes.subscriptionDetails(id)),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (single != null && single.isActive) ...[
          SecondaryButton(
            label: reviewed.contains(single.id)
                ? 'Clear review mark'
                : 'Mark for review',
            icon: LucideIcons.bookmark,
            onPressed: () => _guard(
              context,
              () => reviewed.contains(single.id)
                  ? controller.clearReview(single.id)
                  : controller.markForReview(single.id),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        SecondaryButton(
          label: dismissed ? 'Restore insight' : 'Dismiss insight',
          icon: dismissed ? LucideIcons.undo2 : LucideIcons.eyeOff,
          onPressed: () => _guard(
            context,
            () => dismissed
                ? controller.restore(insight.id)
                : controller.dismiss(insight),
          ),
        ),
      ],
    );
  }
}

class _RelatedSubscription extends StatelessWidget {
  const _RelatedSubscription({required this.subscription});

  final Subscription subscription;

  @override
  Widget build(BuildContext context) {
    final price =
        '${CurrencyFormatter.format(subscription.price)}/'
        '${subscription.billingCycle.shortLabel}';
    return Semantics(
      container: true,
      button: true,
      label: '${subscription.name}, $price. Open details',
      onTap: () => context.go(AppRoutes.subscriptionDetails(subscription.id)),
      excludeSemantics: true,
      child: AppCard(
        onTap: () => context.go(AppRoutes.subscriptionDetails(subscription.id)),
        child: Row(
          children: [
            UserSubscriptionLogo(
              subscription: subscription,
              size: SubscriptionLogoSize.small,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(subscription.name, style: AppTypography.cardTitle),
            ),
            Text(price, style: AppTypography.labelLarge),
            const SizedBox(width: AppSpacing.xs),
            const Icon(
              LucideIcons.chevronRight,
              size: AppSizes.iconMd,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// How converted evidence figures were produced (mock rates are always
/// labelled as mock), and which subscriptions a total leaves out. Renders
/// nothing when no conversion is involved.
class _EvidenceConversionNote extends ConsumerWidget {
  const _EvidenceConversionNote({required this.evidence});

  final InsightEvidence evidence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rates = ref.watch(
      moneyConverterProvider.select(
        (c) => (mock: c.usesMockRates, stale: c.ratesAreStale),
      ),
    );
    final total = switch (evidence) {
      RenewalClusterEvidence(:final total) => total,
      BudgetEvidence(:final status) => status.spending,
      _ => null,
    };
    final excluded = total?.excludedCount ?? 0;
    if (!evidence.isEstimate && excluded == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: ConversionNote(
        isEstimate: evidence.isEstimate,
        usesMockRates: rates.mock,
        ratesAreStale: rates.stale,
        excludedCount: excluded,
        missingCurrencies: total?.missingCurrencies ?? const {},
      ),
    );
  }
}
