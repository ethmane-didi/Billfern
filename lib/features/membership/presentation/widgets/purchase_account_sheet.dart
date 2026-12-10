import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../../../shared/widgets/confirmation_sheet.dart';
import '../../domain/membership.dart';
import '../membership_copy.dart';

/// Explains why Billfern Pro needs an account and, if the guest agrees,
/// opens sign-in. After signing in (and the usual guest-data choice) the
/// plans screen opens again with [plan] selected. Nothing is bought
/// automatically: the customer still confirms the purchase there.
Future<void> startPurchaseSignIn(
  BuildContext context, {
  BillingPeriod? plan,
}) async {
  final proceed = await showConfirmationSheet(
    context,
    title: MembershipCopy.accountTitle,
    message:
        '${MembershipCopy.accountReason}\n\n${MembershipCopy.accountDataNote}',
    confirmLabel: MembershipCopy.signInOrCreate,
    cancelLabel: MembershipCopy.notNow,
  );
  if (!proceed || !context.mounted) return;
  context.go(AppRoutes.signIn(returnTo: AppRoutes.upgradeFor(plan)));
}
