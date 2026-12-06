import 'package:flutter/foundation.dart';

import '../purchase_provider.dart';
import 'revenuecat_config.dart';
import 'revenuecat_purchase_provider.dart';

/// The RevenueCat provider for this build, or `null` (no purchases).
///
/// Only on iOS and Android, and only with a valid **public** key for the
/// platform (or, in debug builds with `BILLFERN_BILLING=testStore`, the
/// Test Store key). Anything else leaves billing off; the reason is logged
/// in debug builds without the key.
PurchaseProvider? storePurchaseProvider({
  TargetPlatform? platform,
  bool isWeb = kIsWeb,
}) {
  if (isWeb) return null;
  final setup = RevenueCatConfig.fromEnvironment(
    platform ?? defaultTargetPlatform,
  );
  switch (setup) {
    case RevenueCatConfigured():
      return RevenueCatPurchaseProvider(setup);
    case RevenueCatUnconfigured(:final problem):
      if (kDebugMode && problem != RevenueCatConfigProblem.missing) {
        debugPrint('Billing unavailable (${problem.name}).');
      }
      return null;
  }
}
