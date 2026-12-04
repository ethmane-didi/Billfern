import 'dart:async';

import 'package:billfern/features/notifications/data/noop_notification_gateway.dart';
import 'package:billfern/features/notifications/data/notification_device_state.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/data/plugin_notification_gateway.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_identity.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

/// The native notification adapter (specification sections 3.1, 9, 11, 12
/// and 13), exercised through the real `flutter_local_notifications` Dart
/// code over a mocked platform channel, so the exact arguments iOS and
/// Android receive are checked. No notification is shown or scheduled.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // Far enough ahead that the plugin's own wall-clock check always passes.
  final now = DateTime.utc(2099, 1, 1, 9);
  const fp = '0123456789abcdef';

  final payload = ReminderPayload(
    scope: scope,
    subscriptionId: uid(7),
    kind: ReminderKind.renewal,
    date: DateTime(2099, 1, 8),
    offset: 3,
    fingerprintVersion: 1,
    fingerprint: fp,
  );

  PlannedReminder reminder({
    int id = 4242,
    DateTime? fireAt,
    ReminderPayload? withPayload,
  }) => PlannedReminder(
    key: payload.key,
    kind: ReminderKind.renewal,
    subscriptionId: uid(7),
    renewalDate: DateTime(2099, 1, 8),
    offsetDays: 3,
    localFireDate: DateTime(2099, 1, 5),
    fireAt: fireAt ?? DateTime.utc(2099, 1, 5, 8),
    notificationId: id,
    title: 'Netflix renews in 3 days',
    body: 'Expected charge: \$15.99 on Thu, Jan 8.',
    payload: withPayload ?? payload,
    fingerprint: fp,
  );

  late List<MethodCall> log;
  late Map<String, Object? Function(MethodCall)> replies;
  late PluginNotificationGateway gateway;

  List<String> methods() => [for (final call in log) call.method];

  MethodCall only(String method) =>
      log.singleWhere((call) => call.method == method);

  Map<Object?, Object?> args(String method) =>
      only(method).arguments as Map<Object?, Object?>;

  /// Simulates the native side calling into Dart (a tap).
  Future<void> nativeCalls(String method, Map<String, Object?> arguments) {
    final completer = Completer<void>();
    messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) => completer.complete(),
    );
    return completer.future;
  }

  void setUpPlatform(TargetPlatform platform) {
    debugDefaultTargetPlatformOverride = platform;
    if (platform == TargetPlatform.android) {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
    } else {
      IOSFlutterLocalNotificationsPlugin.registerWith();
    }
    log = [];
    replies = {'initialize': (_) => true};
    messenger.setMockMethodCallHandler(channel, (call) async {
      log.add(call);
      return replies[call.method]?.call(call);
    });
    gateway = PluginNotificationGateway(
      now: () => now,
      plugin: FlutterLocalNotificationsPlugin(),
    );
  }

  tearDown(() async {
    await gateway.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  void throwsGateway(
    Future<Object?> future,
    NotificationOperation operation,
    NotificationFailure failure,
  ) => expect(
    future,
    throwsA(
      isA<NotificationGatewayException>()
          .having((e) => e.operation, 'operation', operation)
          .having((e) => e.failure, 'failure', failure),
    ),
  );

  group('Android', () {
    setUp(() => setUpPlatform(TargetPlatform.android));

    group('initialization', () {
      test(
        'runs once, creates the channel, and never asks permission',
        () async {
          final results = await Future.wait([
            gateway.initialize(),
            gateway.initialize(),
          ]);
          expect(results, [true, true]);
          expect(await gateway.initialize(), isTrue);
          expect(methods(), ['initialize', 'createNotificationChannel']);
          expect(args('initialize'), {'defaultIcon': 'ic_stat_reminder'});
          final created = args('createNotificationChannel');
          expect(created['id'], ReminderChannel.id);
          expect(created['name'], ReminderChannel.name);
          expect(created['description'], ReminderChannel.description);
          expect(created['showBadge'], isFalse);
          expect(created['bypassDnd'], isFalse);
        },
      );

      test('a failed initialization is reported and retried', () async {
        var attempts = 0;
        replies['initialize'] = (_) {
          attempts++;
          if (attempts == 1) throw PlatformException(code: 'invalid_icon');
          return true;
        };
        expect(await gateway.initialize(), isFalse);
        expect(await gateway.initialize(), isTrue);
        expect(attempts, 2);
      });

      test(
        'operations fail recoverably while the plugin is unavailable',
        () async {
          replies['initialize'] = (_) => throw PlatformException(code: 'x');
          throwsGateway(
            gateway.pending(),
            NotificationOperation.pending,
            NotificationFailure.platform,
          );
          throwsGateway(
            gateway.schedule(reminder()),
            NotificationOperation.schedule,
            NotificationFailure.platform,
          );
        },
      );
    });

    group('permission', () {
      test('status mapping, without prompting', () async {
        replies['areNotificationsEnabled'] = (_) => true;
        expect(await gateway.permission(), NotificationPermission.granted);
        replies['areNotificationsEnabled'] = (_) => false;
        expect(
          await gateway.permission(),
          NotificationPermission.notDetermined,
        );
        replies['areNotificationsEnabled'] = (_) => null;
        expect(await gateway.permission(), NotificationPermission.unsupported);
        expect(methods(), isNot(contains('requestNotificationsPermission')));
      });

      test('an explicit request: granted', () async {
        replies['requestNotificationsPermission'] = (_) => true;
        expect(
          await gateway.requestPermission(),
          NotificationPermission.granted,
        );
        expect(methods(), contains('requestNotificationsPermission'));
      });

      test('an explicit request: refused, then reported as denied', () async {
        replies['requestNotificationsPermission'] = (_) => false;
        replies['areNotificationsEnabled'] = (_) => false;
        expect(
          await gateway.requestPermission(),
          NotificationPermission.denied,
        );
        expect(await gateway.permission(), NotificationPermission.denied);
      });

      group('history across restarts (device level)', () {
        late InMemoryNotificationDeviceState history;

        PluginNotificationGateway restarted() {
          final next = PluginNotificationGateway(
            now: () => now,
            plugin: FlutterLocalNotificationsPlugin(),
            permissionHistory: history,
          );
          addTearDown(next.dispose);
          return next;
        }

        setUp(() => history = InMemoryNotificationDeviceState());

        test('a refusal is still denied after a restart', () async {
          replies['areNotificationsEnabled'] = (_) => false;
          replies['requestNotificationsPermission'] = (_) => false;
          final first = restarted();
          expect(
            await first.permission(),
            NotificationPermission.notDetermined,
          );
          expect(
            await first.requestPermission(),
            NotificationPermission.denied,
          );
          expect(history.hasRequested, isTrue);
          expect(await restarted().permission(), NotificationPermission.denied);
        });

        test('granted, then turned off in Settings: denied', () async {
          replies['requestNotificationsPermission'] = (_) => true;
          expect(
            await restarted().requestPermission(),
            NotificationPermission.granted,
          );
          replies['areNotificationsEnabled'] = (_) => false;
          expect(await restarted().permission(), NotificationPermission.denied);
        });

        test('the operating system stays the source of truth', () async {
          await history.recordRequest();
          replies['areNotificationsEnabled'] = (_) => true;
          expect(
            await restarted().permission(),
            NotificationPermission.granted,
          );
        });

        test('failed or unanswered requests are not recorded', () async {
          replies['requestNotificationsPermission'] = (_) =>
              throw PlatformException(code: 'x');
          await expectLater(
            restarted().requestPermission(),
            throwsA(isA<NotificationGatewayException>()),
          );
          replies['requestNotificationsPermission'] = (_) => null;
          expect(
            await restarted().requestPermission(),
            NotificationPermission.unsupported,
          );
          expect(history.hasRequested, isFalse);
        });
      });

      test('never requests exact-alarm or full-screen permissions', () async {
        replies['requestNotificationsPermission'] = (_) => true;
        await gateway.requestPermission();
        await gateway.schedule(reminder());
        expect(
          methods(),
          isNot(
            anyOf(
              contains('requestExactAlarmsPermission'),
              contains('requestFullScreenIntentPermission'),
            ),
          ),
        );
      });

      test('a platform error is recoverable', () async {
        replies['areNotificationsEnabled'] = (_) =>
            throw PlatformException(code: 'x');
        throwsGateway(
          gateway.permission(),
          NotificationOperation.permission,
          NotificationFailure.platform,
        );
      });
    });

    group('scheduling', () {
      test('maps a reminder to an approximate, UTC-instant schedule', () async {
        await gateway.schedule(reminder());
        final call = args('zonedSchedule');
        expect(call['id'], 4242);
        expect(call['title'], 'Netflix renews in 3 days');
        expect(call['body'], 'Expected charge: \$15.99 on Thu, Jan 8.');
        expect(call['payload'], payload.encode());
        expect(call['timeZoneName'], 'UTC');
        expect(call['scheduledDateTime'], '2099-01-05T08:00:00');
        expect(call.containsKey('matchDateTimeComponents'), isFalse);
        final details = call['platformSpecifics'] as Map<Object?, Object?>;
        expect(details['scheduleMode'], 'inexactAllowWhileIdle');
        expect(details['icon'], 'ic_stat_reminder');
        expect(details['channelId'], ReminderChannel.id);
        expect(details['channelName'], ReminderChannel.name);
        expect(details['groupKey'], ReminderChannel.groupKey);
        expect(details['category'], 'reminder');
        expect(details['visibility'], NotificationVisibility.private.index);
        expect(details['fullScreenIntent'], isFalse);
      });

      test(
        'the same instant is sent whatever the DateTime zone flag',
        () async {
          final instant = DateTime.utc(2099, 3, 28, 1, 30);
          await gateway.schedule(reminder(fireAt: instant.toLocal()));
          expect(
            args('zonedSchedule')['scheduledDateTime'],
            '2099-03-28T01:30:00',
          );
        },
      );

      test('the lead time is re-checked with the injected clock', () async {
        throwsGateway(
          gateway.schedule(
            reminder(fireAt: now.add(const Duration(seconds: 60))),
          ),
          NotificationOperation.schedule,
          NotificationFailure.tooSoon,
        );
        throwsGateway(
          gateway.schedule(
            reminder(fireAt: now.subtract(const Duration(days: 1))),
          ),
          NotificationOperation.schedule,
          NotificationFailure.tooSoon,
        );
        await pumpEventQueue();
        expect(methods(), isNot(contains('zonedSchedule')));
        await gateway.schedule(
          reminder(fireAt: now.add(const Duration(seconds: 61))),
        );
        expect(methods(), contains('zonedSchedule'));
      });

      test('invalid ids and payloads never reach the platform', () async {
        for (final id in [0, -1, ReminderIdentity.maxId + 1]) {
          throwsGateway(
            gateway.schedule(reminder(id: id)),
            NotificationOperation.schedule,
            NotificationFailure.invalid,
          );
        }
        final malformed = ReminderPayload(
          scope: 'not-a-scope',
          subscriptionId: uid(7),
          kind: ReminderKind.renewal,
          date: DateTime(2099, 1, 8),
          offset: 3,
          fingerprintVersion: 1,
          fingerprint: fp,
        );
        throwsGateway(
          gateway.schedule(reminder(withPayload: malformed)),
          NotificationOperation.schedule,
          NotificationFailure.invalid,
        );
        await pumpEventQueue();
        expect(methods(), isNot(contains('zonedSchedule')));
      });

      test('a platform failure is typed and reveals nothing', () async {
        replies['zonedSchedule'] = (_) => throw PlatformException(
          code: 'error',
          message: 'Netflix renews in 3 days ${payload.encode()}',
        );
        try {
          await gateway.schedule(reminder());
          fail('expected an exception');
        } on NotificationGatewayException catch (e) {
          expect(e.operation, NotificationOperation.schedule);
          expect(e.failure, NotificationFailure.platform);
          final text = e.toString();
          for (final secret in ['Netflix', '15.99', scope, uid(7), '4242']) {
            expect(text, isNot(contains(secret)));
          }
        }
      });
    });

    group('reading the system state', () {
      test('pending requests convert field by field', () async {
        replies['pendingNotificationRequests'] = (_) => [
          {'id': 1, 'title': 'A', 'body': 'B', 'payload': 'p'},
          {'id': 2, 'title': null, 'body': null, 'payload': null},
        ];
        expect(await gateway.pending(), const [
          PendingNotification(id: 1, title: 'A', body: 'B', payload: 'p'),
          PendingNotification(id: 2),
        ]);
      });

      test('delivered notifications keep only id and payload', () async {
        replies['getActiveNotifications'] = (_) => [
          {'id': 5, 'title': 'Netflix', 'body': 'x', 'payload': 'p'},
          {'id': null, 'title': 'foreign', 'payload': 'q'},
        ];
        expect(await gateway.delivered(), const [
          DeliveredNotification(id: 5, payload: 'p'),
        ]);
      });

      test('failures are recoverable', () async {
        replies['pendingNotificationRequests'] = (_) =>
            throw PlatformException(code: 'x');
        replies['getActiveNotifications'] = (_) =>
            throw MissingPluginException();
        throwsGateway(
          gateway.pending(),
          NotificationOperation.pending,
          NotificationFailure.platform,
        );
        throwsGateway(
          gateway.delivered(),
          NotificationOperation.delivered,
          NotificationFailure.platform,
        );
      });
    });

    group('cancelling', () {
      test('one notification, and all of Billfern\'s', () async {
        await gateway.cancel(7);
        await gateway.cancelAll();
        expect(args('cancel'), {'id': 7, 'tag': null});
        expect(methods(), containsAllInOrder(['cancel', 'cancelAll']));
      });

      test('failures are recoverable', () async {
        replies['cancel'] = (_) => throw PlatformException(code: 'x');
        replies['cancelAll'] = (_) => throw PlatformException(code: 'x');
        throwsGateway(
          gateway.cancel(7),
          NotificationOperation.cancel,
          NotificationFailure.platform,
        );
        throwsGateway(
          gateway.cancelAll(),
          NotificationOperation.cancelAll,
          NotificationFailure.platform,
        );
      });
    });

    group('responses', () {
      Map<String, Object?> response(Object? rawPayload, {int type = 0}) => {
        'notificationId': 4242,
        'actionId': null,
        'input': null,
        'payload': rawPayload,
        'notificationResponseType': type,
      };

      test('warm taps carry only validated payloads', () async {
        await gateway.initialize();
        final taps = <NotificationTap>[];
        final subscription = gateway.taps.listen(taps.add);
        await nativeCalls(
          'didReceiveNotificationResponse',
          response(payload.encode()),
        );
        await nativeCalls(
          'didReceiveNotificationResponse',
          response('{"app":"billfern","v":1,"scope":"x"}'),
        );
        await nativeCalls('didReceiveNotificationResponse', response(null));
        await pumpEventQueue();
        await subscription.cancel();

        expect(taps, hasLength(3));
        expect(taps[0].payload, payload);
        expect(taps[0].notificationId, 4242);
        expect(taps[0].launchedApp, isFalse);
        expect(taps[1].isMalformed, isTrue);
        expect(taps[2].isMalformed, isTrue);
      });

      test('actions and dismissals are not taps', () async {
        await gateway.initialize();
        final taps = <NotificationTap>[];
        final subscription = gateway.taps.listen(taps.add);
        await nativeCalls(
          'didReceiveNotificationResponse',
          response(payload.encode(), type: 1),
        );
        await nativeCalls(
          'didReceiveNotificationResponse',
          response(payload.encode(), type: 2),
        );
        await pumpEventQueue();
        await subscription.cancel();
        expect(taps, isEmpty);
      });

      test(
        'taps before anyone listens are buffered, then delivered once',
        () async {
          await gateway.initialize();
          await nativeCalls(
            'didReceiveNotificationResponse',
            response(payload.encode()),
          );
          // The same response reported twice is delivered once.
          await nativeCalls(
            'didReceiveNotificationResponse',
            response(payload.encode()),
          );
          final taps = <NotificationTap>[];
          final subscription = gateway.taps.listen(taps.add);
          await pumpEventQueue();
          await subscription.cancel();
          expect(taps, hasLength(1));
          expect(taps.single.payload, payload);
        },
      );

      test('an identity change drops undelivered taps', () async {
        await gateway.initialize();
        await nativeCalls(
          'didReceiveNotificationResponse',
          response(payload.encode()),
        );
        gateway.discardPendingTaps();
        final taps = <NotificationTap>[];
        final subscription = gateway.taps.listen(taps.add);
        await pumpEventQueue();
        await subscription.cancel();
        expect(taps, isEmpty);
      });

      test('the launch tap is not delivered again as a warm tap', () async {
        replies['getNotificationAppLaunchDetails'] = (_) => {
          'notificationLaunchedApp': true,
          'notificationResponse': response(payload.encode()),
        };
        expect((await gateway.takeLaunchTap())!.payload, payload);
        await nativeCalls(
          'didReceiveNotificationResponse',
          response(payload.encode()),
        );
        final taps = <NotificationTap>[];
        final subscription = gateway.taps.listen(taps.add);
        await pumpEventQueue();
        await subscription.cancel();
        expect(taps, isEmpty);
      });

      test('the launch tap is validated and returned once', () async {
        replies['getNotificationAppLaunchDetails'] = (_) => {
          'notificationLaunchedApp': true,
          'notificationResponse': response(payload.encode()),
        };
        final tap = await gateway.takeLaunchTap();
        expect(tap, isNotNull);
        expect(tap!.launchedApp, isTrue);
        expect(tap.payload, payload);
        expect(await gateway.takeLaunchTap(), isNull);
        expect(
          methods().where((m) => m == 'getNotificationAppLaunchDetails'),
          hasLength(1),
        );
      });

      test('a malformed launch payload is flagged, not trusted', () async {
        replies['getNotificationAppLaunchDetails'] = (_) => {
          'notificationLaunchedApp': true,
          'notificationResponse': response('{"sub":"netflix"}'),
        };
        final tap = await gateway.takeLaunchTap();
        expect(tap!.isMalformed, isTrue);
        expect(tap.toString(), isNot(contains('netflix')));
      });

      test('no launch tap when a notification didn\'t start the app', () async {
        replies['getNotificationAppLaunchDetails'] = (_) => {
          'notificationLaunchedApp': false,
        };
        expect(await gateway.takeLaunchTap(), isNull);
      });

      test('a launch-details failure is recoverable', () async {
        replies['getNotificationAppLaunchDetails'] = (_) =>
            throw PlatformException(code: 'x');
        throwsGateway(
          gateway.takeLaunchTap(),
          NotificationOperation.launchDetails,
          NotificationFailure.platform,
        );
      });
    });
  });

  group('iOS', () {
    setUp(() => setUpPlatform(TargetPlatform.iOS));

    test('initialization never asks permission and shows no badge', () async {
      expect(await gateway.initialize(), isTrue);
      expect(methods(), ['initialize']);
      final settings = args('initialize');
      expect(settings['requestAlertPermission'], isFalse);
      expect(settings['requestSoundPermission'], isFalse);
      expect(settings['requestBadgePermission'], isFalse);
      expect(settings['requestProvisionalPermission'], isFalse);
      expect(settings['requestCriticalPermission'], isFalse);
      expect(settings['defaultPresentAlert'], isTrue);
      expect(settings['defaultPresentBanner'], isTrue);
      expect(settings['defaultPresentList'], isTrue);
      expect(settings['defaultPresentBadge'], isFalse);
    });

    test('initialization completes even before permission', () async {
      // The iOS plugin answers whether permission was granted.
      replies['initialize'] = (_) => false;
      expect(await gateway.initialize(), isTrue);
    });

    test('permission status mapping', () async {
      replies['checkPermissions'] = (_) => {'isEnabled': true};
      expect(await gateway.permission(), NotificationPermission.granted);
      replies['checkPermissions'] = (_) => {'isEnabled': false};
      expect(await gateway.permission(), NotificationPermission.notDetermined);
      replies['checkPermissions'] = (_) => null;
      expect(await gateway.permission(), NotificationPermission.unsupported);
      expect(methods(), isNot(contains('requestPermissions')));
    });

    test('an explicit request asks for alerts and sounds only', () async {
      replies['requestPermissions'] = (_) => false;
      replies['checkPermissions'] = (_) => {'isEnabled': false};
      expect(await gateway.requestPermission(), NotificationPermission.denied);
      expect(args('requestPermissions'), {
        'sound': true,
        'alert': true,
        'badge': false,
        'provisional': false,
        'critical': false,
        'carPlay': false,
        'providesAppNotificationSettings': false,
      });
      expect(await gateway.permission(), NotificationPermission.denied);
    });

    test(
      'scheduling uses the renewals thread, no badge, UTC instant',
      () async {
        await gateway.schedule(reminder());
        final call = args('zonedSchedule');
        expect(call['id'], 4242);
        expect(call['payload'], payload.encode());
        expect(call['timeZoneName'], 'UTC');
        expect(call['scheduledDateTime'], '2099-01-05T08:00:00');
        final details = call['platformSpecifics'] as Map<Object?, Object?>;
        expect(details['threadIdentifier'], ReminderChannel.threadIdentifier);
        expect(details['presentBadge'], isFalse);
        expect(details['presentAlert'], isTrue);
        expect(details['interruptionLevel'], InterruptionLevel.active.index);
        expect(details['badgeNumber'], isNull);
      },
    );

    test('warm taps work the same way', () async {
      await gateway.initialize();
      final next = gateway.taps.first;
      await nativeCalls('didReceiveNotificationResponse', {
        'notificationId': 1,
        'payload': payload.encode(),
        'notificationResponseType': 0,
      });
      expect((await next).payload, payload);
    });
  });

  group('NoopNotificationGateway', () {
    const noop = NoopNotificationGateway();

    test('is unsupported, empty and inert', () async {
      expect(noop.isSupported, isFalse);
      noop.discardPendingTaps();
      expect(await noop.initialize(), isFalse);
      expect(await noop.permission(), NotificationPermission.unsupported);
      expect(
        await noop.requestPermission(),
        NotificationPermission.unsupported,
      );
      expect(await noop.pending(), isEmpty);
      expect(await noop.delivered(), isEmpty);
      expect(await noop.takeLaunchTap(), isNull);
      expect(await noop.taps.isEmpty, isTrue);
      await noop.schedule(reminder());
      await noop.cancel(1);
      await noop.cancelAll();
      expect(await noop.pending(), isEmpty);
    });
  });

  group('NotificationTap', () {
    test('decodes strictly and never prints payload contents', () {
      final good = NotificationTap.fromRaw(
        notificationId: 1,
        rawPayload: payload.encode(),
        launchedApp: false,
      );
      expect(good.payload, payload);
      expect(good.toString(), isNot(contains(uid(7))));
      expect(good.toString(), isNot(contains(scope)));

      for (final raw in [
        null,
        '',
        'garbage',
        payload.encode().replaceFirst('"v":1', '"v":2'),
        payload.encode().replaceFirst(uid(7), 'netflix'),
      ]) {
        final tap = NotificationTap.fromRaw(
          notificationId: 1,
          rawPayload: raw,
          launchedApp: true,
        );
        expect(tap.isMalformed, isTrue, reason: raw);
      }
    });

    test('pending and delivered values never print text or payloads', () {
      const pending = PendingNotification(
        id: 3,
        title: 'Netflix',
        body: '15.99',
        payload: 'secret',
      );
      const delivered = DeliveredNotification(id: 3, payload: 'secret');
      for (final text in [pending.toString(), delivered.toString()]) {
        expect(text, isNot(anyOf(contains('Netflix'), contains('secret'))));
      }
    });
  });
}
