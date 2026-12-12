import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../onboarding/presentation/providers/onboarding_providers.dart';
import 'providers/account_providers.dart';

/// Where every sign-in method continues: onboarding is done, and data added
/// as a guest is copied only after the person chooses so.
Future<void> finishSignIn(
  BuildContext context,
  WidgetRef ref, {
  String? returnTo,
}) async {
  if (!ref.read(onboardingCompletedProvider)) {
    await ref.read(onboardingCompletedProvider.notifier).complete();
    if (!context.mounted) return;
  }
  final migration = await ref.read(guestMigrationProvider.future);
  if (!context.mounted) return;
  if (migration is GuestMigrationNeeded) {
    context.go(AppRoutes.importGuestDataThen(returnTo));
  } else {
    context.go(returnTo ?? '/');
  }
}
