import 'package:flutter/foundation.dart';

import '../data/notification_gateway.dart';
import '../domain/planned_reminder.dart';

/// Where a notification tap leads (specification section 12.3).
enum NotificationTapTarget {
  /// Nothing: onboarding isn't finished, so the payload is discarded.
  ignore,

  /// The dashboard (malformed payloads, other identities).
  home,

  /// Renewal-reminder settings (the replenishment notice).
  reminderSettings,

  /// The Subscriptions list (sample mode, deleted subscriptions).
  subscriptions,

  /// The subscription's details.
  subscriptionDetails,
}

/// A validated destination: never built from unvalidated data.
@immutable
class NotificationTapDestination {
  const NotificationTapDestination(
    this.target, {
    this.subscriptionId,
    this.message,
  });

  static const NotificationTapDestination ignore = NotificationTapDestination(
    NotificationTapTarget.ignore,
  );

  final NotificationTapTarget target;

  /// Only for [NotificationTapTarget.subscriptionDetails]: an id found in
  /// the active identity's own current subscriptions.
  final String? subscriptionId;

  /// A short explanation shown after navigating, or `null`.
  final String? message;

  @override
  bool operator ==(Object other) =>
      other is NotificationTapDestination &&
      other.target == target &&
      other.subscriptionId == subscriptionId &&
      other.message == message;

  @override
  int get hashCode => Object.hash(target, subscriptionId, message);

  // Never prints the subscription id.
  @override
  String toString() => 'NotificationTapDestination(${target.name})';
}

/// The final identity and destination check of every tap (section 12.3,
/// N5). Pure: the caller supplies the active identity's state.
abstract final class NotificationTapResolver {
  static const String otherAccount =
      'This reminder was for a different account.';
  static const String sampleModeMessage =
      'This reminder is for your own subscriptions. Exit sample data to see '
      'it.';
  static const String notFound = 'This subscription is no longer in your list.';

  /// - onboarding incomplete → ignored (the payload is discarded)
  /// - malformed → Home
  /// - another scope (a previous or different identity, or an erased one),
  ///   or no scope yet → Home with [otherAccount]; nothing about that
  ///   identity is looked up
  /// - the replenishment notice → reminder settings (its sentinel `sub` is
  ///   never looked up)
  /// - sample mode → Subscriptions with [sampleModeMessage]; sample data
  ///   is never searched
  /// - a current subscription of the active identity → its details
  /// - otherwise (deleted or ended) → Subscriptions with [notFound]
  ///
  /// [subscriptionExists] is only called for a payload of the active
  /// identity, outside sample mode.
  static NotificationTapDestination resolve({
    required NotificationTap tap,
    required bool onboardingComplete,
    required String? activeScope,
    required bool sampleMode,
    required bool Function(String id) subscriptionExists,
  }) {
    if (!onboardingComplete) return NotificationTapDestination.ignore;
    final payload = tap.payload;
    if (payload == null) {
      return const NotificationTapDestination(NotificationTapTarget.home);
    }
    if (activeScope == null || payload.scope != activeScope) {
      return const NotificationTapDestination(
        NotificationTapTarget.home,
        message: otherAccount,
      );
    }
    if (payload.kind == ReminderKind.replenish) {
      return const NotificationTapDestination(
        NotificationTapTarget.reminderSettings,
      );
    }
    if (sampleMode) {
      return const NotificationTapDestination(
        NotificationTapTarget.subscriptions,
        message: sampleModeMessage,
      );
    }
    final id = payload.subscriptionId;
    if (!subscriptionExists(id)) {
      return const NotificationTapDestination(
        NotificationTapTarget.subscriptions,
        message: notFound,
      );
    }
    return NotificationTapDestination(
      NotificationTapTarget.subscriptionDetails,
      subscriptionId: id,
    );
  }
}
