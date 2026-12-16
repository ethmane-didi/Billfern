import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/back_navigation.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/content_inset_builder.dart';
import '../../../../shared/widgets/gradient_scaffold.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/status_message.dart';
import '../../../account/presentation/widgets/account_scaffold.dart';
import '../../../support/presentation/providers/support_providers.dart';
import '../../data/purchase_provider.dart';
import '../../domain/membership.dart';
import '../membership_copy.dart';
import '../providers/membership_providers.dart';
import '../widgets/membership_widgets.dart';
import '../widgets/paywall_plans.dart';
import '../widgets/plan_comparison.dart';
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

  MembershipOffer? get _selectedOffer {
    if (_offers case OffersLoaded(:final offers)) {
      for (final offer in offers) {
        if (offer.id == _selectedId) return offer;
      }
    }
    return null;
  }

  /// The plan a guest had selected, carried through sign-in.
  BillingPeriod? _selectedPlan() =>
      _selectedOffer?.period ?? widget.initialPlan;

  void _close() => context.popOrGo(AppDestination.settings.path);

  void _signIn() => startPurchaseSignIn(context, plan: _selectedPlan());

  /// Runs a purchase or restore; leaves the plans once Pro is verified.
  Future<void> _complete(Future<void> Function() action) async {
    await action();
    if (!mounted) return;
    if (ref.read(membershipProvider).membership is ProMembership) {
      showStatusMessage(context, MembershipCopy.proWelcome);
      _close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(membershipProvider);
    final controller = ref.read(membershipProvider.notifier);
    final selected = _selectedOffer;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return GradientScaffold(
      body: SafeArea(
        bottom: false,
        child: ContentInsetBuilder(
          builder: (context, inset) => ListView(
            padding: EdgeInsets.fromLTRB(
              inset,
              AppSpacing.xs,
              inset,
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
              if (MembershipCopy.environmentLabel(view) case final label?) ...[
                DevelopmentPreviewBadge(label: label),
                const SizedBox(height: AppSpacing.md),
              ],
              const _Hero(),
              const SizedBox(height: AppSpacing.lg),
              if (view.membership is ProMembership)
                _AlreadyPro(available: view.purchasesAvailable)
              else ...[
                PaywallPlans(
                  result: _offers,
                  available: view.purchasesAvailable,
                  selectedId: _selectedId,
                  enabled: !view.activity.isBusy,
                  onSelected: (id) => setState(() => _selectedId = id),
                  onRetry: _load,
                ),
                _PurchaseActions(
                  view: view,
                  selected: selected,
                  onPurchase: () =>
                      _complete(() => controller.purchase(selected!.id)),
                  onRestore: () => _complete(controller.restore),
                  onSignIn: _signIn,
                  onContinueFree: _close,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              const PlanComparison(),
              const SizedBox(height: AppSpacing.md),
              const OwnershipNote(),
              const _LegalLinks(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The purchase status, the main action, the renewal disclosure,
/// "Continue with Free" and Restore.
class _PurchaseActions extends ConsumerWidget {
  const _PurchaseActions({
    required this.view,
    required this.selected,
    required this.onPurchase,
    required this.onRestore,
    required this.onSignIn,
    required this.onContinueFree,
  });

  final MembershipView view;
  final MembershipOffer? selected;
  final VoidCallback onPurchase;
  final VoidCallback onRestore;
  final VoidCallback onSignIn;
  final VoidCallback onContinueFree;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = this.selected;
    final kind = view.activity.kind;
    final busy = view.activity.isBusy;
    final activity = MembershipCopy.activity(view.activity);
    // Pending doesn't block buying: a declined request is never reported.
    final canPurchase = selected != null && view.purchasesAvailable && !busy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (activity != null) ...[
          const SizedBox(height: AppSpacing.md),
          kind == PurchaseActivityKind.failed
              ? FormErrorText(activity)
              : Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(activity, style: AppTypography.bodySmall),
                ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (view.requiresSignIn)
          PrimaryButton(
            label: MembershipCopy.signInToContinue,
            variant: PrimaryButtonVariant.accent,
            onPressed: onSignIn,
          )
        else
          PrimaryButton(
            label: selected == null
                ? 'Continue'
                : MembershipCopy.continueLabel(selected.period),
            variant: PrimaryButtonVariant.accent,
            isLoading: kind == PurchaseActivityKind.purchasing,
            onPressed: canPurchase ? onPurchase : null,
          ),
        if (selected != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            MembershipCopy.renewalDisclosure(
              selected.priceLabel,
              selected.period,
              ref.watch(storeFamilyProvider),
            ),
            style: AppTypography.caption,
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        SecondaryButton(
          label: MembershipCopy.continueWithFree,
          onPressed: onContinueFree,
        ),
        if (view.purchasesAvailable)
          LinkButton(
            label: MembershipCopy.restore,
            onPressed: busy
                ? null
                : view.requiresSignIn
                ? onSignIn
                : onRestore,
          ),
      ],
    );
  }
}

/// Terms and privacy links, when the build configures them.
class _LegalLinks extends ConsumerWidget {
  const _LegalLinks();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(supportLinksProvider);
    if (links.termsUrl == null && links.privacyUrl == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: AppSpacing.md,
        children: [
          if (links.termsUrl case final terms?)
            LinkButton(
              label: 'Terms of Use (EULA)',
              onPressed: () => ref.read(linkOpenerProvider).open(terms),
            ),
          if (links.privacyUrl case final privacy?)
            LinkButton(
              label: 'Privacy Policy',
              onPressed: () => ref.read(linkOpenerProvider).open(privacy),
            ),
        ],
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
            Text(
              MembershipCopy.manageFallback(ref.watch(storeFamilyProvider)),
              style: AppTypography.bodySmall,
            ),
        ],
      ),
    );
  }
}
