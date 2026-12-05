import 'package:billfern/features/notifications/application/notification_tap_resolver.dart';
import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

ReminderPayload _payload({
  String scope = scope,
  String? sub,
  ReminderKind kind = ReminderKind.renewal,
  int offset = 3,
}) => ReminderPayload(
  scope: scope,
  subscriptionId:
      sub ??
      (kind == ReminderKind.replenish
          ? ReminderPayload.noSubscription
          : uid(1)),
  kind: kind,
  date: DateTime(2026, 12, 10),
  offset: kind == ReminderKind.replenish ? 0 : offset,
  fingerprintVersion: 1,
  fingerprint: '0123456789abcdef',
);

NotificationTap _tap(ReminderPayload? payload) =>
    NotificationTap(notificationId: 7, payload: payload, launchedApp: false);

/// Specification section 12.3: every row of the tap table.
void main() {
  final looked = <String>[];

  NotificationTapDestination resolve(
    NotificationTap tap, {
    bool onboarded = true,
    String? active = scope,
    bool sample = false,
    Set<String> existing = const {},
  }) => NotificationTapResolver.resolve(
    tap: tap,
    onboardingComplete: onboarded,
    activeScope: active,
    sampleMode: sample,
    subscriptionExists: (id) {
      looked.add(id);
      return existing.contains(id);
    },
  );

  setUp(looked.clear);

  test('a current subscription of the active identity opens its details', () {
    final result = resolve(_tap(_payload()), existing: {uid(1)});
    expect(result.target, NotificationTapTarget.subscriptionDetails);
    expect(result.subscriptionId, uid(1));
    expect(result.message, isNull);
  });

  test('the annual extra reminder opens its subscription too', () {
    final result = resolve(
      _tap(_payload(kind: ReminderKind.annualExtra, offset: 30)),
      existing: {uid(1)},
    );
    expect(result.target, NotificationTapTarget.subscriptionDetails);
  });

  test('incomplete onboarding discards the tap', () {
    expect(
      resolve(_tap(_payload()), onboarded: false, existing: {uid(1)}),
      NotificationTapDestination.ignore,
    );
    expect(looked, isEmpty);
  });

  test('a malformed payload opens Home and looks nothing up', () {
    final result = resolve(_tap(null), existing: {uid(1)});
    expect(result.target, NotificationTapTarget.home);
    expect(result.message, isNull);
    expect(looked, isEmpty);
  });

  test('another identity or a stale scope opens Home with a notice', () {
    for (final active in [otherScope, null]) {
      final result = resolve(
        _tap(_payload()),
        active: active,
        existing: {uid(1)},
      );
      expect(result.target, NotificationTapTarget.home);
      expect(result.message, NotificationTapResolver.otherAccount);
      expect(result.subscriptionId, isNull);
    }
    expect(looked, isEmpty, reason: 'nothing about that identity is read');
  });

  test('the replenishment notice opens reminder settings', () {
    final result = resolve(_tap(_payload(kind: ReminderKind.replenish)));
    expect(result.target, NotificationTapTarget.reminderSettings);
    expect(looked, isEmpty, reason: 'the sentinel is never looked up');
  });

  test('the replenishment notice of another identity opens Home', () {
    final result = resolve(
      _tap(_payload(kind: ReminderKind.replenish, scope: otherScope)),
    );
    expect(result.target, NotificationTapTarget.home);
    expect(result.message, NotificationTapResolver.otherAccount);
  });

  test('sample mode opens Subscriptions and never searches', () {
    final result = resolve(_tap(_payload()), sample: true, existing: {uid(1)});
    expect(result.target, NotificationTapTarget.subscriptions);
    expect(result.message, NotificationTapResolver.sampleModeMessage);
    expect(looked, isEmpty);
  });

  test('a deleted or ended subscription opens Subscriptions', () {
    final result = resolve(_tap(_payload()));
    expect(result.target, NotificationTapTarget.subscriptions);
    expect(result.message, NotificationTapResolver.notFound);
    expect(result.subscriptionId, isNull);
    expect(looked, [uid(1)]);
  });

  test('the description never contains the subscription id', () {
    final result = resolve(_tap(_payload()), existing: {uid(1)});
    expect(result.toString(), isNot(contains(uid(1))));
  });
}
