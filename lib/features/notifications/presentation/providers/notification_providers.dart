import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../data/device_gateway.dart';
import '../../data/device_time_zone_resolver.dart';
import '../../data/method_channel_device_gateway.dart';
import '../../data/noop_notification_gateway.dart';
import '../../data/notification_device_state.dart';
import '../../data/notification_gateway.dart';
import '../../data/plugin_notification_gateway.dart';
import '../../data/time_zone_database.dart';
import '../../domain/time_zone.dart';

/// The notification gateway. The default is the no-op gateway, so tests and
/// desktop builds never reach the plugin; `main` overrides it with
/// [platformNotificationGateway] on iOS and Android.
///
/// Only the N3 scheduler (`notificationSchedulerProvider`) calls it, through
/// its serial queue. Permission is requested only after a deliberate user
/// action.
final notificationGatewayProvider = Provider<NotificationGateway>(
  (ref) => const NoopNotificationGateway(),
);

/// The device-level notification state in the app's small settings store
/// (in memory by default, so tests stay hermetic; `shared_preferences` in
/// `main`). Device-level because the OS permission and the notification
/// centre belong to the installation, not to an account.
final notificationDeviceStateProvider = Provider<StoredNotificationDeviceState>(
  (ref) => StoredNotificationDeviceState(ref.watch(appPreferenceStoreProvider)),
);

/// Whether permission was ever requested on this installation.
final permissionRequestHistoryProvider = Provider<PermissionRequestHistory>(
  (ref) => ref.watch(notificationDeviceStateProvider),
);

/// Whether a previous session's notifications may remain (survives
/// restarts).
final isolationFlagProvider = Provider<IsolationFlag>(
  (ref) => ref.watch(notificationDeviceStateProvider),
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
    notificationGatewayProvider.overrideWith((ref) {
      final gateway = PluginNotificationGateway(
        now: DateTime.now,
        permissionHistory: ref.watch(permissionRequestHistoryProvider),
      );
      ref.onDispose(gateway.dispose);
      return gateway;
    }),
    platformOffsetsProvider.overrideWithValue(systemLocalOffset),
  ],
];

/// iOS and Android: the platforms with local notifications.
bool get supportsLocalNotifications =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);
