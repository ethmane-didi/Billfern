/// The approved native channel `com.billfern.app/device` (decision D6).
///
/// **N1 defines the contract only;** the iOS and Android implementations
/// arrive in N2. The channel exposes nothing but the device's IANA time-zone
/// id and opening the app's notification settings, and accepts no arguments
/// from Dart beyond the method name.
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
