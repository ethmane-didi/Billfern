import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/domain/reminder_override.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/notification_settings_providers.dart';
import 'package:billfern/features/notifications/presentation/providers/subscription_reminder_providers.dart';
import 'package:billfern/features/notifications/presentation/reminder_settings_copy.dart';
import 'package:billfern/features/notifications/presentation/subscription_reminder_copy.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/reminder_preference.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/providers/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fixed_clock.dart';
import 'fake_notification_gateway.dart';
import 'notification_fixtures.dart' show rsub, uid;

/// Writes always fail.
class _FailingReminders extends SubscriptionRemindersController {
  @override
  Future<ReminderSaveResult> set(ReminderOverride override) async =>
      ReminderSaveResult.failed;
}

final Subscription _netflix = rsub(
  1,
  name: 'Netflix',
  anchor: DateTime(2026, 12, 10),
);

final Subscription _weekly = rsub(
  2,
  name: 'Gym',
  cycle: BillingCycle.weekly,
  anchor: DateTime(2026, 11, 30),
);

final Subscription _legacy = rsub(
  3,
  name: 'Storytel',
  anchor: DateTime(2026, 12, 5),
  reminder: ReminderPreference.oneWeekBefore,
);

class _Ui {
  _Ui(this.tester);

  final WidgetTester tester;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(BillfernApp)));

  Map<String, ReminderOverride> get records =>
      container.read(subscriptionRemindersProvider);

  Future<void> open(String id) async {
    container.read(appRouterProvider).go(AppRoutes.subscriptionDetails(id));
    await tester.pumpAndSettle();
  }

  Future<void> openSheet() async {
    await tapVisible(tester, find.bySemanticsLabel(RegExp('^Reminders\\. ')));
  }

  Future<void> tapInSheet(String text) async {
    await tester.tap(
      find.descendant(of: find.byType(BottomSheet), matching: find.text(text)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enable() async {
    await container
        .read(notificationSettingsProvider.notifier)
        .update((p) => p.copyWith(enabled: true));
    await tester.pumpAndSettle();
  }
}

Future<_Ui> _pump(
  WidgetTester tester, {
  List<Subscription>? seed,
  DataMode mode = DataMode.personal,
  List<Override> overrides = const [],
}) async {
  await pumpBillfern(
    tester,
    seed: seed ?? [_netflix, _weekly, _legacy],
    mode: mode,
    overrides: overrides,
  );
  final ui = _Ui(tester);
  await ui.enable();
  return ui;
}

void main() {
  group('details', () {
    testWidgets('the row shows the reminders in force and where they come '
        'from', (tester) async {
      final ui = await _pump(tester);
      // Before the first import, the legacy "1 day before" is in force.
      await ui.open(_netflix.id);
      expect(find.text('1 day before'), findsOneWidget);
      expect(
        find.text('Kept from your earlier reminder choice'),
        findsOneWidget,
      );
    });

    testWidgets('Default, Off and Custom are stored for the subscription', (
      tester,
    ) async {
      final ui = await _pump(tester);
      await ui.open(_netflix.id);
      await ui.openSheet();
      expect(find.text('Reminders for Netflix'), findsOneWidget);
      expect(find.text('Default: 1 and 3 days before'), findsOneWidget);
      expect(find.text(SubscriptionReminderCopy.legacyNote), findsOneWidget);

      await ui.tapInSheet('Default');
      expect(ui.records[uid(1)], ReminderOverride.inherit(uid(1)));
      expect(find.text(SubscriptionReminderCopy.legacyNote), findsNothing);

      await ui.tapInSheet('Off');
      expect(ui.records[uid(1)], ReminderOverride.off(uid(1)));

      await ui.tapInSheet('Custom');
      expect(
        ui.records[uid(1)],
        ReminderOverride.custom(uid(1), offsetsDays: [1, 3]),
      );
      await ui.tapInSheet('7 days');
      await ui.tapInSheet('1 day');
      expect(
        ui.records[uid(1)],
        ReminderOverride.custom(uid(1), offsetsDays: [3, 7]),
      );
      await ui.tapInSheet('Done');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('3 and 7 days before'), findsOneWidget);
      expect(find.text('Custom for this subscription'), findsOneWidget);
      // The synced legacy field is never written.
      expect(
        ui.container
            .read(subscriptionsProvider)
            .firstWhere((s) => s.id == uid(1))
            .reminder,
        ReminderPreference.oneDayBefore,
      );
    });

    testWidgets('an empty Custom choice is explained', (tester) async {
      final ui = await _pump(tester);
      await ui.open(_netflix.id);
      await ui.openSheet();
      // Netflix's imported choice is already Custom (1 day): start a fresh
      // Custom choice (the defaults, 1 and 3 days) and clear it.
      await ui.tapInSheet('Off');
      await ui.tapInSheet('Custom');
      expect(
        ui.records[uid(1)],
        ReminderOverride.custom(uid(1), offsetsDays: [1, 3]),
      );
      await ui.tapInSheet('1 day');
      await ui.tapInSheet('3 days');
      expect(
        ui.records[uid(1)],
        ReminderOverride.custom(uid(1), offsetsDays: const []),
      );
      expect(find.text(SubscriptionReminderCopy.noneSelected), findsOneWidget);
    });

    testWidgets('days longer than the billing period are not offered', (
      tester,
    ) async {
      final ui = await _pump(tester);
      await ui.open(_weekly.id);
      await ui.openSheet();
      await ui.tapInSheet('Custom');
      expect(
        find.text(
          'Not available for this billing period: 7, 14 and 30 days before.',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('14 days'),
        ),
        findsNothing,
      );
    });

    testWidgets('an imported legacy choice is explained and kept', (
      tester,
    ) async {
      final ui = await _pump(tester);
      await ui.open(_legacy.id);
      expect(find.text('7 days before'), findsOneWidget);
      await ui.openSheet();
      expect(find.text(SubscriptionReminderCopy.legacyNote), findsOneWidget);
      await ui.tapInSheet('Done');
      expect(
        ui.records.containsKey(uid(3)),
        isFalse,
        reason: 'nothing written',
      );
    });

    testWidgets('a failed write keeps the choice and says so', (tester) async {
      final ui = await _pump(
        tester,
        overrides: [
          subscriptionRemindersProvider.overrideWith(_FailingReminders.new),
        ],
      );
      await ui.open(_netflix.id);
      await ui.openSheet();
      await ui.tapInSheet('Off');
      expect(find.text(SubscriptionReminderCopy.saveFailed), findsOneWidget);
      expect(ui.records, isEmpty);
    });

    testWidgets('with reminders off, the row and sheet say so', (tester) async {
      final ui = await _pump(tester);
      await ui.container
          .read(notificationSettingsProvider.notifier)
          .update((p) => p.copyWith(enabled: false));
      await tester.pumpAndSettle();
      await ui.open(_netflix.id);
      expect(find.text(SubscriptionReminderCopy.globalOff), findsOneWidget);
      await ui.openSheet();
      expect(find.text(SubscriptionReminderCopy.globalOff), findsWidgets);
      await ui.tapInSheet('Reminder settings');
      expect(
        ui.container
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .uri
            .path,
        AppRoutes.notifications,
      );
    });

    testWidgets('blocked notifications are named on the row', (tester) async {
      final os = FakeNotificationGateway(now: () => fixedNow)
        ..permissionValue = NotificationPermission.denied;
      final ui = await _pump(
        tester,
        overrides: [notificationGatewayProvider.overrideWithValue(os)],
      );
      await ui.open(_netflix.id);
      expect(find.text(ReminderSettingsCopy.blockedSummary), findsOneWidget);
      expect(os.requestPermissionCalls, 0, reason: 'never prompts');
    });

    testWidgets('sample subscriptions get no reminder controls', (
      tester,
    ) async {
      final ui = await _pump(tester, seed: const [], mode: DataMode.sample);
      final sample = ui.container.read(subscriptionsProvider).first;
      await ui.open(sample.id);
      expect(find.text('None for sample data'), findsOneWidget);
      await ui.openSheet();
      expect(find.text(SubscriptionReminderCopy.sampleNote), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Custom'),
        ),
        findsNothing,
      );
      expect(ui.records, isEmpty);
    });

    testWidgets('the row is one button with a full label', (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester);
      await ui.open(_weekly.id);
      expect(
        find.bySemanticsLabel(
          'Reminders. 1 day before. Kept from your earlier reminder choice',
        ),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('form', () {
    testWidgets('a new subscription starts on Default and stores it', (
      tester,
    ) async {
      final ui = await _pump(tester, seed: const []);
      ui.container
          .read(appRouterProvider)
          .push(AppRoutes.addCustomSubscription);
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Reminders, Default: 1 and 3 days before'),
        findsOneWidget,
      );
      await enterField(tester, 'Name', 'Local Gym');
      await enterField(tester, 'Amount', '25');
      await tapVisible(
        tester,
        find.bySemanticsLabel(RegExp('^Next renewal date')),
      );
      await pickDay(tester, 1);
      await tapVisible(tester, find.text('Add subscription'));
      final id = ui.container.read(subscriptionsProvider).single.id;
      expect(ui.records[id], ReminderOverride.inherit(id));
      expect(find.text('1 and 3 days before'), findsOneWidget);
      expect(
        find.text('Default: follows your reminder settings'),
        findsOneWidget,
      );
    });

    testWidgets('editing keeps an imported choice unless it is changed', (
      tester,
    ) async {
      final ui = await _pump(tester);
      ui.container
          .read(appRouterProvider)
          .push(AppRoutes.editSubscription(_legacy.id));
      await tester.pumpAndSettle();
      final kept = find.bySemanticsLabel(
        'Reminders, Custom: 7 days before. Kept from your earlier reminder '
        'choice',
      );
      await scrollTo(tester, kept);
      expect(kept, findsOneWidget);
      await enterField(tester, 'Notes', 'Family plan');
      await tapVisible(tester, find.text('Save changes'));
      expect(ui.records.containsKey(uid(3)), isFalse);
      // Let the save's snackbar expire: it would cover the next form's
      // button.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      ui.container
          .read(appRouterProvider)
          .push(AppRoutes.editSubscription(_legacy.id));
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.bySemanticsLabel(RegExp('^Reminders, Custom')),
      );
      await ui.tapInSheet('Off');
      await ui.tapInSheet('Done');
      expect(find.bySemanticsLabel('Reminders, Off'), findsOneWidget);
      await tapVisible(tester, find.text('Save changes'));
      expect(ui.records[uid(3)], ReminderOverride.off(uid(3)));
    });
  });

  testWidgets('reminder settings explain subscriptions on an earlier '
      'choice', (tester) async {
    final ui = await _pump(tester);
    ui.container.read(appRouterProvider).go(AppRoutes.notifications);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(find.text(ReminderSettingsCopy.legacyNote(3)), findsOneWidget);
    await ui.container
        .read(subscriptionRemindersProvider.notifier)
        .set(ReminderOverride.inherit(uid(1)));
    await tester.pumpAndSettle();
    expect(find.text(ReminderSettingsCopy.legacyNote(2)), findsOneWidget);
  });
}
