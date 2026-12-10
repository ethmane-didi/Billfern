import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/confirmation_sheet.dart';
import '../../domain/feature_access.dart';
import '../../domain/subscription_limit.dart';
import '../pro_gate_copy.dart';
import '../providers/membership_providers.dart';
import '../providers/pro_access_providers.dart';

/// Whether a new subscription can be added right now. When the free limit
/// applies (only with Pro enforcement on) it explains why first, so nobody
/// fills in a form they can't save. `SubscriptionsNotifier.add` checks again
/// when saving.
bool canAddSubscription(BuildContext context, WidgetRef ref) {
  final decision = ref.read(subscriptionLimitGuardProvider)(
    LimitAction.add,
    ref.read(personalSubscriptionRepositoryProvider).fetchAll(),
  );
  if (!decision.isAllowed) showSubscriptionLimitSheet(context, ref, decision);
  return decision.isAllowed;
}

/// Explains a refused add or resume (spec 5.2), then offers the plans, or a
/// retry while the membership can't be confirmed. Nothing is ever deleted,
/// hidden or locked.
Future<void> showSubscriptionLimitSheet(
  BuildContext context,
  WidgetRef ref,
  LimitDecision decision,
) async {
  final unverified =
      decision.access.reason == RestrictionReason.membershipUnverified;
  final confirmed = await showConfirmationSheet(
    context,
    title: unverified ? ProGateCopy.unverifiedTitle : ProGateCopy.limitTitle,
    message: unverified
        ? ProGateCopy.limitUnverifiedMessage
        : ProGateCopy.limitMessage(decision.activeCount),
    confirmLabel: unverified ? ProGateCopy.tryAgain : ProGateCopy.seePro,
    cancelLabel: ProGateCopy.notNow,
  );
  if (!confirmed || !context.mounted) return;
  if (unverified) {
    await ref.read(membershipProvider.notifier).refresh();
  } else {
    await context.push(AppRoutes.upgrade);
  }
}
