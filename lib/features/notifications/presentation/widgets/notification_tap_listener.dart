import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../onboarding/presentation/providers/onboarding_providers.dart';
import '../../application/notification_tap_resolver.dart';
import '../../data/notification_gateway.dart';
import '../../domain/reminder_payload.dart';
import '../providers/notification_providers.dart';
import '../providers/notification_settings_providers.dart';
import '../providers/reminder_scheduling_providers.dart';

/// Routes notification taps (specification section 12.3, N5).
///
/// - **Warm** taps arrive on `NotificationGateway.taps` (the bounded,
///   de-duplicated, identity-cleared buffer); the **cold-start** tap is
///   taken once after the first frame, when the router, the restored
///   identity's store and onboarding state are available.
/// - Taps are handled one at a time, each only after every queued
///   scheduler operation has finished, including an identity change in
///   progress; the destination is then validated against the identity
///   that is active at that moment ([NotificationTapResolver]).
/// - The same validated tap is never handled twice (the last
///   [rememberedTaps] are kept), so a launch tap reported again on the
///   stream doesn't navigate again.
/// - Nothing is persisted or logged; payloads stay in memory.
///
/// Does nothing on platforms without local notifications.
class NotificationTapListener extends ConsumerStatefulWidget {
  const NotificationTapListener({super.key, required this.child});

  static const int rememberedTaps = 8;

  final Widget child;

  @override
  ConsumerState<NotificationTapListener> createState() =>
      _NotificationTapListenerState();
}

class _NotificationTapListenerState
    extends ConsumerState<NotificationTapListener> {
  StreamSubscription<NotificationTap>? _taps;
  Future<void> _chain = Future.value();

  /// Validated taps already handled, by notification id and payload (a
  /// launch tap reported again as a warm tap is the same response).
  final ListQueue<(int?, ReminderPayload)> _handled = ListQueue();

  @override
  void initState() {
    super.initState();
    final gateway = ref.read(notificationGatewayProvider);
    if (!gateway.isSupported) return;
    _taps = gateway.taps.listen(_enqueue);
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeLaunchTap());
  }

  Future<void> _takeLaunchTap() async {
    if (!mounted) return;
    final tap = await ref.read(notificationSchedulerProvider).takeLaunchTap();
    if (tap != null && mounted) _enqueue(tap);
  }

  void _enqueue(NotificationTap tap) {
    _chain = _chain.then((_) => _handle(tap)).catchError((Object _) {});
  }

  Future<void> _handle(NotificationTap tap) async {
    final payload = tap.payload;
    if (payload != null) {
      final key = (tap.notificationId, payload);
      if (_handled.contains(key)) return;
      _handled.addLast(key);
      while (_handled.length > NotificationTapListener.rememberedTaps) {
        _handled.removeFirst();
      }
    }
    // Behind any identity change (and other queued work) in progress.
    await ref.read(notificationSchedulerProvider).idle();
    if (!mounted) return;
    // The active identity's scope, read from its own store (the reconcile
    // may have just created it). Without a store (tests, desktop) the
    // session-only settings are the identity.
    final store = ref.read(activeLocalStoreProvider);
    final scope = store == null
        ? ref.read(notificationSettingsProvider).scopeId
        : store.notificationSettings.settings.preferences.scopeId;
    final destination = NotificationTapResolver.resolve(
      tap: tap,
      onboardingComplete: ref.read(onboardingCompletedProvider),
      activeScope: scope,
      sampleMode: ref.read(dataModeProvider) == DataMode.sample,
      subscriptionExists: (id) => ref
          .read(personalSubscriptionRepositoryProvider)
          .fetchAll()
          .any((sub) => sub.id == id),
    );
    final location = switch (destination.target) {
      NotificationTapTarget.ignore => null,
      NotificationTapTarget.home => AppDestination.home.path,
      NotificationTapTarget.reminderSettings => AppRoutes.notifications,
      NotificationTapTarget.subscriptions => AppDestination.subscriptions.path,
      NotificationTapTarget.subscriptionDetails =>
        AppRoutes.subscriptionDetails(destination.subscriptionId!),
    };
    if (location == null) return;
    ref.read(appRouterProvider).go(location);
    final message = destination.message;
    if (message == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  void dispose() {
    unawaited(_taps?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
