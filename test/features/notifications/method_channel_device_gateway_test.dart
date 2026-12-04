import 'package:billfern/features/notifications/data/device_gateway.dart';
import 'package:billfern/features/notifications/data/method_channel_device_gateway.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native channel contract (decision D6, sections 10.1 and 13.1): two
/// methods, no arguments, and recoverable failures.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(DeviceGateway.channelName);
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void reply(Object? Function(MethodCall call) handler) =>
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return handler(call);
      });

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  const gateway = MethodChannelDeviceGateway();

  test('uses the approved channel name and method names', () {
    expect(DeviceGateway.channelName, 'com.billfern.app/device');
    expect(MethodChannelDeviceGateway.timeZoneIdMethod, 'timeZoneId');
    expect(
      MethodChannelDeviceGateway.openNotificationSettingsMethod,
      'openNotificationSettings',
    );
  });

  group('timeZoneId', () {
    test('returns the IANA id, sending no arguments', () async {
      reply((_) => 'Europe/Oslo');
      expect(await gateway.timeZoneId(), 'Europe/Oslo');
      expect(calls, [isMethodCall('timeZoneId', arguments: null)]);
    });

    test('accepts real id shapes', () async {
      for (final id in [
        'America/Argentina/Buenos_Aires',
        'Etc/GMT+5',
        'America/Port-au-Prince',
        'UTC',
        'Australia/Lord_Howe',
      ]) {
        reply((_) => id);
        expect(await gateway.timeZoneId(), id);
      }
    });

    test('rejects anything that is not an id', () async {
      for (final value in <Object?>[
        null,
        '',
        42,
        'Europe/Oslo; rm -rf',
        '../etc/passwd',
        '/Europe/Oslo',
        'Europe Oslo',
        'A' * 65,
      ]) {
        reply((_) => value);
        expect(await gateway.timeZoneId(), isNull, reason: '$value');
      }
    });

    test('a platform error or missing handler gives null', () async {
      reply((_) => throw PlatformException(code: 'boom'));
      expect(await gateway.timeZoneId(), isNull);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await gateway.timeZoneId(), isNull);
    });
  });

  group('openNotificationSettings', () {
    test('reports whether the screen opened, sending no arguments', () async {
      reply((_) => true);
      expect(await gateway.openNotificationSettings(), isTrue);
      reply((_) => false);
      expect(await gateway.openNotificationSettings(), isFalse);
      expect(calls, [
        isMethodCall('openNotificationSettings', arguments: null),
        isMethodCall('openNotificationSettings', arguments: null),
      ]);
    });

    test('unexpected replies and failures give false', () async {
      reply((_) => 'yes');
      expect(await gateway.openNotificationSettings(), isFalse);
      reply((_) => throw PlatformException(code: 'boom'));
      expect(await gateway.openNotificationSettings(), isFalse);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await gateway.openNotificationSettings(), isFalse);
    });
  });
}
