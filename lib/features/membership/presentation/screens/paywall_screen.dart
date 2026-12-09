import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/gradient_scaffold.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../account/presentation/widgets/account_scaffold.dart';
import '../../../support/presentation/providers/support_providers.dart';
import '../../../../core/money/money.dart';
import '../../data/purchase_provider.dart';
import '../../domain/membership.dart';
import '../../domain/membership_savings.dart';
import '../membership_copy.dart';
import '../providers/membership_providers.dart';
import '../widgets/membership_widgets.dart';
import '../widgets/purchase_account_sheet.dart';
import 'membership_screen.dart';

/// The Billfern Pro plans (`/membership/upgrade`, full screen).
///
/// - Prices come only from the purchase provider's offers (store products
///   in M3). Without a provider nothing is priced or purchasable, and the
///   purchase action is disabled with an explanation.
/// - The yearly plan is selected by default; savings are computed from
///   the offers' micros in one currency, never parsed from labels.
/// - No trial, urgency, reviews or guaranteed savings; nothing here
///   unlocks Pro by itself (only a verified entitlement does).
class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({this.initialPlan, super.key});

  /// The plan to select first (kept across a guest's sign-in); yearly
  /// otherwise.
  final BillingPeriod? initialPlan;

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  OffersResult? _offers;
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _offers = null);
    final result = await ref.read(membershipProvider.notifier).loadOffers();
    if (!mounted) return;
    setState(() {
      _offers = result;
      if (result case OffersLoaded(:final offers) when offers.isNotEmpty) {
        _selectedId = _defaultOffer(offers, widget.initialPlan).id;
      }
    });
  }

  static MembershipOffer _defaultOffer(
    List<MembershipOffer> offers,
    BillingPeriod? preferred,
  ) => offers.firstWhere(
    (offer) => offer.period == (preferred ?? BillingPeriod.yearly),
    orElse: () => offers.firstWhere(
      (offer) => offer.period == BillingPeriod.yearly,
      orElse: () => offers.first,
    ),
  );

  /// The plan a guest had selected, carried through sign-in.
  BillingPeriod? _selectedPlan() {
    if (_offers case OffersLoaded(:final offers)) {
      for (final offer in offers) {
        if (offer.id == _selectedId) return offer.period;
      }
    }
    return widget.initialPlan;
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppDestination.settings.path);
    }
  }

  void _say(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _purchase(MembershipOffer offer) async {
    await ref.read(membershipProvider.notifier).purchase(offer.id);
    if (!mounted) return;
    if (ref.read(membershipProvider).membership is ProMembership) {
      _say(MembershipCopy.proWelcome);
      _close();
    }
  }

  Future<void> _restore() async {
    await ref.read(membershipProvider.notifier).restore();
    if (!mounted) return;
    if (ref.read(membershipProvider).membership is ProMembership) {
      _say(MembershipCopy.proWelcome);
      _close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(membershipProvider);
    final links = ref.watch(supportLinksProvider);
    final offers = switch (_offers) {
      OffersLoaded(:final offers) => offers,
      _ => const <MembershipOffer>[],
    };
    MembershipOffer? selected;
    for (final offer in offers) {
      if (offer.id == _selectedId) selected = offer;
    }
    final busy = view.activity.isBusy;
    final isPro = view.membership is ProMembership;
    final activity = MembershipCopy.activity(view.activity);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return GradientScaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.contentMaxWidth,
            ),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                AppSpacing.xs,
                AppSpacing.screenHorizontal,
                bottomInset + AppSpacing.xl,
              ),
              children: [
                ScreenHeader(
                  title: MembershipCopy.paywallTitle,
                  trailing: CircleIconButton(
                    icon: LucideIcons.x,
                    label: 'Close',
                    onPressed: _close,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (MembershipCopy.environmentLabel(view)
                    case final label?) ...[
                  DevelopmentPreviewBadge(label: label),
                  const SizedBox(height: AppSpacing.md),
                ],
                const _Hero(),
                const SizedBox(height: AppSpacing.lg),
                if (isPro)
                  _AlreadyPro(available: view.purchasesAvailable)
                else ...[
                  _Plans(
                    result: _offers,
                    available: view.purchasesAvailable,
                    selectedId: _selectedId,
                    enabled: !busy,
                    onSelected: (id) => setState(() => _selectedId = id),
                    onRetry: _load,
                  ),
                  if (activity != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    view.activity.kind == PurchaseActivityKind.failed
                        ? FormErrorText(activity)
                        : Semantics(
                            container: true,
                            liveRegion: true,
                            child: Text(
                              activity,
                              style: AppTypography.bodySmall,
                            ),
                          ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  if (view.requiresSignIn)
                    PrimaryButton(
                      label: MembershipCopy.signInToContinue,
                      variant: PrimaryButtonVariant.accent,
                      onPressed: () =>
                          startPurchaseSignIn(context, plan: _selectedPlan()),
                    )
                  else
                    PrimaryButton(
                      label: selected == null
                          ? 'Continue'
                          : MembershipCopy.continueLabel(selected.period),
                      variant: PrimaryButtonVariant.accent,
                      isLoading:
                          view.activity.kind == PurchaseActivityKind.purchasing,
                      onPressed:
                          selected != null &&
                              view.purchasesAvailable &&
                              !busy &&
                              view.activity.kind != PurchaseActivityKind.pending
                          ? () => _purchase(selected!)
                          : null,
                    ),
                  if (selected != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      MembershipCopy.renewalDisclosure(
                        selected.priceLabel,
                        selected.period,
                      ),
                      style: AppTypography.caption,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  SecondaryButton(
                    label: MembershipCopy.continueWithFree,
                    onPressed: _close,
                  ),
                  if (view.purchasesAvailable)
                    LinkButton(
                      label: MembershipCopy.restore,
                      onPressed: busy
                          ? null
                          : view.requiresSignIn
                          ? () => startPurchaseSignIn(
                              context,
                              plan: _selectedPlan(),
                            )
                          : _restore,
                    ),
                ],
                const SizedBox(height: AppSpacing.lg),
                const _Comparison(),
                const SizedBox(height: AppSpacing.md),
                const OwnershipNote(),
                if (links.termsUrl != null || links.privacyUrl != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppSpacing.md,
                    children: [
                      if (links.termsUrl case final terms?)
                        LinkButton(
                          label: 'Terms of service',
                          onPressed: () =>
                              ref.read(linkOpenerProvider).open(terms),
                        ),
                      if (links.privacyUrl case final privacy?)
                        LinkButton(
                          label: 'Privacy policy',
                          onPressed: () =>
                              ref.read(linkOpenerProvider).open(privacy),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      gradient: AppGradients.midnight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: AppSizes.subscriptionIconMd,
            height: AppSizes.subscriptionIconMd,
            decoration: const BoxDecoration(
              color: AppColors.yellow,
              borderRadius: AppRadius.smAll,
            ),
            child: const ExcludeSemantics(
              child: Icon(
                LucideIcons.sparkles,
                size: AppSizes.iconMd,
                color: AppColors.textOnAccent,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Semantics(
            container: true,
            header: true,
            child: Text(
              'Get more from Billfern',
              style: AppTypography.sectionTitle.copyWith(
                color: AppColors.textOnDark,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            MembershipCopy.paywallValue,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.textOnDarkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _AlreadyPro extends ConsumerWidget {
  const _AlreadyPro({required this.available});

  final bool available;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('You have Billfern Pro.', style: AppTypography.titleSmall),
          const SizedBox(height: AppSpacing.md),
          if (available)
            PrimaryButton(
              label: MembershipCopy.manage,
              onPressed: () => openMembershipManagement(context, ref),
            )
          else
            Text(MembershipCopy.manageFallback, style: AppTypography.bodySmall),
        ],
      ),
    );
  }
}

class _Plans extends StatelessWidget {
  const _Plans({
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

class _Comparison extends StatelessWidget {
  const _Comparison();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            header: true,
            child: Text('Compare plans', style: AppTypography.titleSmall),
          ),
          const SizedBox(height: AppSpacing.sm),
          ExcludeSemantics(
            child: Row(
              children: [
                const Expanded(flex: 4, child: SizedBox.shrink()),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Free',
                    textAlign: TextAlign.center,
                    style: AppTypography.labelMedium,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Pro',
                    textAlign: TextAlign.center,
                    style: AppTypography.labelMedium,
                  ),
                ),
              ],
            ),
          ),
          for (final row in MembershipCopy.comparison) _ComparisonLine(row),
        ],
      ),
    );
  }
}

class _ComparisonLine extends StatelessWidget {
  const _ComparisonLine(this.row);

  final ComparisonRow row;

  static String _spoken(String? cell) => switch (cell) {
    null => 'not included',
    ComparisonRow.included => 'included',
    final value => value,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label:
          '${row.title}: Free, ${_spoken(row.free)}; '
          'Pro, ${_spoken(row.pro)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Text(row.title, style: AppTypography.bodySmall),
            ),
            Expanded(flex: 3, child: _Cell(row.free)),
            Expanded(flex: 3, child: _Cell(row.pro, premium: true)),
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.value, {this.premium = false});

  final String? value;
  final bool premium;

  @override
  Widget build(BuildContext context) {
    return switch (value) {
      null => const Icon(
        LucideIcons.minus,
        size: AppSizes.iconSm,
        color: AppColors.textMuted,
      ),
      ComparisonRow.included => Icon(
        LucideIcons.check,
        size: AppSizes.iconSm,
        color: premium ? AppColors.textPrimary : AppColors.successStrong,
      ),
      final text => Text(
        text,
        textAlign: TextAlign.center,
        style: AppTypography.labelSmall.copyWith(color: AppColors.textPrimary),
      ),
    };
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
