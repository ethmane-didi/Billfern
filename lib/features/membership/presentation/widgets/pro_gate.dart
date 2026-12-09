import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/gradient_scaffold.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../domain/feature_access.dart';
import '../pro_gate_copy.dart';
import '../providers/membership_providers.dart';
import '../providers/pro_access_providers.dart';

/// Shows [child] when [feature] is available; otherwise a calm card in its
/// place (spec 4.4): "Included with Billfern Pro" with "See Billfern Pro",
/// or, while the membership can't be confirmed, a retry. Always shows
/// [child] while Pro enforcement is off, and when [feature] is `null` (a
/// free option, for example the 3- and 6-month trends).
class ProGate extends ConsumerWidget {
  const ProGate({
    super.key,
    required this.feature,
    required this.child,
    this.embedded = false,
  });

  final ProFeature? feature;
  final Widget child;

  /// Draws the card without its own surface or side padding, for use inside
  /// another card.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feature = this.feature;
    if (feature == null) return child;
    final reason = ref.watch(proGateProvider(feature)).reason;
    if (reason == null) return child;
    return ProGateCard(feature: feature, reason: reason, embedded: embedded);
  }
}

/// The card [ProGate] shows in place of a Pro feature.
class ProGateCard extends ConsumerWidget {
  const ProGateCard({
    super.key,
    required this.feature,
    required this.reason,
    this.embedded = false,
  });

  final ProFeature feature;
  final RestrictionReason reason;
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unverified = reason == RestrictionReason.membershipUnverified;
    final title = unverified ? ProGateCopy.unverifiedTitle : ProGateCopy.title;
    final message = unverified
        ? ProGateCopy.unverifiedMessage
        : ProGateCopy.reason(feature);
    final action = unverified
        ? SecondaryButton(
            label: ProGateCopy.tryAgain,
            icon: LucideIcons.refreshCw,
            isExpanded: false,
            onPressed: () => ref.read(membershipProvider.notifier).refresh(),
          )
        : PrimaryButton(
            label: ProGateCopy.seePro,
            isExpanded: false,
            onPressed: () => context.push(AppRoutes.upgrade),
          );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                unverified ? LucideIcons.cloudOff : LucideIcons.sparkles,
                size: AppSizes.iconMd,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Semantics(
                container: true,
                header: true,
                child: Text(title, style: AppTypography.titleSmall),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(message, style: AppTypography.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        action,
      ],
    );

    if (embedded) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: content,
      );
    }
    return AppCard(child: content);
  }
}

/// Follows a link into a Pro area: [open] when the area is available (or
/// while the membership can't be confirmed, where the area's own gate
/// offers a retry), the plans when Billfern Free doesn't include it.
void openProArea(
  BuildContext context,
  WidgetRef ref, {
  required ProFeature feature,
  required VoidCallback open,
}) {
  final reason = ref.read(proGateProvider(feature)).reason;
  if (reason == RestrictionReason.requiresPro) {
    context.push(AppRoutes.upgrade);
  } else {
    open();
  }
}

/// A whole Pro screen ([child]) or, when gated, a page with the screen's
/// header and the [ProGate] card. [fullScreen] pages (above the tab bar)
/// get their own background.
class ProGatedPage extends ConsumerWidget {
  const ProGatedPage({
    super.key,
    required this.feature,
    required this.title,
    required this.child,
    this.fullScreen = false,
  });

  final ProFeature feature;
  final String title;
  final Widget child;
  final bool fullScreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reason = ref.watch(proGateProvider(feature)).reason;
    if (reason == null) return child;
    final page = SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.xs,
          AppSpacing.screenHorizontal,
          AppSpacing.xl,
        ),
        children: [
          ScreenHeader(
            title: title,
            onBack: () => context.canPop()
                ? context.pop()
                : context.go(AppDestination.analytics.path),
          ),
          const SizedBox(height: AppSpacing.sm),
          ProGateCard(feature: feature, reason: reason),
        ],
      ),
    );
    return fullScreen ? GradientScaffold(body: page) : page;
  }
}
