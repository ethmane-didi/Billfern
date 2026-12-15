import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/router/back_navigation.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../account/presentation/widgets/account_scaffold.dart';
import '../../../support/presentation/providers/support_providers.dart';
import '../../domain/membership.dart';
import '../../domain/subscription_limit.dart';
import '../membership_copy.dart';
import '../providers/membership_providers.dart';
import '../providers/pro_access_providers.dart';
import '../widgets/membership_widgets.dart';
import '../widgets/purchase_account_sheet.dart';

/// Settings → My membership (`/settings/membership`). Shows only what
/// `membershipProvider` holds for the active identity; never derives or
/// invents a state, a date or a store.
class MembershipScreen extends ConsumerWidget {
  const MembershipScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(membershipProvider);
    final membership = view.membership;
    final active = ref.watch(
      subscriptionLimitProvider(LimitAction.add).select((d) => d.activeCount),
    );
    final enforced = ref.watch(proEnforcementProvider);
    final sample = ref.watch(dataModeProvider) == DataMode.sample;
    final activity = MembershipCopy.activity(view.activity);
    final isPro = membership is ProMembership;
    final busy = view.activity.isBusy;
    final unverified =
        membership is UnknownMembership &&
        membership.reason != UnknownReason.loading;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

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
            title: 'My membership',
            onBack: () => context.popOrGo(AppDestination.settings.path),
          ),
          const SizedBox(height: AppSpacing.xl),
          if (MembershipCopy.environmentLabel(view) case final label?) ...[
            DevelopmentPreviewBadge(label: label),
            const SizedBox(height: AppSpacing.md),
          ],
          MembershipStatusCard(view: view),
          if (activity != null) ...[
            const SizedBox(height: AppSpacing.md),
            _ActivityNote(
              message: activity,
              isError: view.activity.kind == PurchaseActivityKind.failed,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          ..._actions(context, ref, view, busy: busy, unverified: unverified),
          if (!isPro) ...[
            const SizedBox(height: AppSpacing.lg),
            UsageMeter(active: active, enforced: enforced),
            if (sample) ...[
              const SizedBox(height: AppSpacing.xs),
              Text("Sample data isn't counted.", style: AppTypography.caption),
            ],
          ],
          const SizedBox(height: AppSpacing.lg),
          if (isPro)
            PlanFeatureList(
              title: 'Included with Billfern Pro',
              features: MembershipCopy.proFeatures,
              premium: true,
            )
          else ...[
            PlanFeatureList(
              title: 'Included with Billfern Free',
              features: MembershipCopy.freeFeatures,
            ),
            const SizedBox(height: AppSpacing.md),
            PlanFeatureList(
              title: 'Billfern Pro adds',
              features: MembershipCopy.proFeatures,
              premium: true,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          const OwnershipNote(),
          if (!enforced) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              MembershipCopy.nothingRestricted,
              style: AppTypography.caption,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _actions(
    BuildContext context,
    WidgetRef ref,
    MembershipView view, {
    required bool busy,
    required bool unverified,
  }) {
    final controller = ref.read(membershipProvider.notifier);
    final membership = view.membership;
    final available = view.purchasesAvailable;
    final restoring = view.activity.kind == PurchaseActivityKind.restoring;
    return [
      if (membership is! ProMembership)
        PrimaryButton(
          label: available ? 'See Billfern Pro plans' : 'Compare plans',
          icon: LucideIcons.sparkles,
          variant: PrimaryButtonVariant.accent,
          onPressed: () => context.push(AppRoutes.upgrade),
        ),
      if (membership is ProMembership && available)
        PrimaryButton(
          label: MembershipCopy.manage,
          icon: LucideIcons.externalLink,
          onPressed: busy ? null : () => openMembershipManagement(context, ref),
        ),
      if (unverified && available) ...[
        const SizedBox(height: AppSpacing.xs),
        SecondaryButton(
          label: 'Check again',
          icon: LucideIcons.refreshCw,
          isLoading: view.verification == VerificationStatus.refreshing,
          onPressed: busy ? null : controller.refresh,
        ),
      ],
      if (available) ...[
        const SizedBox(height: AppSpacing.xs),
        SecondaryButton(
          label: MembershipCopy.restore,
          isLoading: restoring,
          onPressed: busy
              ? null
              : view.requiresSignIn
              ? () => startPurchaseSignIn(context)
              : controller.restore,
        ),
      ] else ...[
        const SizedBox(height: AppSpacing.sm),
        Text(
          membership is ProMembership
              ? MembershipCopy.manageFallback(ref.watch(storeFamilyProvider))
              : MembershipCopy.purchasesUnavailable,
          style: AppTypography.bodySmall,
        ),
      ],
    ];
  }
}

/// Opens the store's subscription management, or explains where it is.
Future<void> openMembershipManagement(
  BuildContext context,
  WidgetRef ref,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final fallback = MembershipCopy.manageFallback(ref.read(storeFamilyProvider));
  final url = await ref.read(membershipProvider.notifier).managementUrl();
  final opened = url != null && await ref.read(linkOpenerProvider).open(url);
  if (!opened) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(fallback)));
  }
}

class _ActivityNote extends StatelessWidget {
  const _ActivityNote({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    if (isError) return FormErrorText(message);
    return Semantics(
      container: true,
      liveRegion: true,
      child: AppCard(
        color: AppColors.lavender,
        shadows: AppShadows.none,
        borderRadius: AppRadius.lgAll,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Text(message, style: AppTypography.bodySmall),
      ),
    );
  }
}
