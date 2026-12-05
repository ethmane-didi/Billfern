import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/reminder_scheduling_providers.dart';

/// Keeps renewal-reminder scheduling alive for the whole app and
/// reconciles when the app returns to the foreground (permission, time
/// zone and the 60-day window are re-read). One listener for the app's
/// lifetime, so repeated lifecycle events never add listeners or timers.
/// Does nothing on platforms without local notifications.
class ReminderLifecycleObserver extends ConsumerStatefulWidget {
  const ReminderLifecycleObserver({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ReminderLifecycleObserver> createState() =>
      _ReminderLifecycleObserverState();
}

class _ReminderLifecycleObserverState
    extends ConsumerState<ReminderLifecycleObserver> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onResume: () => ref.read(reminderSchedulingProvider.notifier).onResume(),
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watching keeps the controller (start-up reconcile, data triggers and
    // the midnight timer) alive.
    ref.watch(reminderSchedulingProvider);
    return widget.child;
  }
}
