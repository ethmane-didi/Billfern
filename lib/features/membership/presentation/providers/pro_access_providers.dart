// Free versus Pro access for the active identity (Phase 8 sections 4, 5 and
// M5a). Screens use only [proGateProvider] and
// [subscriptionLimitGuardProvider]; neither they nor anything else reads
// the enforcement flag directly.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/models/subscription.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../domain/feature_access.dart';
import '../../domain/pro_enforcement.dart';
import '../../domain/subscription_limit.dart';
import 'membership_providers.dart';

/// Whether Pro restrictions are on in this build: `false` unless built with
/// `BILLFERN_ENFORCE_PRO=true`. Tests override it.
final proEnforcementProvider = Provider<bool>(
  (ref) => ProEnforcement.fromEnvironment,
);

/// Whether [ProFeature] is included in the active identity's plan, for
/// display (My membership, plan lists). Sample mode is a demo of every
/// feature. Screens that show or hide a feature use [proGateProvider].
final proFeatureAccessProvider = Provider.family<AccessDecision, ProFeature>((
  ref,
  feature,
) {
  final membership = ref.watch(
    membershipProvider.select((view) => view.membership),
  );
  final sample = ref.watch(dataModeProvider) == DataMode.sample;
  return FeatureAccess.check(feature, membership, sampleMode: sample);
});

/// What a screen must do for [ProFeature]: show it when allowed, otherwise
/// the `ProGate` card for the reason given. Always allowed while
/// enforcement is off, so every build without the flag behaves as before.
final proGateProvider = Provider.family<AccessDecision, ProFeature>((
  ref,
  feature,
) {
  if (!ref.watch(proEnforcementProvider)) return AccessDecision.allowed;
  return ref.watch(proFeatureAccessProvider(feature));
});

/// The free-limit decision for [LimitAction] on the active identity's
/// personal subscriptions, for display (the usage meter). Actions use
/// [subscriptionLimitGuardProvider].
final subscriptionLimitProvider = Provider.family<LimitDecision, LimitAction>((
  ref,
  action,
) {
  ref.watch(subscriptionDataRevisionProvider);
  final membership = ref.watch(
    membershipProvider.select((view) => view.membership),
  );
  final sample = ref.watch(dataModeProvider) == DataMode.sample;
  return SubscriptionLimit.check(
    action,
    subscriptions: ref.read(personalSubscriptionRepositoryProvider).fetchAll(),
    membership: membership,
    sampleMode: sample,
  );
});

/// Checks the free limit for an action against [latest], the list as it is
/// at the moment of the write.
typedef SubscriptionLimitGuard = LimitDecision Function(
  LimitAction action,
  Iterable<Subscription> latest,
);

/// The limit check run by `SubscriptionsNotifier.add` and `resume` (and
/// before opening the add flow). Always allowed while enforcement is off.
final subscriptionLimitGuardProvider = Provider<SubscriptionLimitGuard>((ref) {
  return (action, latest) {
    // Adding always writes personal data (sample mode switches to personal
    // first), so only changes inside sample data are a free demo.
    final sampleDemo =
        action != LimitAction.add &&
        ref.read(dataModeProvider) == DataMode.sample;
    final decision = SubscriptionLimit.check(
      action,
      subscriptions: latest,
      membership: ref.read(membershipProvider).membership,
      sampleMode: sampleDemo,
    );
    if (decision.isAllowed || ref.read(proEnforcementProvider)) {
      return decision;
    }
    return LimitDecision.allowed(decision.activeCount);
  };
});
