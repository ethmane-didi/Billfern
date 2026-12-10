import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/money/money.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../data/purchase_provider.dart';
import '../../domain/membership.dart';
import '../../domain/membership_savings.dart';
import '../membership_copy.dart';
import '../providers/membership_providers.dart';

/// The plan choices on the plans screen, or a message while they load,
/// fail or can't be offered.
class PaywallPlans extends StatelessWidget {
  const PaywallPlans({
    super.key,
    required this.result,
    required this.available,
    required this.selectedId,
    required this.enabled,
    required this.onSelected,
    required this.onRetry,
  });

  final OffersResult? result;
  final bool available;
  final String? selectedId;
  final bool enabled;
  final ValueChanged<String> onSelected;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    if (!available || result is OffersUnavailable) {
      return const _Message(
        icon: LucideIcons.info,
        text: MembershipCopy.purchasesUnavailable,
      );
    }
    return switch (result) {
      null => const _Message(
        icon: LucideIcons.hourglass,
        text: MembershipCopy.loadingPlans,
      ),
      OffersFailed(:final failure) => _Message(
        icon: LucideIcons.circleAlert,
        text: MembershipCopy.failure(failure),
        action: SecondaryButton(label: 'Try again', onPressed: onRetry),
      ),
      OffersLoaded(:final offers) when offers.isEmpty => _Message(
        icon: LucideIcons.info,
        text: MembershipCopy.noPlans,
        action: SecondaryButton(label: 'Try again', onPressed: onRetry),
      ),
      OffersLoaded(:final offers) => _PlanList(
        offers: offers,
        selectedId: selectedId,
        enabled: enabled,
        onSelected: onSelected,
      ),
      OffersUnavailable() => const SizedBox.shrink(),
    };
  }
}

class _PlanList extends StatelessWidget {
  const _PlanList({
    required this.offers,
    required this.selectedId,
    required this.enabled,
    required this.onSelected,
  });

  final List<MembershipOffer> offers;
  final String? selectedId;
  final bool enabled;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    MembershipOffer? monthly;
    MembershipOffer? yearly;
    for (final offer in offers) {
      if (offer.period == BillingPeriod.monthly) monthly ??= offer;
      if (offer.period == BillingPeriod.yearly) yearly ??= offer;
    }
    final saving = MembershipSavings.yearlyPercent(
      monthlyMicros: monthly?.priceMicros,
      monthlyCurrency: monthly?.currencyCode,
      yearlyMicros: yearly?.priceMicros,
      yearlyCurrency: yearly?.currencyCode,
    );
    // Sorted yearly first (the default), then monthly.
    final ordered = [
      ...offers.where((o) => o.period == BillingPeriod.yearly),
      ...offers.where((o) => o.period != BillingPeriod.yearly),
    ];
    return Semantics(
      container: true,
      label: 'Billfern Pro plans',
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final offer in ordered) ...[
            _PlanOption(
              offer: offer,
              selected: offer.id == selectedId,
              enabled: enabled,
              saving: offer.period == BillingPeriod.yearly ? saving : null,
              onTap: () => onSelected(offer.id),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

class _PlanOption extends StatelessWidget {
  const _PlanOption({
    required this.offer,
    required this.selected,
    required this.enabled,
    required this.saving,
    required this.onTap,
  });

  final MembershipOffer offer;
  final bool selected;
  final bool enabled;
  final int? saving;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final saving = this.saving;
    final perMonth = offer.period == BillingPeriod.yearly
        ? MembershipPricing.monthlyEquivalent(
            offer.priceMicros,
            offer.currencyCode,
          )
        : null;
    final perMonthText = perMonth == null
        ? null
        : MembershipOfferFormat.perMonth(offer, perMonth);
    final title = MembershipCopy.period(offer.period);
    final price =
        '${offer.priceLabel} ${MembershipCopy.perPeriod(offer.period)}';
    final label = [
      title,
      price,
      ?perMonthText,
      if (saving != null) MembershipCopy.savingDetail(saving),
    ].join(', ');

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: PressableScale(
        onPressed: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppRadius.lgAll,
            border: Border.all(
              color: selected ? AppColors.midnight : AppColors.border,
              width: selected ? AppSizes.hairline * 2 : AppSizes.hairline,
            ),
            boxShadow: AppShadows.card,
          ),
          child: Row(
            children: [
              Icon(
                selected ? LucideIcons.circleCheck : LucideIcons.circle,
                size: AppSizes.iconMd,
                color: selected ? AppColors.textPrimary : AppColors.textMuted,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title, style: AppTypography.titleSmall),
                        if (saving != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: AppSpacing.xxs / 2,
                            ),
                            decoration: const BoxDecoration(
                              color: AppColors.yellow,
                              borderRadius: AppRadius.pillAll,
                            ),
                            child: Text(
                              MembershipCopy.saving(saving),
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.textOnAccent,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(price, style: AppTypography.bodyMedium),
                    if (perMonthText != null)
                      Text(perMonthText, style: AppTypography.caption),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    icon,
                    size: AppSizes.iconMd,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(text, style: AppTypography.bodyMedium)),
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.md),
            action,
          ],
        ],
      ),
    );
  }
}

/// Formats figures derived from a store offer in the store's own format
/// (Phase 8 A1.7, observation O1): the store's localized price string stays
/// as given, and the per-month equivalent copies its symbol, separators and
/// position, so one card never mixes two formats.
abstract final class MembershipOfferFormat {
  /// "US$ 6,67 a month, billed yearly" for a yearly offer, or `null` (no per-month
  /// line) when the store's string can't be matched.
  static String? perMonth(MembershipOffer offer, Money perMonth) {
    final reference = MembershipPricing.fromMicros(
      offer.priceMicros,
      offer.currencyCode,
    );
    if (reference == null) return null;
    final formatted = CurrencyFormatter.formatLike(
      perMonth,
      template: offer.priceLabel,
      reference: reference,
    );
    return formatted == null
        ? null
        : MembershipCopy.perMonthEquivalent(formatted);
  }
}
