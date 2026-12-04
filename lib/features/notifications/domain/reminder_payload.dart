import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'notification_preferences.dart';
import 'planned_reminder.dart';

/// The JSON payload of a reminder notification, schema 1 (specification
/// section 12.1):
///
/// ```json
/// {"app":"billfern","v":1,"scope":"<32 hex>","sub":"<subscription id>",
///  "kind":"renewal","date":"2026-12-31","offset":3,"fpv":1,"fp":"<16 hex>"}
/// ```
///
/// It holds no name, price, currency, email, user id or token. [decode]
/// validates strictly (section 12.2): anything else is malformed.
///
/// The replenishment notice has no subscription: its `sub` is the sentinel
/// [noSubscription] (`"-"`), its `offset` is 0 and its `date` is the local
/// date it fires. The sentinel is never a subscription id: it is rejected
/// for every other kind, and its tap destination is a non-subscription
/// route (notification settings, N5).
@immutable
class ReminderPayload {
  const ReminderPayload({
    required this.scope,
    required this.subscriptionId,
    required this.kind,
    required this.date,
    required this.offset,
    required this.fingerprintVersion,
    required this.fingerprint,
  });

  static const String app = 'billfern';
  static const int version = 1;
  static const Set<int> knownFingerprintVersions = {1};
  static const int maxBytes = 512;
  static const int maxSubscriptionIdLength = 64;

  /// `sub` of the replenishment notice. Not a subscription id.
  static const String noSubscription = '-';

  static const List<String> keys = [
    'app',
    'v',
    'scope',
    'sub',
    'kind',
    'date',
    'offset',
    'fpv',
    'fp',
  ];

  static final RegExp _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final RegExp _legacyId = RegExp(r'^sub_[0-9a-z]+_[0-9a-z]+$');
  static final RegExp _fingerprint = RegExp(r'^[0-9a-f]{16}$');
  static final RegExp _date = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// The identity's [ReminderScope].
  final String scope;

  /// The subscription id, or [noSubscription] for the replenishment notice.
  final String subscriptionId;

  final ReminderKind kind;

  /// The renewal date (the fire date for the replenishment notice).
  final DateTime date;

  final int offset;
  final int fingerprintVersion;
  final String fingerprint;

  /// Whether [id] can appear in a payload: a lower-case UUID v4 (current
  /// ids) or a legacy `sub_<time>_<noise>` id, at most 64 characters. The
  /// sentinel [noSubscription] is not.
  static bool isSubscriptionId(String id) =>
      id.length <= maxSubscriptionIdLength &&
      (_uuidV4.hasMatch(id) || _legacyId.hasMatch(id));

  /// The reminder key this payload belongs to (section 5.4).
  String get key => kind == ReminderKind.replenish
      ? ReminderKeys.replenish(scope)
      : ReminderKeys.reminder(subscriptionId, kind, date, offset);

  /// Compact JSON with the keys in schema order.
  String encode() => jsonEncode({
    'app': app,
    'v': version,
    'scope': scope,
    'sub': subscriptionId,
    'kind': kind.name,
    'date': ReminderKeys.dateKey(date),
    'offset': offset,
    'fpv': fingerprintVersion,
    'fp': fingerprint,
  });

  /// Parses [raw], or returns `null` when it is malformed in any way. Never
  /// throws and never logs the contents.
  static ReminderPayload? decode(String? raw) {
    if (raw == null || utf8.encode(raw).length > maxBytes) return null;
    final json = _tryJson(raw);
    if (json is! Map<String, dynamic>) return null;
    if (json.length != keys.length || !keys.every(json.containsKey)) {
      return null;
    }
    final appTag = json['app'];
    final v = json['v'];
    final scope = json['scope'];
    final sub = json['sub'];
    final kindName = json['kind'];
    final dateText = json['date'];
    final offset = json['offset'];
    final fpv = json['fpv'];
    final fp = json['fp'];
    if (appTag != app || v is! int || v != version) return null;
    if (fpv is! int || !knownFingerprintVersions.contains(fpv)) return null;
    if (fp is! String || !_fingerprint.hasMatch(fp)) return null;
    if (scope is! String || !ReminderScope.isValid(scope)) return null;
    if (sub is! String || offset is! int || dateText is! String) return null;
    final kind = ReminderKind.values
        .where((value) => value.name == kindName)
        .firstOrNull;
    if (kind == null) return null;
    final date = _parseDate(dateText);
    if (date == null) return null;
    final consistent = switch (kind) {
      ReminderKind.replenish => sub == noSubscription && offset == 0,
      ReminderKind.renewal =>
        isSubscriptionId(sub) && ReminderOffsets.all.contains(offset),
      ReminderKind.annualExtra =>
        isSubscriptionId(sub) && offset == ReminderOffsets.annualExtra,
    };
    if (!consistent) return null;
    return ReminderPayload(
      scope: scope,
      subscriptionId: sub,
      kind: kind,
      date: date,
      offset: offset,
      fingerprintVersion: fpv,
      fingerprint: fp,
    );
  }

  static Object? _tryJson(String raw) {
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }

  static DateTime? _parseDate(String value) {
    final match = _date.firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderPayload &&
      other.scope == scope &&
      other.subscriptionId == subscriptionId &&
      other.kind == kind &&
      other.date == date &&
      other.offset == offset &&
      other.fingerprintVersion == fingerprintVersion &&
      other.fingerprint == fingerprint;

  @override
  int get hashCode => Object.hash(
    scope,
    subscriptionId,
    kind,
    date,
    offset,
    fingerprintVersion,
    fingerprint,
  );

  @override
  String toString() => 'ReminderPayload(${kind.name})';
}
