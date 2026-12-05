import 'dart:async';

/// One FIFO queue for every notification mutation and permission request,
/// plus the identity generation (specification section 8.1).
///
/// - Operations run one at a time, in the order they were enqueued; a
///   failing operation never blocks the ones after it.
/// - The **generation** is an integer advanced synchronously whenever the
///   active identity changes. Work records the generation it was created
///   for and checks [isCurrent] before each platform call, so an operation
///   that outlives an identity change stops at its next check.
class NotificationOperationQueue {
  Future<void> _tail = Future<void>.value();
  int _generation = 0;
  int _running = 0;

  /// The current identity generation.
  int get generation => _generation;

  /// Whether an operation is executing (tests).
  bool get isBusy => _running > 0;

  /// Invalidates every operation created before this call. Synchronous, so
  /// in-flight work stops at its next [isCurrent] check.
  int advance() => ++_generation;

  bool isCurrent(int generation) => generation == _generation;

  /// Runs [operation] after every earlier one has finished.
  Future<T> run<T>(Future<T> Function() operation) {
    final result = Completer<T>();
    _tail = _tail.then((_) async {
      _running++;
      try {
        result.complete(await operation());
      } on Object catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      } finally {
        _running--;
      }
    });
    return result.future;
  }
}
