import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../domain/membership.dart';
import '../../domain/subscription_limit.dart';
import '../membership_copy.dart';
import '../providers/membership_providers.dart';

/// Labels simulated memberships and fixture prices. Shown whenever the
/// membership view or provider is a development preview (never possible
/// in release builds).
class DevelopmentPreviewBadge extends StatelessWidget {
  const DevelopmentPreviewBadge({
    this.label = MembershipCopy.developmentPreview,
    super.key,
  });

  /// What isn't real here (development preview, Test Store or sandbox).
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: AppCard(
        color: AppColors.yellowSoft,
        shadows: AppShadows.none,
        borderRadius: AppRadius.lgAll,
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          children: [
            const ExcludeSemantics(
              child: Icon(
                LucideIcons.flaskConical,
                size: AppSizes.iconSm,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(child: Text(label, style: AppTypography.labelMedium)),
          ],
        ),
      ),
    );
  }
}

/// The midnight membership card: plan, status, where the state comes
/// from, any billing problem and the known Pro facts.
class MembershipStatusCard extends StatelessWidget {
  const MembershipStatusCard({required this.view, super.key});

  final MembershipView view;

  @override
  Widget build(BuildContext context) {
    final membership = view.membership;
    final source = MembershipCopy.source(membership);
    final billing = MembershipCopy.billingIssue(membership);
    final isPro = membership is ProMembership;
    return AppCard(
      gradient: AppGradients.midnight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: AppSizes.subscriptionIconMd,
                height: AppSizes.subscriptionIconMd,
                decoration: BoxDecoration(
                  color: isPro ? AppColors.yellow : AppColors.overlayOnDark,
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(
                  isPro ? LucideIcons.sparkles : LucideIcons.leaf,
                  size: AppSizes.iconMd,
                  color: isPro ? AppColors.textOnAccent : AppColors.textOnDark,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Semantics(
                  container: true,
                  header: true,
                  child: Text(
                    MembershipCopy.planName(membership),
                    style: AppTypography.titleLarge.copyWith(
                      color: AppColors.textOnDark,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              MembershipCopy.status(membership),
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textOnDark,
              ),
            ),
          ),
          if (source != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              source,
              style: AppTypography.caption.copyWith(
                color: AppColors.textOnDarkMuted,
              ),
            ),
          ],
          if (billing != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _OnDarkNote(icon: LucideIcons.creditCard, text: billing),
          ],
          if (membership is ProMembership) ...[
            const SizedBox(height: AppSpacing.md),
            for (final (label, value) in MembershipCopy.proDetails(membership))
              _Fact(label: label, value: value),
          ],
        ],
      ),
    );
  }
}

class _OnDarkNote extends StatelessWidget {
  const _OnDarkNote({required this.icon, required this.text});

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
            child: Icon(icon, size: AppSizes.iconSm, color: AppColors.yellow),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textOnDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label, $value',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                label,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textOnDarkMuted,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: AppTypography.labelMedium.copyWith(
                  color: AppColors.textOnDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Active subscriptions against the Free allowance. Informative only: the
/// limit itself is checked when a subscription is added or resumed.
class UsageMeter extends StatelessWidget {
  const UsageMeter({required this.active, required this.enforced, super.key});

  final int active;

  /// Whether the free limit applies in this build.
  final bool enforced;

  @override
  Widget build(BuildContext context) {
    const max = SubscriptionLimit.freeMaxActive;
    final fraction = (active / max).clamp(0.0, 1.0);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: MembershipCopy.usage(active),
            value: '${(fraction * 100).round()}%',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  MembershipCopy.usage(active),
                  style: AppTypography.titleSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                ClipRRect(
                  borderRadius: AppRadius.pillAll,
                  child: SizedBox(
                    height: AppSpacing.xs,
                    child: Stack(
                      children: [
                        const Positioned.fill(
                          child: ColoredBox(color: AppColors.lavender),
                        ),
                        // Fills the track's full height from the start
                        // edge (left, or right in right-to-left text). In a
                        // Stack the box only gets loose constraints, so
                        // without a height factor it collapsed to zero
                        // height (seen on the simulator: an empty bar).
                        FractionallySizedBox(
                          key: const ValueKey('usage-meter-fill'),
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: fraction,
                          heightFactor: 1,
                          child: const ColoredBox(color: AppColors.midnight),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            MembershipCopy.usageNote(active, enforced: enforced),
            style: AppTypography.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// A list of plan features with check marks.
class PlanFeatureList extends StatelessWidget {
  const PlanFeatureList({
    required this.title,
    required this.features,
    this.premium = false,
    super.key,
  });

  final String title;
  final List<PlanFeature> features;

  /// Yellow check tiles (Pro).
  final bool premium;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            header: true,
            child: Text(title, style: AppTypography.titleSmall),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final feature in features)
            Semantics(
              container: true,
              label: [feature.title, ?feature.detail].join('. '),
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppSpacing.xxs + AppSpacing.xxs / 2,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: AppSizes.iconMd,
                      height: AppSizes.iconMd,
                      decoration: BoxDecoration(
                        color: premium ? AppColors.yellow : AppColors.mintSoft,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.check,
                        size: AppSizes.iconXs,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(feature.title, style: AppTypography.bodyMedium),
                          if (feature.detail case final detail?)
                            Text(detail, style: AppTypography.caption),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Your data stays yours" (specification section 5).
class OwnershipNote extends StatelessWidget {
  const OwnershipNote({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: AppCard(
        color: AppColors.mintSoft,
        shadows: AppShadows.none,
        borderRadius: AppRadius.lgAll,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: Icon(
                LucideIcons.shieldCheck,
                size: AppSizes.iconMd,
                color: AppColors.successStrong,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                MembershipCopy.ownership,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
