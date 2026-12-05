import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/notifications/application/notification_tap_resolver.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/domain/notification_preferences.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_settings_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/reminder_scheduling_providers.dart';
import 'package:billfern/features/notifications/presentation/screens/notification_settings_screen.dart';
import 'package:billfern/features/onboarding/presentation/screens/welcome_screen.dart';
import 'package:billfern/features/subscriptions/presentation/screens/subscription_details_screen.dart';
import 'package:billfern/features/subscriptions/presentation/screens/subscriptions_screen.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fixed_clock.dart';
import 'fake_notification_gateway.dart';
import 'notification_fixtures.dart' show otherScope, rsub, scope, uid;

class _Ui {
  _Ui(this.tester, this.os);

  final WidgetTester tester;
  final FakeNotificationGateway os;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

  String get path => container
      .read(appRouterProvider)
      .routerDelegate
      .currentConfiguration
      .uri
      .path;

  /// The active identity's scope (created on the first settings write).
  String get activeScope =>
      container.read(notificationSettingsProvider).scopeId!;

  Future<void> tap(String? payload, {int id = 11}) async {
    os.tap(id, payload);
    await tester.pumpAndSettle();
  }
}

String _payload(
  String scope, {
  String? sub,
  ReminderKind kind = ReminderKind.renewal,
}) => ReminderPayload(
  scope: scope,
  subscriptionId:
      sub ??
      (kind == ReminderKind.replenish
          ? ReminderPayload.noSubscription
          : uid(1)),
  kind: kind,
  date: DateTime(2026, 12, 10),
  offset: kind == ReminderKind.replenish ? 0 : 3,
  fingerprintVersion: 1,
  fingerprint: '0123456789abcdef',
).encode();

Future<_Ui> _pump(
  WidgetTester tester, {
  DataMode mode = DataMode.personal,
  bool onboarded = true,
}) async {
  final os = FakeNotificationGateway(now: () => fixedNow);
  await pumpBillfern(
    tester,
    seed: [
      rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10)),
      rsub(2, name: 'Spotify', anchor: DateTime(2026, 12, 2)),
    ],
    mode: mode,
    onboarded: onboarded,
    overrides: [notificationGatewayProvider.overrideWithValue(os)],
  );
  final ui = _Ui(tester, os);
  // The identity's scope (session settings: no local store in widget
  // tests).
  await ui.container
      .read(notificationSettingsProvider.notifier)
      .update((p) => p.copyWith(enabled: true));
  await tester.pumpAndSettle();
  return ui;
}

Finder get _snack => find.byType(SnackBar);

void main() {
  testWidgets('a warm tap opens the subscription inside Subscriptions', (
    tester,
  ) async {
    final ui = await _pump(tester);
    await ui.tap(_payload(ui.activeScope));
    expect(find.byType(SubscriptionDetailsScreen), findsOneWidget);
    expect(find.text('Netflix'), findsWidgets);
    expect(ui.path, AppRoutes.subscriptionDetails(uid(1)));
    // Back returns to the list (the Subscriptions branch).
    await tapBack(tester);
    expect(find.byType(SubscriptionsScreen), findsOneWidget);
  });

  testWidgets('a tap that arrives on resume is handled the same way', (
    tester,
  ) async {
    final ui = await _pump(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    ui.os.tap(12, _payload(ui.activeScope, sub: uid(2)));
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(ui.path, AppRoutes.subscriptionDetails(uid(2)));
  });

  testWidgets('a cold-start tap is routed once the app is ready, and the '
      'same response reported again does not navigate twice', (tester) async {
    final payload = _payload(scope);
    final os = FakeNotificationGateway(now: () => fixedNow)
      ..launchTap = NotificationTap.fromRaw(
        notificationId: 21,
        rawPayload: payload,
        launchedApp: true,
      );
    await pumpBillfern(
      tester,
      seed: [rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10))],
      overrides: [
        notificationGatewayProvider.overrideWithValue(os),
        // A restored identity whose scope already exists.
        notificationSettingsProvider.overrideWith(() => _ScopedSettings(scope)),
      ],
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(BillfernApp)),
    );
    String path() =>
        c.read(appRouterProvider).routerDelegate.currentConfiguration.uri.path;
    expect(path(), AppRoutes.subscriptionDetails(uid(1)));
    expect(os.launchTap, isNull, reason: 'taken once');

    // Back home; the same response arrives again as a warm tap.
    c.read(appRouterProvider).go('/');
    await tester.pumpAndSettle();
    os.tap(21, payload);
    await tester.pumpAndSettle();
    expect(path(), '/');
  });

  testWidgets('a malformed payload opens Home and nothing else', (
    tester,
  ) async {
    final ui = await _pump(tester);
    ui.container.read(appRouterProvider).go(AppRoutes.notifications);
    await tester.pumpAndSettle();
    await ui.tap('{"app":"billfern","v":1}');
    expect(ui.path, '/');
    expect(_snack, findsNothing);
    await ui.tap('not json', id: 13);
    expect(ui.path, '/');
  });

  testWidgets('a previous account\'s reminder opens Home with a notice and '
      'reveals nothing', (tester) async {
    final ui = await _pump(tester);
    await ui.tap(_payload(otherScope));
    expect(ui.path, '/');
    expect(find.text(NotificationTapResolver.otherAccount), findsOneWidget);
    expect(find.byType(SubscriptionDetailsScreen), findsNothing);
  });

  testWidgets('the replenishment notice opens reminder settings', (
    tester,
  ) async {
    final ui = await _pump(tester);
    await ui.tap(_payload(ui.activeScope, kind: ReminderKind.replenish));
    expect(find.byType(NotificationSettingsScreen), findsOneWidget);
    expect(ui.path, AppRoutes.notifications);
  });

  testWidgets('a deleted subscription opens the list with a notice', (
    tester,
  ) async {
    final ui = await _pump(tester);
    await ui.tap(_payload(ui.activeScope, sub: uid(9)));
    expect(find.byType(SubscriptionsScreen), findsOneWidget);
    expect(find.text(NotificationTapResolver.notFound), findsOneWidget);
  });

  testWidgets('sample mode never searches sample data', (tester) async {
    final ui = await _pump(tester, mode: DataMode.sample);
    await ui.tap(_payload(ui.activeScope));
    expect(find.byType(SubscriptionsScreen), findsOneWidget);
    expect(find.byType(SubscriptionDetailsScreen), findsNothing);
    expect(
      find.text(NotificationTapResolver.sampleModeMessage),
      findsOneWidget,
    );
  });

  testWidgets('before onboarding is complete the tap is discarded', (
    tester,
  ) async {
    final ui = await _pump(tester, onboarded: false);
    await ui.tap(_payload(ui.activeScope));
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.byType(SubscriptionDetailsScreen), findsNothing);
  });

  testWidgets('a duplicate tap navigates once', (tester) async {
    final ui = await _pump(tester);
    final payload = _payload(ui.activeScope);
    await ui.tap(payload);
    expect(ui.path, AppRoutes.subscriptionDetails(uid(1)));
    ui.container.read(appRouterProvider).go('/');
    await tester.pumpAndSettle();
    await ui.tap(payload);
    expect(ui.path, '/');
  });

  testWidgets('a tap during an identity change is checked against the new '
      'identity', (tester) async {
    final identity = _Identity(scope);
    final os = FakeNotificationGateway(now: () => fixedNow);
    await pumpBillfern(
      tester,
      seed: [rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 10))],
      overrides: [
        notificationGatewayProvider.overrideWithValue(os),
        notificationSettingsProvider.overrideWith(
          () => _SwitchableSettings(identity),
        ),
      ],
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BillfernApp)),
    );
    final scheduling = container.read(reminderSchedulingProvider.notifier);
    // The switch gives the app another identity (another scope). The tap
    // arrives while it is queued, so it must be checked afterwards.
    final change = scheduling.changeIdentity(() async {
      identity.scope = otherScope;
      container.invalidate(notificationSettingsProvider);
    });
    os.tap(31, _payload(scope));
    await tester.pumpAndSettle();
    await change;
    await tester.pumpAndSettle();
    expect(find.byType(SubscriptionDetailsScreen), findsNothing);
    expect(
      container
          .read(appRouterProvider)
          .routerDelegate
          .currentConfiguration
          .uri
          .path,
      '/',
    );
    expect(find.text(NotificationTapResolver.otherAccount), findsOneWidget);
  });
}

/// The active identity's scope, changed by a simulated identity switch.
class _Identity {
  _Identity(this.scope);

  String scope;
}

/// Session settings whose scope follows [identity].
class _SwitchableSettings extends NotificationSettingsController {
  _SwitchableSettings(this.identity);

  final _Identity identity;

  @override
  NotificationPreferences build() =>
      super.build().copyWith(scopeId: identity.scope);
}

/// Session settings that already carry [scope] (a restored identity).
class _ScopedSettings extends NotificationSettingsController {
  _ScopedSettings(this.scope);

  final String scope;

  @override
  NotificationPreferences build() => super.build().copyWith(scopeId: scope);
}
