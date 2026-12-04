import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../../../shared/providers/clock_provider.dart';
import '../../data/device_gateway.dart';
import '../../data/device_time_zone_resolver.dart';
import '../../data/method_channel_device_gateway.dart';
import '../../data/noop_notification_gateway.dart';
import '../../data/notification_gateway.dart';
import '../../data/plugin_notification_gateway.dart';
import '../../data/time_zone_database.dart';
import '../../domain/time_zone.dart';

/// The notification gateway. The default is the no-op gateway, so tests and
/// desktop builds never reach the plugin; `main` overrides it with
/// [platformNotificationGateway] on iOS and Android.
///
/// N2 only provides the adapter: nothing initializes it at start-up,
/// schedules, or requests permission. Scheduling arrives with the N3 queue.
final notificationGatewayProvider = Provider<NotificationGateway>(
  (ref) => const NoopNotificationGateway(),
);

/// The native `com.billfern.app/device` channel.
final deviceGatewayProvider = Provider<DeviceGateway>(
  (ref) => const MethodChannelDeviceGateway(),
);

/// The operating system's per-instant offsets. `null` (the default, also in
/// tests) disables the platform fallback and comparison; `main` sets
/// [systemLocalOffset] on iOS and Android, where the process's local time is
/// the device's zone.
final platformOffsetsProvider = Provider<PlatformOffset?>((ref) => null);

/// The production time-zone resolver (section 10.4).
final timeZoneResolverProvider = Provider<TimeZoneResolver>(
  (ref) => DeviceTimeZoneResolver(
    device: ref.watch(deviceGatewayProvider),
    now: ref.watch(clockProvider),
    platformOffsets: ref.watch(platformOffsetsProvider),
  ),
);

/// The `main` overrides for iOS and Android: the plugin gateway and the
/// operating system's offsets. Empty elsewhere.
List<Override> platformNotificationOverrides() => [
  if (supportsLocalNotifications) ...[
    notificationGatewayProvider.overrideWithValue(
      PluginNotificationGateway(now: DateTime.now),
    ),
    platformOffsetsProvider.overrideWithValue(systemLocalOffset),
  ],
];

/// iOS and Android: the platforms with local notifications.
bool get supportsLocalNotifications =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);
