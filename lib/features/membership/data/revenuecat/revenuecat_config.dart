import 'package:flutter/foundation.dart';

/// Which RevenueCat public SDK key a build uses.
enum RevenueCatKeyKind {
  /// App Store (`appl_…`), iOS builds.
  apple,

  /// Google Play (`goog_…`), Android builds.
  google,

  /// RevenueCat Test Store (`test_…`): simulated purchases, debug builds
  /// only. RevenueCat's SDK deliberately crashes a release build that is
  /// configured with a Test Store key, so Billfern refuses it first.
  testStore,
}

/// Why billing is left unconfigured (the app stays usable as Free).
enum RevenueCatConfigProblem {
  /// No key for this platform or mode.
  missing,

  /// The value is a placeholder or isn't a RevenueCat public key.
  malformed,

  /// A key for the other platform, or a Test Store key in a store slot.
  wrongKind,

  /// A secret key (`sk_…`): never allowed in the app.
  secretKey,

  /// Test Store was requested in a build that isn't a debug build.
  testStoreOutsideDebug,

  /// Billing mode value other than `store` or `testStore`.
  unknownMode,

  /// Billing is only offered on iOS and Android.
  unsupportedPlatform,
}

/// The result of reading the build configuration.
sealed class RevenueCatSetup {
  const RevenueCatSetup();
}

/// Billing can start with [apiKey].
final class RevenueCatConfigured extends RevenueCatSetup {
  const RevenueCatConfigured(this.apiKey, this.kind);

  /// A RevenueCat **public** SDK key. Never printed.
  final String apiKey;
  final RevenueCatKeyKind kind;

  @override
  String toString() => 'RevenueCatConfigured(${kind.name})';
}

/// Billing stays off; [problem] says why (shown nowhere but tests and
/// debug logs; the key itself is never printed).
final class RevenueCatUnconfigured extends RevenueCatSetup {
  const RevenueCatUnconfigured(this.problem);

  final RevenueCatConfigProblem problem;

  @override
  String toString() => 'RevenueCatUnconfigured(${problem.name})';
}

/// The RevenueCat products and entitlement Billfern expects (Phase 8
/// specification, section 10). The same identifiers are configured in
/// RevenueCat, App Store Connect and Google Play Console.
abstract final class RevenueCatProducts {
  /// The one entitlement that unlocks Billfern Pro.
  static const String entitlement = 'pro';

  /// App Store (and Test Store) product identifiers.
  static const String appleMonthly = 'com.billfern.app.pro.monthly';
  static const String appleYearly = 'com.billfern.app.pro.yearly';

  /// Google Play subscription and its base plans.
  static const String googleSubscription = 'billfern_pro';
  static const String googleMonthlyPlan = 'monthly';
  static const String googleYearlyPlan = 'yearly';
}

/// Reads and validates the RevenueCat build configuration
/// (`--dart-define-from-file=config/revenuecat.json`, git-ignored; see
/// `config/revenuecat.example.json`).
///
/// - `BILLFERN_BILLING`: `store` (default) or `testStore`.
/// - `REVENUECAT_APPLE_API_KEY`, `REVENUECAT_GOOGLE_API_KEY`: public SDK
///   keys of the platform apps (`appl_…`, `goog_…`).
/// - `REVENUECAT_TEST_STORE_API_KEY`: the Test Store public key
///   (`test_…`), used only when `BILLFERN_BILLING=testStore` **and** the
///   build is a debug build.
///
/// Anything missing, malformed, secret or misplaced leaves billing off.
abstract final class RevenueCatConfig {
  static const String _mode = String.fromEnvironment('BILLFERN_BILLING');
  static const String _apple = String.fromEnvironment(
    'REVENUECAT_APPLE_API_KEY',
  );
  static const String _google = String.fromEnvironment(
    'REVENUECAT_GOOGLE_API_KEY',
  );
  static const String _testStore = String.fromEnvironment(
    'REVENUECAT_TEST_STORE_API_KEY',
  );

  /// This build's configuration for [platform].
  static RevenueCatSetup fromEnvironment(TargetPlatform platform) => resolve(
    platform: platform,
    debugBuild: kDebugMode,
    mode: _mode,
    appleKey: _apple,
    googleKey: _google,
    testStoreKey: _testStore,
  );

  static final RegExp _body = RegExp(r'^[A-Za-z0-9_-]{10,100}$');
  static final RegExp _placeholder = RegExp(
    'your|placeholder|replace|example',
    caseSensitive: false,
  );

  static const Map<RevenueCatKeyKind, String> _prefixes = {
    RevenueCatKeyKind.apple: 'appl_',
    RevenueCatKeyKind.google: 'goog_',
    RevenueCatKeyKind.testStore: 'test_',
  };

  /// Pure validation, for tests.
  static RevenueCatSetup resolve({
    required TargetPlatform platform,
    required bool debugBuild,
    required String mode,
    required String appleKey,
    required String googleKey,
    required String testStoreKey,
  }) {
    final RevenueCatKeyKind kind;
    final String key;
    switch (mode.trim()) {
      case '' || 'store':
        switch (platform) {
          case TargetPlatform.iOS:
            kind = RevenueCatKeyKind.apple;
            key = appleKey;
          case TargetPlatform.android:
            kind = RevenueCatKeyKind.google;
            key = googleKey;
          default:
            return const RevenueCatUnconfigured(
              RevenueCatConfigProblem.unsupportedPlatform,
            );
        }
      case 'testStore':
        if (platform != TargetPlatform.iOS &&
            platform != TargetPlatform.android) {
          return const RevenueCatUnconfigured(
            RevenueCatConfigProblem.unsupportedPlatform,
          );
        }
        // Profile builds count as release builds for the native SDK (iOS
        // non-DEBUG, Android not debuggable), so only debug builds qualify.
        if (!debugBuild) {
          return const RevenueCatUnconfigured(
            RevenueCatConfigProblem.testStoreOutsideDebug,
          );
        }
        kind = RevenueCatKeyKind.testStore;
        key = testStoreKey;
      default:
        return const RevenueCatUnconfigured(
          RevenueCatConfigProblem.unknownMode,
        );
    }
    final problem = check(key.trim(), kind);
    return problem == null
        ? RevenueCatConfigured(key.trim(), kind)
        : RevenueCatUnconfigured(problem);
  }

  /// Why [key] can't be used as a [kind] key, or `null` when it can.
  static RevenueCatConfigProblem? check(String key, RevenueCatKeyKind kind) {
    if (key.isEmpty) return RevenueCatConfigProblem.missing;
    if (key.startsWith('sk_')) return RevenueCatConfigProblem.secretKey;
    final prefix = _prefixes[kind]!;
    if (!key.startsWith(prefix)) {
      final other = _prefixes.values.any(key.startsWith);
      return other
          ? RevenueCatConfigProblem.wrongKind
          : RevenueCatConfigProblem.malformed;
    }
    final body = key.substring(prefix.length);
    return _body.hasMatch(body) && !_placeholder.hasMatch(body)
        ? null
        : RevenueCatConfigProblem.malformed;
  }
}
