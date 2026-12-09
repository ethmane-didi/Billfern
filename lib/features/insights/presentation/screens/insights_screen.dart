import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/conversion_note.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/sample_data_banner.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/section_header.dart';
import '../../../dashboard/presentation/providers/dashboard_providers.dart';
import '../../domain/insight.dart';
import '../insight_presentation.dart';
import '../providers/insight_providers.dart';
import '../providers/insight_ui_providers.dart';
import '../widgets/budget_overview_card.dart';
import '../widgets/insight_tile.dart';
import '../widgets/savings_overview_card.dart';
import '../widgets/savings_scenario_sheet.dart';
import '../../../membership/presentation/widgets/subscription_limit_sheet.dart';

/// "Your insights": the featured savings scenario, priority
/// recommendations, spending patterns, renewals, the monthly budget and
/// dismissed insights. Every figure comes from the insight providers, which
/// follow the current identity and data mode.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  /// Recommendations shown before the grouped sections.
  static const int priorityCount = 5;

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  bool _showDismissed = false;

  void _back() => context.canPop()
      ? context.pop()
      : context.go(AppDestination.analytics.path);

  void _openInsight(Insight insight) =>
      context.push(AppRoutes.insightDetails(insight.id));

  void _openSubscription(String id) =>
      context.go(AppRoutes.subscriptionDetails(id));

  Future<void> _openScenario() {
    final featured = ref.read(featuredSavingsProvider);
    return showSavingsScenarioSheet(
      context,
      initial: featured == null
          ? const []
          : scenarioSelectionsFor(featured.insight),
      onOpenDetails: _openSubscription,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasSubscriptions = ref.watch(subscriptionsProvider).isNotEmpty;
    final feed = ref.watch(insightFeedProvider);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final priority = feed.visible.take(InsightsScreen.priorityCount).toList();
    final rest = feed.visible.skip(InsightsScreen.priorityCount);
    final renewals = [
      for (final insight in rest)
        if (renewalKinds.contains(insight.kind)) insight,
    ];
    final patterns = [
      for (final insight in rest)
        if (!renewalKinds.contains(insight.kind) &&
            insight.kind != InsightKind.budgetNearLimit &&
            insight.kind != InsightKind.budgetExceeded)
          insight,
    ];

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
              ScreenHeader(title: 'Your insights', onBack: _back),
              Text(
                'Understand your spending',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              const SampleDataBanner(),
              const SizedBox(height: AppSpacing.sm),
              if (!hasSubscriptions)
                const _EmptyInsights()
              else ...[
                SavingsOverviewCard(onExplore: _openScenario),
                const SizedBox(height: AppSpacing.xl),
                const SectionHeader(
                  title: 'Priority recommendations',
                  subtitle:
                      'Rule-based, from your subscription list. Billfern '
                      'can\'t see how often you use a service.',
                ),
                const SizedBox(height: AppSpacing.sm),
                if (priority.isEmpty)
                  const _Quiet(
                    'Nothing needs your attention right now. New insights '
                    'appear as your subscriptions change.',
                  ),
                for (final insight in priority) ...[
                  InsightTile(
                    insight: insight,
                    onTap: () => _openInsight(insight),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Spending patterns'),
                const SizedBox(height: AppSpacing.sm),
                const _CategoryConcentration(),
                for (final insight in patterns) ...[
                  const SizedBox(height: AppSpacing.sm),
                  InsightTile(
                    insight: insight,
                    onTap: () => _openInsight(insight),
                  ),
                ],
                if (renewals.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xl),
                  const SectionHeader(title: 'Upcoming renewals'),
                  for (final insight in renewals) ...[
                    const SizedBox(height: AppSpacing.sm),
                    InsightTile(
                      insight: insight,
                      onTap: () => _openInsight(insight),
                    ),
                  ],
                ],
                const SizedBox(height: AppSpacing.xl),
                const SectionHeader(title: 'Monthly budget'),
                const SizedBox(height: AppSpacing.sm),
                BudgetOverviewCard(
                  onEdit: () => context.push(AppRoutes.budgetEditor),
                ),
                const SizedBox(height: AppSpacing.xl),
                SectionHeader(
                  title: 'Dismissed',
                  subtitle: feed.dismissed.isEmpty
                      ? 'Dismissed insights return if their evidence changes '
                            'or becomes more urgent.'
                      : null,
                  actionLabel: feed.dismissed.isEmpty
                      ? null
                      : _showDismissed
                      ? 'Hide'
                      : 'Show dismissed (${feed.dismissed.length})',
                  onAction: () =>
                      setState(() => _showDismissed = !_showDismissed),
                ),
                if (_showDismissed)
                  for (final insight in feed.dismissed) ...[
                    const SizedBox(height: AppSpacing.sm),
                    InsightTile(
                      insight: insight,
                      onTap: () => _openInsight(insight),
                    ),
                  ],
                const SizedBox(height: AppSpacing.lg),
                const _ConversionFooter(),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _EmptyInsights extends ConsumerWidget {
  const _EmptyInsights();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EmptyStateCard(
      icon: LucideIcons.lightbulb,
      title: 'No insights yet',
      message:
          'Add subscriptions to see overlaps, price changes, renewals, '
          'savings scenarios and your monthly budget.',
      actions: [
        PrimaryButton(
          label: 'Add subscription',
          icon: LucideIcons.plus,
          onPressed: () {
            if (canAddSubscription(context, ref)) {
              context.push(AppRoutes.addSubscription);
            }
          },
        ),
        SecondaryButton(
          label: 'Explore sample data',
          icon: LucideIcons.flaskConical,
          onPressed: () =>
              ref.read(dataModeProvider.notifier).set(DataMode.sample),
        ),
      ],
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Text(
        message,
        style: AppTypography.bodySmall.copyWith(color: AppColors.textMuted),
      ),
    );
  }
}

/// The largest category's share, from the dashboard's own breakdown.
class _CategoryConcentration extends ConsumerWidget {
  const _CategoryConcentration();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final breakdown = ref.watch(categoryBreakdownProvider);
    if (breakdown.isEmpty) {
      return const _Quiet('No active spending to break down this month.');
    }
    final top = breakdown.first;
    final name = top.category?.label ?? 'Other';
    return _Quiet(
      '$name is your largest category: ${top.percent}% of monthly recurring '
      'spending across ${top.subscriptionCount} '
      '${top.subscriptionCount == 1 ? 'subscription' : 'subscriptions'}.',
    );
  }
}

class _ConversionFooter extends ConsumerWidget {
  const _ConversionFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final converter = ref.watch(moneyConverterProvider);
    final status = ref.watch(budgetStatusProvider);
    final spending = status.spending;
    if (!spending.isConverted && spending.isComplete) {
      return const SizedBox.shrink();
    }
    return ConversionNote(
      isEstimate: spending.isConverted,
      usesMockRates: converter.usesMockRates,
      ratesAreStale: converter.ratesAreStale,
      excludedCount: spending.excludedCount,
      missingCurrencies: spending.missingCurrencies,
    );
  }
}
