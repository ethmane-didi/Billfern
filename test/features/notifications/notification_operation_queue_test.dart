import 'dart:async';

import 'package:billfern/features/notifications/application/notification_operation_queue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Specification section 8.1: one FIFO queue and identity generations.
void main() {
  test('runs operations one at a time, in order', () async {
    final queue = NotificationOperationQueue();
    final events = <String>[];
    var running = 0;
    var maxRunning = 0;
    Future<int> op(String name, int value) => queue.run(() async {
      running++;
      if (running > maxRunning) maxRunning = running;
      events.add('start $name');
      await Future<void>.delayed(Duration.zero);
      events.add('end $name');
      running--;
      return value;
    });
    final results = await Future.wait([op('a', 1), op('b', 2), op('c', 3)]);
    expect(results, [1, 2, 3]);
    expect(maxRunning, 1);
    expect(events, [
      'start a',
      'end a',
      'start b',
      'end b',
      'start c',
      'end c',
    ]);
    expect(queue.isBusy, isFalse);
  });

  test('a failing operation never blocks the next one', () async {
    final queue = NotificationOperationQueue();
    final failing = queue.run<void>(() async => throw StateError('x'));
    final next = queue.run(() async => 'ok');
    await expectLater(failing, throwsStateError);
    expect(await next, 'ok');
  });

  test('advancing the generation invalidates earlier work at once', () async {
    final queue = NotificationOperationQueue();
    final created = queue.generation;
    expect(queue.isCurrent(created), isTrue);
    final gate = Completer<void>();
    final checks = <bool>[];
    final work = queue.run(() async {
      checks.add(queue.isCurrent(created));
      await gate.future;
      checks.add(queue.isCurrent(created));
    });
    await pumpEventQueue();
    expect(queue.isBusy, isTrue);
    expect(queue.advance(), created + 1);
    gate.complete();
    await work;
    expect(checks, [true, false]);
    expect(queue.isCurrent(queue.generation), isTrue);
  });
}
