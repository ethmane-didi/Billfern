/// The approved native channel `com.billfern.app/device` (decision D6).
///
/// Implemented by `MethodChannelDeviceGateway`, with the native side in
/// `ios/Runner/AppDelegate.swift` and `MainActivity.kt`. The channel exposes
/// nothing but the device's IANA time-zone id, opening the app's
/// notification settings and (Phase 8, `AppInfoGateway` in
/// `core/platform/app_info.dart`) the app version, and accepts no
/// arguments from Dart beyond the
/// method name.
abstract interface class DeviceGateway {
  /// The channel name shared with the native code.
  static const String channelName = 'com.billfern.app/device';

  /// The device's current IANA zone id (for example `Europe/Oslo`), or
  /// `null` when it can't be read.
  Future<String?> timeZoneId();

  /// Opens the system notification settings for Billfern. Returns whether
  /// the settings screen could be opened.
  Future<bool> openNotificationSettings();
}
