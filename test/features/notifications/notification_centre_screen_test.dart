import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:billfern/features/notifications/application/reminder_schedule_status.dart';
import 'package:billfern/features/notifications/data/device_gateway.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_settings_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/reminder_scheduling_providers.dart';
import 'package:billfern/features/notifications/presentation/notification_centre_copy.dart';
import 'package:billfern/features/notifications/presentation/screens/notification_centre_screen.dart';
import 'package:billfern/features/notifications/presentation/screens/notification_settings_screen.dart';
import 'package:billfern/features/subscriptions/presentation/screens/subscription_details_screen.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fixed_clock.dart';
import 'fake_notification_gateway.dart';
import 'notification_fixtures.dart' show rsub, uid;

class _FixedScheduling extends ReminderSchedulingController {
  _FixedScheduling(this._initial);

  final ReminderScheduleStatus _initial;
  int requests = 0;

  @override
  ReminderScheduleStatus build() => _initial;

  @override
  void request() => requests++;

  void publish(ReminderScheduleStatus status) => state = status;
}

class _Device implements DeviceGateway {
  int opens = 0;

  @override
  Future<String?> timeZoneId() async => 'Etc/UTC';

  @override
  Future<bool> openNotificationSettings() async {
    opens++;
    return true;
  }
}

class _Ui {
  _Ui(this.tester, this.os, this.scheduling, this.device);

  final WidgetTester tester;
  final FakeNotificationGateway os;
  final _FixedScheduling scheduling;
  final _Device device;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

  Future<void> enable({bool hideDetails = false}) async {
    await container
        .read(notificationSettingsProvider.notifier)
        .update((p) => p.copyWith(enabled: true, hideDetails: hideDetails));
    await tester.pumpAndSettle();
  }

  Future<void> publish(ReminderScheduleStatus status) async {
    scheduling.publish(status);
    await tester.pumpAndSettle();
  }
}

final List<Subscription> _seed = [
  rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10)),
  rsub(2, name: 'Spotify', anchor: DateTime(2026, 12, 2), priceMinor: 1099),
];

UpcomingReminder _reminder(
  int n, {
  required DateTime renewal,
  int offset = 3,
  ReminderKind kind = ReminderKind.renewal,
}) => UpcomingReminder(
  // 09:00 local, whatever the machine's zone.
  fireAt: DateTime(
    renewal.year,
    renewal.month,
    renewal.day - offset,
    9,
  ).toUtc(),
  title: 'Service renews soon',
  kind: kind,
  subscriptionId: uid(n),
  renewalDate: renewal,
  offsetDays: offset,
);

ReminderScheduleStatus _scheduled(
  List<UpcomingReminder> reminders, {
  ReminderScheduleState state = ReminderScheduleState.scheduled,
}) => ReminderScheduleStatus(
  state,
  pendingCount: reminders.length,
  failureCount: state == ReminderScheduleState.partial ? 1 : 0,
  upcoming: reminders.take(UpcomingReminder.listLimit).toList(),
  upcomingTotal: reminders.length,
  scheduled: reminders,
);

const _off = ReminderScheduleStatus(ReminderScheduleState.off);

Future<_Ui> _pump(
  WidgetTester tester, {
  NotificationPermission permission = NotificationPermission.granted,
  ReminderScheduleStatus status = _off,
  DataMode mode = DataMode.personal,
  Size size = const Size(393, 1400),
  double textScale = 1,
  bool open = true,
}) async {
  final os = FakeNotificationGateway(now: () => fixedNow)
    ..permissionValue = permission
    ..requestResult = NotificationPermission.granted;
  final scheduling = _FixedScheduling(status);
  final device = _Device();
  await pumpBillfern(
    tester,
    seed: _seed,
    mode: mode,
    size: size,
    textScale: textScale,
    overrides: [
      notificationGatewayProvider.overrideWithValue(os),
      deviceGatewayProvider.overrideWithValue(device),
      reminderSchedulingProvider.overrideWith(() => scheduling),
    ],
  );
  final ui = _Ui(tester, os, scheduling, device);
  if (open) {
    ui.container.read(appRouterProvider).go(AppRoutes.notificationCentre);
    await tester.pumpAndSettle();
  }
  return ui;
}

Finder _inCentre(Finder finder) => find.descendant(
  of: find.byType(NotificationCentreScreen),
  matching: finder,
);

Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(
      finder,
      200,
      scrollable: _inCentre(find.byType(Scrollable)).first,
    );

void main() {
  group('navigation', () {
    testWidgets('the dashboard bell opens the notification centre (no '
        'placeholder) and back returns to Home', (tester) async {
      await _pump(tester, open: false);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Notifications')));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationCentreScreen), findsOneWidget);
      expect(find.textContaining('coming soon'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await tapBack(tester);
      expect(find.byType(NotificationCentreScreen), findsNothing);
      expect(find.byType(DashboardScreen), findsOneWidget);
    });

    testWidgets('the route is /notifications inside the Home tab', (
      tester,
    ) async {
      final ui = await _pump(tester);
      expect(AppRoutes.notificationCentre, '/notifications');
      expect(
        ui.container
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .uri
            .path,
        '/notifications',
      );
    });

    testWidgets('Reminder settings opens the settings screen', (tester) async {
      await _pump(tester);
      await tester.tap(find.bySemanticsLabel('Reminder settings').first);
      await tester.pumpAndSettle();
      expect(find.byType(NotificationSettingsScreen), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('off: explains reminders, offers to turn them on, and '
        'opening never asks for permission', (tester) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      expect(ui.os.requestPermissionCalls, 0);
      expect(find.text('Reminders are off'), findsOneWidget);
      expect(find.text(NotificationCentreCopy.purposeTitle), findsOneWidget);
      expect(find.text('Turn on reminders'), findsOneWidget);
      expect(find.text('SCHEDULED REMINDERS'), findsNothing);
    });

    testWidgets('turning on uses the explanation, then the system prompt', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      await tester.tap(find.text('Turn on reminders'));
      await tester.pumpAndSettle();
      expect(find.text('Turn on renewal reminders'), findsOneWidget);
      expect(ui.os.requestPermissionCalls, 0);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(ui.os.requestPermissionCalls, 1);
      expect(ui.container.read(notificationSettingsProvider).enabled, isTrue);
    });

    testWidgets('"Not now" leaves reminders off without a prompt', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      await tester.tap(find.text('Turn on reminders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(ui.os.requestPermissionCalls, 0);
      expect(ui.container.read(notificationSettingsProvider).enabled, isFalse);
    });

    testWidgets('permission required: allow, and nothing listed', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      await ui.enable();
      expect(find.text('Allow notifications to get reminders'), findsOneWidget);
      expect(find.text('Allow notifications'), findsOneWidget);
      expect(
        find.text('Nothing is scheduled until you allow notifications.'),
        findsOneWidget,
      );
      expect(ui.os.requestPermissionCalls, 0);
    });

    testWidgets('blocked: explains, opens Settings, refreshes on return and '
        'never shows reminders as scheduled', (tester) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.denied,
        status: _scheduled([_reminder(1, renewal: DateTime(2026, 12, 10))]),
      );
      await ui.enable();
      expect(
        find.text(
          "Notifications are turned off for Billfern — reminders won't be "
          'delivered',
        ),
        findsOneWidget,
      );
      expect(find.text('Netflix'), findsNothing, reason: 'not scheduled');
      expect(
        find.textContaining('Nothing is scheduled while notifications'),
        findsOneWidget,
      );
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(ui.device.opens, 1);

      // The user allows notifications in the system Settings and returns.
      ui.os.permissionValue = NotificationPermission.granted;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text('Open Settings'), findsNothing);
      expect(find.text('Netflix'), findsOneWidget);
    });

    testWidgets('an empty schedule is a calm empty state, not an error', (
      tester,
    ) async {
      final ui = await _pump(tester, status: _scheduled(const []));
      await ui.enable();
      expect(find.text(NotificationCentreCopy.noneTitle), findsOneWidget);
      expect(find.text("Reminders couldn't be updated"), findsNothing);
      await tester.tap(find.text('Change reminder days'));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationSettingsScreen), findsOneWidget);
    });

    testWidgets('updating and failures say so instead of listing', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        status: const ReminderScheduleStatus(
          ReminderScheduleState.updateFailed,
        ),
      );
      await ui.enable();
      expect(find.text("Reminders couldn't be updated"), findsOneWidget);
      expect(
        find.textContaining("Reminders couldn't be confirmed yet"),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(ui.scheduling.requests, greaterThan(0));

      ui.container.read(reminderUpdatingProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('Updating reminders…'), findsWidgets);
    });

    testWidgets('partial: lists only confirmed reminders and offers retry', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        status: _scheduled([
          _reminder(2, renewal: DateTime(2026, 12, 2)),
        ], state: ReminderScheduleState.partial),
      );
      await ui.enable();
      expect(find.text("Some reminders couldn't be set"), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.text('Netflix'), findsNothing);
      final before = ui.scheduling.requests;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(ui.scheduling.requests, before + 1);
    });
  });

  group('scheduled reminders', () {
    testWidgets('show the subscription, charge, renewal and reminder time, '
        'and open the subscription', (tester) async {
      final ui = await _pump(
        tester,
        status: _scheduled([
          _reminder(2, renewal: DateTime(2026, 12, 2)),
          _reminder(1, renewal: DateTime(2026, 12, 10), offset: 1),
        ]),
      );
      await ui.enable();
      expect(find.text('Reminders are on'), findsOneWidget);
      expect(find.text('SCHEDULED REMINDERS'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.text(r'Renews Wed, Dec 2 · $10.99'), findsOneWidget);
      expect(
        find.text('Reminder Sun, Nov 29 · 9:00 AM · 3 days before'),
        findsOneWidget,
      );
      expect(find.text('Netflix'), findsOneWidget);
      expect(
        find.text('Reminder Wed, Dec 9 · 9:00 AM · 1 day before'),
        findsOneWidget,
      );
      expect(
        find.text('2 reminders confirmed for the next 60 days.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Spotify'));
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionDetailsScreen), findsOneWidget);
      expect(
        ui.container
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .uri
            .path,
        AppRoutes.subscriptionDetails(uid(2)),
      );
    });

    testWidgets('the yearly extra and the renewal day are labelled', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        status: _scheduled([
          _reminder(2, renewal: DateTime(2026, 12, 2), offset: 0),
          _reminder(
            1,
            renewal: DateTime(2027, 1, 10),
            offset: 30,
            kind: ReminderKind.annualExtra,
          ),
        ]),
      );
      await ui.enable();
      expect(find.textContaining('· On the renewal day'), findsOneWidget);
      expect(
        find.textContaining('· 30 days before · yearly plan'),
        findsOneWidget,
      );
    });

    testWidgets('a reminder for a removed subscription is shown generically '
        'and opens nothing', (tester) async {
      final ui = await _pump(
        tester,
        status: _scheduled([_reminder(9, renewal: DateTime(2026, 12, 2))]),
      );
      await ui.enable();
      expect(find.text('A subscription'), findsOneWidget);
      await tester.tap(find.text('A subscription'));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationCentreScreen), findsOneWidget);
    });

    testWidgets('with hidden details, names are explained as in-app only', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        status: _scheduled([_reminder(2, renewal: DateTime(2026, 12, 2))]),
      );
      await ui.enable(hideDetails: true);
      expect(find.text(NotificationCentreCopy.hiddenDetails), findsOneWidget);
    });

    testWidgets('sample mode never lists sample data and opens nothing', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        mode: DataMode.sample,
        status: _scheduled([_reminder(2, renewal: DateTime(2026, 12, 2))]),
      );
      await ui.enable();
      expect(find.text(NotificationCentreCopy.sampleNote), findsOneWidget);
      // The user's own subscription is listed, but the sample data
      // browser can't open it.
      expect(find.text('Spotify'), findsOneWidget);
      await tester.tap(find.text('Spotify'));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationCentreScreen), findsOneWidget);
    });

    testWidgets('delivered notifications are explained, not invented', (
      tester,
    ) async {
      await _pump(tester);
      await _scrollTo(tester, find.text(NotificationCentreCopy.about));
      expect(find.text(NotificationCentreCopy.about), findsOneWidget);
      expect(find.textContaining('unread'), findsNothing);
    });
  });

  group('accessibility and layout', () {
    testWidgets('rows are buttons with full labels; tap targets and '
        'contrast meet the guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(
        tester,
        status: _scheduled([_reminder(2, renewal: DateTime(2026, 12, 2))]),
      );
      await ui.enable();
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Spotify\. Renews Wed, Dec 2 · \$10\.99\. Reminder '),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('SCHEDULED REMINDERS'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    for (final size in const [
      Size(320, 568),
      Size(375, 812),
      Size(393, 852),
      Size(440, 956),
    ]) {
      for (final scale in const [1.0, 1.35]) {
        testWidgets('no overflow at $size and ${scale}x text', (tester) async {
          final ui = await _pump(
            tester,
            size: size,
            textScale: scale,
            permission: NotificationPermission.denied,
          );
          await ui.enable();
          await ui.publish(
            _scheduled([
              _reminder(2, renewal: DateTime(2026, 12, 2)),
              _reminder(1, renewal: DateTime(2026, 12, 10)),
            ]),
          );
          ui.os.permissionValue = NotificationPermission.granted;
          ui.container.invalidate(notificationPermissionProvider);
          await tester.pumpAndSettle();
          await tester.drag(
            _inCentre(find.byType(Scrollable)).first,
            const Offset(0, -4000),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
