import 'package:flutter/services.dart';

import 'device_gateway.dart';

/// [DeviceGateway] over the approved native channel `com.billfern.app/device`
/// (decision D6), implemented in `AppDelegate.swift` and `MainActivity.kt`.
///
/// Methods are called with no arguments. Every failure (no native handler,
/// a platform error, an unexpected reply) is recoverable: [timeZoneId]
/// returns `null` and [openNotificationSettings] returns `false`. Nothing is
/// logged.
class MethodChannelDeviceGateway implements DeviceGateway {
  const MethodChannelDeviceGateway([
    this._channel = const MethodChannel(DeviceGateway.channelName),
  ]);

  final MethodChannel _channel;

  static const String timeZoneIdMethod = 'timeZoneId';
  static const String openNotificationSettingsMethod =
      'openNotificationSettings';

  /// IANA ids (`Area/Location`, `Etc/GMT+5`, `UTC`): letters, digits, `_`,
  /// `-`, `+` and `/`, at most 64 characters.
  static final RegExp _zoneId = RegExp(r'^[A-Za-z0-9_+\-/]{1,64}$');

  @override
  Future<String?> timeZoneId() async {
    try {
      final id = await _channel.invokeMethod<Object?>(timeZoneIdMethod);
      return id is String && isPlausibleZoneId(id) ? id : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<bool> openNotificationSettings() async {
    try {
      final opened = await _channel.invokeMethod<Object?>(
        openNotificationSettingsMethod,
      );
      return opened == true;
    } on Object {
      return false;
    }
  }

  /// Whether [id] has the shape of an IANA zone id.
  static bool isPlausibleZoneId(String id) =>
      _zoneId.hasMatch(id) && !id.startsWith('/') && !id.contains('..');
}
