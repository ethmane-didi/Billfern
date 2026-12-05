import 'package:billfern/features/notifications/data/device_time_zone_resolver.dart';
import 'package:billfern/features/notifications/data/method_channel_device_gateway.dart';
import 'package:billfern/features/notifications/data/noop_notification_gateway.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// N2 wiring: hermetic defaults, and the plugin only on iOS and Android.
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('defaults never reach the plugin or the OS time zone', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(notificationGatewayProvider),
      isA<NoopNotificationGateway>(),
    );
    expect(container.read(platformOffsetsProvider), isNull);
    expect(
      container.read(deviceGatewayProvider),
      isA<MethodChannelDeviceGateway>(),
    );
    expect(
      container.read(timeZoneResolverProvider),
      isA<DeviceTimeZoneResolver>(),
    );
  });

  test('main overrides only on iOS and Android', () {
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      final mobile =
          platform == TargetPlatform.iOS || platform == TargetPlatform.android;
      expect(supportsLocalNotifications, mobile, reason: platform.name);
      expect(
        platformNotificationOverrides(),
        hasLength(mobile ? 2 : 0),
        reason: platform.name,
      );
    }
  });
}
