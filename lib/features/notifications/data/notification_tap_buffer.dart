import 'dart:async';
import 'dart:collection';

import 'notification_gateway.dart';

/// Hands notification taps from the plugin to the app without losing the
/// ones that arrive before anything listens (between plugin initialization
/// and the N5 router subscribing).
///
/// - **Bounded:** while nobody listens, at most [capacity] taps are kept;
///   the oldest are dropped first.
/// - **Memory only:** taps hold the strictly decoded payload (no title,
///   body or raw payload) and are never persisted.
/// - **No duplicates:** a validated tap identical to one already delivered
///   or buffered (same notification id and payload) is dropped; the most
///   recent [capacity] deliveries are remembered. Malformed taps carry
///   nothing to navigate to (they only ever open Home), so they aren't
///   compared.
/// - **Identity-aware:** [clear] discards everything buffered (called on
///   every identity change), so a tap from a previous session is never
///   handed to the next identity.
///
/// Nothing here navigates: routing, including the identity and destination
/// validation, is N5's job (specification section 12.3).
class NotificationTapBuffer {
  NotificationTapBuffer({this.capacity = 8}) : assert(capacity > 0);

  final int capacity;

  final ListQueue<NotificationTap> _buffered = ListQueue();
  final ListQueue<NotificationTap> _recent = ListQueue();

  late final StreamController<NotificationTap> _controller =
      StreamController<NotificationTap>.broadcast(onListen: _flush);

  Stream<NotificationTap> get stream => _controller.stream;

  /// Buffered taps not yet delivered (tests).
  int get bufferedCount => _buffered.length;

  /// Delivers [tap], or buffers it while nobody listens. Duplicates are
  /// dropped.
  void add(NotificationTap tap) {
    if (_controller.isClosed) return;
    if (!tap.isMalformed &&
        (_recent.contains(tap) || _buffered.contains(tap))) {
      return;
    }
    if (_controller.hasListener) {
      _deliver(tap);
    } else {
      _buffered.addLast(tap);
      while (_buffered.length > capacity) {
        _buffered.removeFirst();
      }
    }
  }

  /// Records [tap] as delivered by another path (the launch tap), so the
  /// same response arriving again is dropped.
  void markDelivered(NotificationTap tap) {
    if (tap.isMalformed) return;
    _buffered.remove(tap);
    _remember(tap);
  }

  /// Discards every buffered tap (identity change).
  void clear() => _buffered.clear();

  void _flush() {
    while (_buffered.isNotEmpty && _controller.hasListener) {
      _deliver(_buffered.removeFirst());
    }
  }

  void _deliver(NotificationTap tap) {
    _remember(tap);
    _controller.add(tap);
  }

  void _remember(NotificationTap tap) {
    _recent.addLast(tap);
    while (_recent.length > capacity) {
      _recent.removeFirst();
    }
  }

  Future<void> close() {
    _buffered.clear();
    return _controller.close();
  }
}
