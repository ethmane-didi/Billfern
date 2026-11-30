import 'dart:convert';

import '../../../core/money/exchange_rates.dart';
import '../../../shared/models/subscription.dart';
import 'insight.dart';

/// Stable insight identifiers and evidence fingerprints.
///
/// - **id** = `<kind>:<sorted subscription ids>[:<scope>]`. It stays the same
///   while the insight is about the same thing (the same renewal date, the
///   same price change), so dismissals survive unrelated edits.
/// - **fingerprint** = FNV-1a 64-bit hash of the evidence that drives the
///   insight. Any relevant change (price, cycle, status, members, display
///   currency, exchange-rate state) changes it, which brings a dismissed
///   insight back.
abstract final class InsightIdentity {
  /// FNV-1a 64-bit offset basis (0xcbf29ce484222325) as a signed integer.
  static const int _fnvOffset = -3750763034362895579;
  static const int _fnvPrime = 0x100000001b3;
  static const String _separator = '\u001f';

  /// The stable id of an insight.
  static String id(
    InsightKind kind,
    Iterable<String> subscriptionIds, [
    String? scope,
  ]) {
    final ids = subscriptionIds.toSet().toList()..sort();
    final base = '${kind.name}:${ids.join(',')}';
    return scope == null ? base : '$base:$scope';
  }

  /// Calendar date as `YYYY-MM-DD`.
  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Hash of [parts], as 16 lower-case hex digits.
  static String fingerprint(Iterable<String> parts) =>
      fnv1a64(parts.join(_separator));

  /// FNV-1a 64-bit hash of the UTF-8 bytes of [input], as 16 hex digits.
  /// Dart's 64-bit integers wrap on overflow, which is the arithmetic FNV
  /// needs.
  static String fnv1a64(String input) {
    var hash = _fnvOffset;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash *= _fnvPrime;
    }
    final high = (hash >> 32) & 0xFFFFFFFF;
    final low = hash & 0xFFFFFFFF;
    return high.toRadixString(16).padLeft(8, '0') +
        low.toRadixString(16).padLeft(8, '0');
  }

  /// Canonical description of the parts of [subscription] that matter to
  /// insights. Names and notes are deliberately excluded: renaming never
  /// changes the evidence.
  static String subscriptionKey(Subscription subscription) => [
    subscription.id,
    subscription.priceMinor,
    subscription.currencyCode,
    '${subscription.billingCycle.count}${subscription.billingCycle.unit.name}',
    subscription.status.name,
    _date(subscription.pausedOn),
    _date(subscription.endedOn),
    _date(subscription.billingAnchor ?? subscription.startedOn),
    for (final revision in subscription.priceHistory)
      '${dateKey(revision.until)}/${revision.priceMinor}'
          '${revision.currencyCode}/${revision.billingCycle.count}'
          '${revision.billingCycle.unit.name}',
  ].join('|');

  /// Identity of the exchange-rate state, so converted evidence is
  /// re-fingerprinted when rates change or go stale.
  static String rateStateKey(ExchangeRateState state) => switch (state) {
    RatesAvailable(:final rates, :final isStale) =>
      '${isStale ? 'stale' : 'available'}:'
          '${rates.asOf.toUtc().toIso8601String()}',
    RatesUnavailable() => 'unavailable',
  };

  static String _date(DateTime? date) => date == null ? '-' : dateKey(date);
}
