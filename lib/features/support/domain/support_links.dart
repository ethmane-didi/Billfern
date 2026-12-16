import 'package:flutter/foundation.dart';

/// Billfern's external support and legal destinations, configured at build
/// time (`--dart-define`). Nothing is invented: a destination that isn't
/// configured, or isn't valid, is `null`, and its action is hidden.
///
/// | Define | Used for |
/// |---|---|
/// | `BILLFERN_SUPPORT_EMAIL` | Send feedback (`mailto:`) |
/// | `BILLFERN_HELP_URL` | Help and support (https) |
/// | `BILLFERN_PRIVACY_URL` | Privacy policy (https) |
/// | `BILLFERN_TERMS_URL` | Terms of Use, Apple's standard EULA (https) |
/// | `BILLFERN_APP_STORE_ID` | Rate Billfern on iOS (numeric App Store id) |
/// | `BILLFERN_PLAY_STORE_LISTED=true` | Rate Billfern on Android (`com.billfern.app` is published) |
@immutable
class SupportLinks {
  const SupportLinks({
    this.supportEmail,
    this.helpUrl,
    this.privacyUrl,
    this.termsUrl,
    this.appStoreId,
    this.playStoreListed = false,
  });

  /// No destination configured (the default in development and tests).
  static const SupportLinks none = SupportLinks();

  /// The Android application id.
  static const String androidPackage = 'com.billfern.app';

  final String? supportEmail;
  final Uri? helpUrl;
  final Uri? privacyUrl;
  final Uri? termsUrl;
  final String? appStoreId;
  final bool playStoreListed;

  /// Reads and validates the build-time defines.
  factory SupportLinks.fromEnvironment() => SupportLinks.parse(
    supportEmail: const String.fromEnvironment('BILLFERN_SUPPORT_EMAIL'),
    helpUrl: const String.fromEnvironment('BILLFERN_HELP_URL'),
    privacyUrl: const String.fromEnvironment('BILLFERN_PRIVACY_URL'),
    termsUrl: const String.fromEnvironment('BILLFERN_TERMS_URL'),
    appStoreId: const String.fromEnvironment('BILLFERN_APP_STORE_ID'),
    playStoreListed: const bool.fromEnvironment('BILLFERN_PLAY_STORE_LISTED'),
  );

  /// Validates raw values; anything invalid is dropped.
  factory SupportLinks.parse({
    String supportEmail = '',
    String helpUrl = '',
    String privacyUrl = '',
    String termsUrl = '',
    String appStoreId = '',
    bool playStoreListed = false,
  }) => SupportLinks(
    supportEmail: _email(supportEmail),
    helpUrl: _https(helpUrl),
    privacyUrl: _https(privacyUrl),
    termsUrl: _https(termsUrl),
    appStoreId: RegExp(r'^[0-9]{5,15}$').hasMatch(appStoreId)
        ? appStoreId
        : null,
    playStoreListed: playStoreListed,
  );

  /// Where "Rate Billfern" leads on [platform]: the store's own review
  /// page, opened only when the user asks. `null` when not listed.
  Uri? reviewUrl(TargetPlatform platform) => switch (platform) {
    TargetPlatform.iOS when appStoreId != null => Uri.parse(
      'https://apps.apple.com/app/id$appStoreId?action=write-review',
    ),
    TargetPlatform.android when playStoreListed => Uri.https(
      'play.google.com',
      '/store/apps/details',
      {'id': androidPackage},
    ),
    _ => null,
  };

  static String? _email(String raw) {
    final value = raw.trim();
    return RegExp(r'^[^@\s<>,;]+@[^@\s<>,;]+\.[^@\s<>,;]+$').hasMatch(value)
        ? value
        : null;
  }

  static Uri? _https(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    if (uri.userInfo.isNotEmpty) return null;
    return uri;
  }
}
