import 'package:billfern/features/notifications/data/notification_gateway.dart';
import 'package:billfern/features/notifications/data/notification_tap_buffer.dart';
import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

/// Taps that arrive before anything listens are handed over, bounded, once,
/// and never across an identity change.
void main() {
  NotificationTap tap(int id, {bool malformed = false}) =>
      NotificationTap.fromRaw(
        notificationId: id,
        rawPayload: malformed
            ? 'garbage'
            : ReminderPayload(
                scope: scope,
                subscriptionId: uid(id),
                kind: ReminderKind.renewal,
                date: DateTime(2026, 12, 10),
                offset: 1,
                fingerprintVersion: 1,
                fingerprint: '0123456789abcdef',
              ).encode(),
        launchedApp: false,
      );

  Future<List<NotificationTap>> collect(NotificationTapBuffer buffer) async {
    final received = <NotificationTap>[];
    final subscription = buffer.stream.listen(received.add);
    await pumpEventQueue();
    await subscription.cancel();
    return received;
  }

  test(
    'taps before the first listener are delivered to it, in order',
    () async {
      final buffer = NotificationTapBuffer();
      buffer
        ..add(tap(1))
        ..add(tap(2));
      expect(buffer.bufferedCount, 2);
      expect(await collect(buffer), [tap(1), tap(2)]);
      expect(buffer.bufferedCount, 0);
      // Delivered once: a later listener doesn't receive them again.
      expect(await collect(buffer), isEmpty);
    },
  );

  test('bounded: the oldest taps are dropped first', () async {
    final buffer = NotificationTapBuffer(capacity: 3);
    for (var id = 1; id <= 5; id++) {
      buffer.add(tap(id));
    }
    expect(buffer.bufferedCount, 3);
    expect(await collect(buffer), [tap(3), tap(4), tap(5)]);
  });

  test('duplicate responses are delivered once', () async {
    final buffer = NotificationTapBuffer();
    buffer
      ..add(tap(1))
      ..add(tap(1));
    expect(await collect(buffer), [tap(1)]);
    // Already delivered: the same response again is dropped.
    buffer.add(tap(1));
    expect(buffer.bufferedCount, 0);
    final received = <NotificationTap>[];
    final subscription = buffer.stream.listen(received.add);
    buffer
      ..add(tap(1))
      ..add(tap(2));
    await pumpEventQueue();
    await subscription.cancel();
    expect(received, [tap(2)]);
  });

  test('the launch tap is not delivered again as a warm tap', () async {
    final buffer = NotificationTapBuffer();
    buffer
      ..add(tap(1))
      ..markDelivered(tap(1));
    expect(buffer.bufferedCount, 0);
    buffer.add(tap(1));
    expect(await collect(buffer), isEmpty);
  });

  test('malformed taps are never deduplicated (they only open Home)', () async {
    final buffer = NotificationTapBuffer();
    buffer
      ..add(tap(1, malformed: true))
      ..add(tap(1, malformed: true));
    final received = await collect(buffer);
    expect(received, hasLength(2));
    expect(received.every((t) => t.isMalformed), isTrue);
  });

  test('an identity change discards buffered taps', () async {
    final buffer = NotificationTapBuffer();
    buffer
      ..add(tap(1))
      ..clear();
    expect(await collect(buffer), isEmpty);
  });

  test('only decoded payloads are held, never text', () {
    final buffer = NotificationTapBuffer()..add(tap(1));
    expect(buffer.bufferedCount, 1);
    expect(tap(1).toString(), isNot(contains(scope)));
  });

  test('closing drops everything and ignores later taps', () async {
    final buffer = NotificationTapBuffer()..add(tap(1));
    await buffer.close();
    buffer.add(tap(2));
    expect(buffer.bufferedCount, 0);
  });
}
