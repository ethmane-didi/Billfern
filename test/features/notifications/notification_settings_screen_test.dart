import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_destination.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/notifications/application/reminder_schedule_status.dart';
import 'package:billfern/features/notifications/data/device_gateway.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_settings_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/reminder_scheduling_providers.dart';
import 'package:billfern/features/notifications/presentation/reminder_settings_copy.dart';
import 'package:billfern/features/notifications/presentation/screens/notification_settings_screen.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/providers/catalog_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:billfern/shared/widgets/app_switch.dart';
import 'package:billfern/shared/widgets/sample_data_banner.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';
import 'fake_notification_gateway.dart';

/// A scheduling controller with a fixed, test-controlled status: no
/// timers, and every reconcile request is counted.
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

/// Writes always fail.
class _FailingSettingsController extends NotificationSettingsController {
  @override
  Future<ReminderSaveResult> update(
    NotificationPreferences Function(NotificationPreferences) change,
  ) async => ReminderSaveResult.failed;
}

class _Device implements DeviceGateway {
  int opens = 0;
  bool result = true;

  @override
  Future<String?> timeZoneId() async => 'Etc/UTC';

  @override
  Future<bool> openNotificationSettings() async {
    opens++;
    return result;
  }
}

class _Ui {
  _Ui(this.tester, this.os, this.scheduling, this.device);

  final WidgetTester tester;
  final FakeNotificationGateway os;
  final _FixedScheduling? scheduling;
  final _Device device;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

  NotificationPreferences get preferences =>
      container.read(notificationSettingsProvider);

  Future<void> publish(ReminderScheduleStatus status) async {
    scheduling!.publish(status);
    await tester.pumpAndSettle();
  }

  /// Stores `enabled` directly (session repository, no prompt).
  Future<void> enable() async {
    await container
        .read(notificationSettingsProvider.notifier)
        .update((p) => p.copyWith(enabled: true));
    await tester.pumpAndSettle();
  }
}

const _off = ReminderScheduleStatus(ReminderScheduleState.off);

Future<void> _go(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(BillfernApp)))
      .read(appRouterProvider)
      .go(location);
  await tester.pumpAndSettle();
}

Future<_Ui> _pump(
  WidgetTester tester, {
  NotificationPermission permission = NotificationPermission.granted,
  ReminderScheduleStatus status = _off,
  bool supported = true,
  bool fixedStatus = true,
  DataMode mode = DataMode.personal,
  Size size = const Size(393, 1400),
  double textScale = 1,
  bool open = true,
  List<Override> overrides = const [],
}) async {
  final os = FakeNotificationGateway(
    now: () => fixedNow,
    isSupported: supported,
  )..permissionValue = permission;
  final scheduling = fixedStatus ? _FixedScheduling(status) : null;
  final device = _Device();
  await pumpBillfern(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    overrides: [
      notificationGatewayProvider.overrideWithValue(os),
      deviceGatewayProvider.overrideWithValue(device),
      if (scheduling != null)
        reminderSchedulingProvider.overrideWith(() => scheduling),
      ...overrides,
    ],
  );
  if (open) await _go(tester, AppRoutes.notifications);
  return _Ui(tester, os, scheduling, device);
}

Finder _inScreen(Finder finder) => find.descendant(
  of: find.byType(NotificationSettingsScreen),
  matching: finder,
);

Finder get _masterSwitch => _inScreen(find.byType(AppSwitch)).first;

Future<void> _scrollToEnd(WidgetTester tester) async {
  await tester.drag(
    _inScreen(find.byType(Scrollable)).first,
    const Offset(0, -6000),
  );
  await tester.pumpAndSettle();
}

/// Moves the app through background and back, as returning from the
/// system Settings app does.
Future<void> _resume(WidgetTester tester) async {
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
}

UpcomingReminder _upcoming(int day, String name) => UpcomingReminder(
  fireAt: DateTime.utc(2026, 12, day, 9),
  title: '$name renews tomorrow',
  kind: ReminderKind.renewal,
);

void main() {
  group('navigation', () {
    testWidgets('Settings shows the reminders row and opens the screen', (
      tester,
    ) async {
      await _pump(tester, open: false);
      await openTab(tester, AppDestination.settings);
      expect(find.text('PREFERENCES'), findsOneWidget);
      await tapVisible(tester, find.bySemanticsLabel('Renewal reminders, Off'));
      expect(find.byType(NotificationSettingsScreen), findsOneWidget);
      expect(find.text("Get a heads-up before you're charged"), findsOneWidget);
      await tapBack(tester);
      expect(find.byType(NotificationSettingsScreen), findsNothing);
      expect(find.text('PREFERENCES'), findsOneWidget);
    });

    testWidgets('the Settings row reflects preference and delivery', (
      tester,
    ) async {
      final ui = await _pump(tester, open: false);
      await ui.enable();
      await openTab(tester, AppDestination.settings);
      expect(
        find.bySemanticsLabel(
          'Renewal reminders, 1 and 3 days before · 9:00 AM',
        ),
        findsOneWidget,
      );
      await ui.publish(
        const ReminderScheduleStatus(ReminderScheduleState.blocked),
      );
      expect(
        find.bySemanticsLabel(
          "Renewal reminders, Blocked — reminders won't be delivered",
        ),
        findsOneWidget,
      );
    });
  });

  group('defaults and permission', () {
    testWidgets('opening shows the defaults and never asks for permission', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      expect(ui.os.requestPermissionCalls, 0);
      expect(ui.os.calls('permission'), isNotEmpty, reason: 'read, not asked');
      expect(find.text('Reminders are off'), findsOneWidget);
      expect(find.text('Turn on reminders'), findsOneWidget);
      expect(
        tester.getSemantics(_masterSwitch),
        isSemantics(
          label: 'Renewal reminders',
          hasToggledState: true,
          isToggled: false,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      for (final (label, selected) in [
        ('1 day', true),
        ('3 days', true),
        ('7 days', false),
        ('14 days', false),
        ('30 days', false),
      ]) {
        expect(
          tester.getSemantics(_inScreen(find.text(label))),
          isSemantics(
            label: label,
            isButton: true,
            hasSelectedState: true,
            isSelected: selected,
            hasTapAction: true,
          ),
          reason: label,
        );
      }
      expect(find.bySemanticsLabel('Reminder time, 9:00 AM'), findsOneWidget);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp('^On the renewal day')),
        ),
        isSemantics(hasToggledState: true, isToggled: false),
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp('^Extra reminder 30 days before')),
        ),
        isSemantics(hasToggledState: true, isToggled: true),
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp('^Hide names and prices')),
        ),
        isSemantics(hasToggledState: true, isToggled: false),
      );
      // The upcoming list only appears once reminders are on.
      expect(find.text('UPCOMING REMINDERS'), findsNothing);
      handle.dispose();
    });

    testWidgets('turning on explains first; "Not now" asks nothing', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      await tapVisible(tester, find.text('Turn on reminders'));
      expect(find.text('Turn on renewal reminders'), findsOneWidget);
      expect(find.textContaining('Nothing is sent anywhere'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(ui.os.requestPermissionCalls, 0);
      expect(ui.preferences.enabled, isFalse);

      await tapVisible(tester, find.text('Turn on reminders'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(ui.os.requestPermissionCalls, 1);
      expect(ui.preferences.enabled, isTrue);
      expect(ui.scheduling!.requests, greaterThan(0));
      // On, but not yet confirmed by a reconcile.
      expect(find.text('Updating reminders…'), findsOneWidget);
      expect(find.text('Reminders are on'), findsNothing);

      await ui.publish(
        ReminderScheduleStatus(
          ReminderScheduleState.scheduled,
          pendingCount: 2,
          upcoming: [_upcoming(1, 'Spotify'), _upcoming(9, 'Netflix')],
          upcomingTotal: 2,
        ),
      );
      expect(find.text('Reminders are on'), findsOneWidget);
      expect(tester.getSemantics(_masterSwitch), isSemantics(isToggled: true));
      await _scrollToEnd(tester);
      expect(find.text('Spotify renews tomorrow'), findsOneWidget);
    });

    testWidgets('granted already: turns on without a prompt', (tester) async {
      final ui = await _pump(tester);
      await tapVisible(tester, find.text('Turn on reminders'));
      expect(find.text('Turn on renewal reminders'), findsNothing);
      expect(ui.os.requestPermissionCalls, 0);
      expect(ui.preferences.enabled, isTrue);
    });

    testWidgets('the master switch turns reminders on and off', (tester) async {
      final ui = await _pump(tester);
      await tester.tap(_masterSwitch);
      await tester.pumpAndSettle();
      expect(ui.preferences.enabled, isTrue);
      await tester.tap(_masterSwitch);
      await tester.pumpAndSettle();
      expect(ui.preferences.enabled, isFalse);
      expect(ui.os.requestPermissionCalls, 0);
    });

    testWidgets('a refusal keeps reminders off and explains how to fix it', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      ui.os.requestResult = NotificationPermission.denied;
      await tapVisible(tester, find.text('Turn on reminders'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(ui.preferences.enabled, isFalse);
      expect(find.text(ReminderSettingsCopy.deniedTitle), findsOneWidget);
      expect(
        find.text('Settings → Apps → Billfern → Notifications'),
        findsOneWidget,
      );
      expect(find.text('Turn on reminders'), findsNothing);

      await tapVisible(tester, find.text('Open Settings'));
      expect(ui.device.opens, 1);
      expect(ui.os.requestPermissionCalls, 1, reason: 'never asked again');

      // The user allows notifications in Settings and comes back.
      ui.os.permissionValue = NotificationPermission.granted;
      await _resume(tester);
      expect(find.text(ReminderSettingsCopy.deniedTitle), findsNothing);
      expect(find.text('Turn on reminders'), findsOneWidget);
    });

    testWidgets('Settings that cannot open say where to go', (tester) async {
      final ui = await _pump(tester, permission: NotificationPermission.denied);
      ui.device.result = false;
      await tapVisible(tester, find.text('Open Settings'));
      expect(
        find.text(ReminderSettingsCopy.openSettingsFailed),
        findsOneWidget,
      );
    });

    testWidgets('iOS guidance names the iOS path', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await _pump(tester, permission: NotificationPermission.denied);
        expect(
          find.text(
            'Settings → Notifications → Billfern → Allow Notifications',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Show Previews'), findsWidgets);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('blocked while on: no delivery claimed', (tester) async {
      final ui = await _pump(tester, permission: NotificationPermission.denied);
      await ui.enable();
      await ui.publish(
        const ReminderScheduleStatus(ReminderScheduleState.blocked),
      );
      expect(
        find.text("Blocked — reminders won't be delivered"),
        findsOneWidget,
      );
      expect(find.text('Reminders are on'), findsNothing);
      await _scrollToEnd(tester);
      expect(
        find.text('Not scheduled: notifications are blocked.'),
        findsOneWidget,
      );
    });

    testWidgets('on but never asked: "Allow notifications" asks once', (
      tester,
    ) async {
      final ui = await _pump(
        tester,
        permission: NotificationPermission.notDetermined,
      );
      await ui.enable();
      expect(find.text('Allow notifications to get reminders'), findsOneWidget);
      await tapVisible(tester, find.text('Allow notifications'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(ui.os.requestPermissionCalls, 1);
      expect(find.text('Allow notifications to get reminders'), findsNothing);
    });

    testWidgets('unavailable platforms: explained, switch disabled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester, supported: false, fixedStatus: false);
      expect(find.text('Not available on this device'), findsOneWidget);
      expect(find.text('Turn on reminders'), findsNothing);
      expect(
        tester.getSemantics(_masterSwitch),
        isSemantics(
          hasToggledState: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
      await tester.tap(_masterSwitch);
      await tester.pumpAndSettle();
      expect(ui.preferences.enabled, isFalse);
      await tapBack(tester);
      expect(
        find.bySemanticsLabel(
          'Renewal reminders, Not available on this device',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('preferences', () {
    testWidgets('days, renewal day, annual and privacy update the preview', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      // Tall enough to keep the preview built while the options change.
      final ui = await _pump(tester, size: const Size(393, 2200));
      expect(find.text('Example Music renews tomorrow'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Notification preview: Example Music renews tomorrow\. '),
        ),
        findsOneWidget,
      );
      expect(find.textContaining(r'Expected charge: $9.99'), findsOneWidget);

      await tapVisible(tester, _inScreen(find.text('1 day')));
      expect(ui.preferences.offsetsDays, [3]);
      expect(find.text('Example Music renews in 3 days'), findsOneWidget);

      await tapVisible(tester, _inScreen(find.text('3 days')));
      expect(ui.preferences.offsetsDays, isEmpty);
      expect(
        find.textContaining('No default reminder days selected'),
        findsOneWidget,
      );

      await tapVisible(tester, find.text('On the renewal day'));
      expect(ui.preferences.renewalDay, isTrue);
      expect(find.textContaining('No default reminder days'), findsNothing);
      expect(find.text('Example Music renews today'), findsOneWidget);

      await tapVisible(tester, find.text('Hide names and prices'));
      expect(ui.preferences.hideDetails, isTrue);
      expect(find.text('A subscription renews today'), findsOneWidget);
      expect(find.text('Open Billfern for details.'), findsOneWidget);
      expect(find.textContaining('Example Music'), findsNothing);

      await tapVisible(tester, find.text('Extra reminder 30 days before'));
      expect(ui.preferences.annualExtra, isFalse);

      await tapVisible(tester, _inScreen(find.text('30 days')));
      expect(ui.preferences.offsetsDays, [30]);

      // Every saved change asked for a reconcile; none prompted.
      expect(ui.scheduling!.requests, 6);
      expect(ui.os.requestPermissionCalls, 0);
      handle.dispose();
    });

    testWidgets('the reminder time is picked in 15-minute steps', (
      tester,
    ) async {
      final ui = await _pump(tester);
      await tapVisible(tester, find.bySemanticsLabel('Reminder time, 9:00 AM'));
      expect(find.text('Reminders at 9:00 AM'), findsOneWidget);
      await tester.tap(find.text('PM'));
      await tester.pump();
      await tester.tap(find.text('6'));
      await tester.pump();
      await tester.tap(find.text(':30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set 6:30 PM'));
      await tester.pumpAndSettle();
      expect(ui.preferences.reminderMinuteOfDay, 18 * 60 + 30);
      expect(find.bySemanticsLabel('Reminder time, 6:30 PM'), findsOneWidget);
      expect(find.textContaining('arrive at 6:30 PM'), findsOneWidget);
    });

    testWidgets('choices persist across navigation', (tester) async {
      await _pump(tester);
      await tapVisible(tester, _inScreen(find.text('7 days')));
      await tapBack(tester);
      await _go(tester, AppRoutes.notifications);
      expect(
        tester.getSemantics(_inScreen(find.text('7 days'))),
        isSemantics(isSelected: true),
      );
    });

    testWidgets('a failed save keeps the old value and says so', (
      tester,
    ) async {
      await _pump(
        tester,
        overrides: [
          notificationSettingsProvider.overrideWith(
            _FailingSettingsController.new,
          ),
        ],
      );
      await tapVisible(tester, _inScreen(find.text('7 days')));
      expect(find.text(ReminderSettingsCopy.saveFailed), findsOneWidget);
      expect(
        tester.getSemantics(_inScreen(find.text('7 days'))),
        isSemantics(isSelected: false),
      );
    });
  });

  group('status', () {
    testWidgets('every scheduling outcome has its own recoverable line', (
      tester,
    ) async {
      final ui = await _pump(tester);
      await ui.enable();
      expect(find.text('Updating reminders…'), findsOneWidget);

      await ui.publish(
        ReminderScheduleStatus(
          ReminderScheduleState.scheduled,
          pendingCount: 7,
          upcoming: [
            for (var day = 1; day <= 5; day++) _upcoming(day, 'Service $day'),
          ],
          upcomingTotal: 7,
          hasRemindersBeyondWindow: true,
        ),
      );
      expect(find.text('Reminders are on'), findsOneWidget);
      expect(
        find.text('7 reminders are set on this phone for the next 60 days.'),
        findsOneWidget,
      );
      await _scrollToEnd(tester);
      expect(find.text('Service 5 renews tomorrow'), findsOneWidget);
      expect(find.text('2 more scheduled'), findsOneWidget);
      expect(
        find.text('Later reminders are added whenever you open Billfern.'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsNothing);
      await scrollToTop(tester);

      await ui.publish(
        const ReminderScheduleStatus(ReminderScheduleState.scheduled),
      );
      expect(find.textContaining('No reminders are due'), findsOneWidget);

      for (final (state, title) in [
        (ReminderScheduleState.partial, "Some reminders couldn't be set"),
        (ReminderScheduleState.updateFailed, "Reminders couldn't be updated"),
        (ReminderScheduleState.zoneDeferred, 'Waiting for your time zone'),
        (ReminderScheduleState.isolationPending, 'Finishing a cleanup'),
      ]) {
        await ui.publish(ReminderScheduleStatus(state));
        expect(find.text(title), findsOneWidget, reason: state.name);
        final before = ui.scheduling!.requests;
        await tapVisible(tester, find.text('Try again'));
        expect(ui.scheduling!.requests, before + 1, reason: state.name);
        await scrollToTop(tester);
      }

      ui.container.read(reminderUpdatingProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('Updating reminders…'), findsOneWidget);
    });

    testWidgets('status changes are announced', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp('^Reminders are off')),
        ),
        isSemantics(isLiveRegion: true),
      );
      handle.dispose();
    });
  });

  group('sample data and identities', () {
    testWidgets('sample mode explains that reminders use personal data', (
      tester,
    ) async {
      await _pump(tester, mode: DataMode.sample);
      expect(_inScreen(find.byType(SampleDataBanner)), findsOneWidget);
      expect(find.text(ReminderSettingsCopy.sampleNote), findsOneWidget);
    });

    testWidgets('an open screen follows sign-in and never writes across', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(393, 1400) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final opener = memoryOpener(clock: () => fixedNow);
      final guest = (await tester.runAsync(
        () => opener.open(LocalIdentity.guest),
      ))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...baseTestOverrides,
            ...preferenceOverrides(),
            authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
            syncRemoteProvider.overrideWithValue(FakeSyncRemote(FakeCloud())),
            localStoreOpenerProvider.overrideWithValue(opener),
            initialLocalStoreProvider.overrideWithValue(guest),
            syncDebounceProvider.overrideWithValue(Duration.zero),
          ],
          child: const BillfernApp(),
        ),
      );
      final c = ProviderScope.containerOf(
        tester.element(find.byType(BillfernApp)),
      );
      await tester.runAsync(() => c.read(subscriptionCatalogProvider.future));
      await tester.pumpAndSettle();
      await _go(tester, AppRoutes.notifications);

      Future<void> drive(Future<void> action) async {
        var done = false;
        action.whenComplete(() => done = true).ignore();
        for (var i = 0; i < 20 && !done; i++) {
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pumpAndSettle();
        }
        expect(done, isTrue);
        await action;
      }

      final notifier = c.read(notificationSettingsProvider.notifier);
      await drive(
        notifier.update((p) => p.copyWith(offsetsDays: [...p.offsetsDays, 7])),
      );
      expect(guest.notificationSettings.settings.preferences.offsetsDays, [
        1,
        3,
        7,
      ]);
      expect(
        tester.getSemantics(_inScreen(find.text('7 days'))),
        isSemantics(isSelected: true),
      );

      final auth = c.read(authControllerProvider.notifier);
      await drive(auth.requestCode('alex@example.test', createAccount: false));
      await drive(auth.verifyCode('alex@example.test', '123456'));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
      }
      final account = c.read(activeLocalStoreProvider)!;
      expect(account.identity.isGuest, isFalse);
      // The open screen now shows the account's own (default) settings.
      expect(
        tester.getSemantics(_inScreen(find.text('7 days'))),
        isSemantics(isSelected: false),
      );
      await drive(
        c
            .read(notificationSettingsProvider.notifier)
            .update((p) => p.copyWith(offsetsDays: [...p.offsetsDays, 30])),
      );
      expect(account.notificationSettings.settings.preferences.offsetsDays, [
        1,
        3,
        30,
      ]);
      expect(guest.notificationSettings.settings.preferences.offsetsDays, [
        1,
        3,
        7,
      ]);
    });
  });

  group('layout and accessibility', () {
    testWidgets('small screens and large text do not overflow', (tester) async {
      for (final size in const [
        Size(320, 568),
        Size(375, 812),
        Size(393, 852),
        Size(440, 956),
      ]) {
        for (final scale in const [1.0, 1.35]) {
          // A fresh ProviderScope (and fresh overrides) for every size.
          await tester.pumpWidget(const SizedBox.shrink());
          final ui = await _pump(
            tester,
            permission: NotificationPermission.denied,
            size: size,
            textScale: scale,
          );
          await ui.enable();
          await ui.publish(
            ReminderScheduleStatus(
              ReminderScheduleState.scheduled,
              upcoming: [
                for (var d = 1; d <= 5; d++)
                  _upcoming(d, 'A long subscription name number $d'),
              ],
              upcomingTotal: 9,
            ),
          );
          await _scrollToEnd(tester);
          expect(tester.takeException(), isNull, reason: '$size × $scale');
          await scrollToTop(tester);
          await tapVisible(
            tester,
            find.bySemanticsLabel(RegExp('^Reminder time, ')),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'sheet $size × $scale',
          );
        }
      }
    });

    testWidgets('tap targets are large enough and labelled', (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester, permission: NotificationPermission.denied);
      await ui.enable();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('a dark system setting keeps the light design', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _pump(tester);
      expect(
        Theme.of(tester.element(find.byType(NotificationSettingsScreen)))
            .brightness,
        Brightness.light,
      );
    });
  });
}
