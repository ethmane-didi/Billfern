import 'dart:convert';

import 'package:billfern/features/notifications/domain/planned_reminder.dart';
import 'package:billfern/features/notifications/domain/reminder_payload.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

/// Specification section 12: the versioned payload and its strict
/// validation, including the replenishment sentinel.
void main() {
  const fp = '0123456789abcdef';

  ReminderPayload renewal({
    String? sub,
    ReminderKind kind = ReminderKind.renewal,
    int offset = 3,
  }) => ReminderPayload(
    scope: scope,
    subscriptionId: sub ?? uid(7),
    kind: kind,
    date: DateTime(2026, 12, 31),
    offset: offset,
    fingerprintVersion: 1,
    fingerprint: fp,
  );

  final replenish = ReminderPayload(
    scope: scope,
    subscriptionId: ReminderPayload.noSubscription,
    kind: ReminderKind.replenish,
    date: DateTime(2027, 1, 23),
    offset: 0,
    fingerprintVersion: 1,
    fingerprint: fp,
  );

  Map<String, dynamic> json(ReminderPayload p) =>
      jsonDecode(p.encode()) as Map<String, dynamic>;

  String raw(Map<String, dynamic> map) => jsonEncode(map);

  test('encodes exactly the schema keys, in order', () {
    expect(
      renewal().encode(),
      '{"app":"billfern","v":1,"scope":"$scope","sub":"${uid(7)}",'
      '"kind":"renewal","date":"2026-12-31","offset":3,"fpv":1,"fp":"$fp"}',
    );
    expect(json(renewal()).keys, ReminderPayload.keys);
  });

  test('round trips every kind', () {
    for (final payload in [
      renewal(),
      renewal(offset: 0),
      renewal(kind: ReminderKind.annualExtra, offset: 30),
      renewal(sub: 'sub_m3x9k2_0a1b2c3'),
      replenish,
    ]) {
      expect(ReminderPayload.decode(payload.encode()), payload);
    }
  });

  test('keys identify the reminder', () {
    expect(renewal().key, '${uid(7)}|renewal|2026-12-31|3');
    expect(replenish.key, 'replenish|$scope');
  });

  test('carries no financial or account information', () {
    final keys = json(renewal()).keys.toSet();
    for (final banned in [
      'name',
      'price',
      'amount',
      'currency',
      'email',
      'user',
      'userId',
      'token',
    ]) {
      expect(keys, isNot(contains(banned)));
    }
  });

  group('rejects malformed payloads', () {
    final good = json(renewal());

    void rejects(Object? input, String reason) => expect(
      ReminderPayload.decode(
        input is String ? input : raw(input! as Map<String, dynamic>),
      ),
      isNull,
      reason: reason,
    );

    test('structure', () {
      expect(ReminderPayload.decode(null), isNull);
      for (final text in ['', 'garbage', '[]', 'null', '1', '"x"']) {
        rejects(text, text);
      }
      rejects({...good, 'extra': 1}, 'extra key');
      rejects({...good}..remove('fp'), 'missing key');
      rejects({...good}..remove('sub'), 'missing sub');
    });

    test('oversize, even when otherwise valid', () {
      final padded =
          '${renewal().encode().substring(0, 1)}'
          '${' ' * 600}${renewal().encode().substring(1)}';
      expect(jsonDecode(padded), isA<Map<String, dynamic>>());
      rejects(padded, 'more than 512 bytes');
    });

    test('types and versions', () {
      rejects({...good, 'app': 'other'}, 'foreign app');
      rejects({...good, 'v': 2}, 'unknown version');
      rejects({...good, 'v': '1'}, 'string version');
      rejects({...good, 'v': 1.0}, 'double version');
      rejects({...good, 'fpv': 2}, 'unknown fingerprint version');
      rejects({...good, 'fp': 'ABCDEF0123456789'}, 'upper-case fingerprint');
      rejects({...good, 'fp': '0123'}, 'short fingerprint');
      rejects({...good, 'offset': '3'}, 'string offset');
      rejects({...good, 'kind': 'trial'}, 'unknown kind');
    });

    test('scope, subscription id, date and offset', () {
      rejects({...good, 'scope': scope.toUpperCase()}, 'upper-case scope');
      rejects({...good, 'scope': scope.substring(2)}, 'short scope');
      rejects({...good, 'sub': 'netflix'}, 'not an id');
      rejects({...good, 'sub': ''}, 'empty id');
      // An id with hex letters, so upper-casing really changes it.
      const lettered = 'abcdef01-2345-4678-9abc-def012345678';
      expect(
        ReminderPayload.decode(raw({...good, 'sub': lettered})),
        isNotNull,
      );
      rejects({...good, 'sub': lettered.toUpperCase()}, 'upper-case uuid');
      rejects({
        ...good,
        'sub': '00000000-0000-1000-8000-000000000007',
      }, 'not a v4 uuid');
      rejects({...good, 'sub': 'sub_${'a' * 70}_b'}, 'too long');
      rejects({...good, 'date': '2026-02-30'}, 'impossible date');
      rejects({...good, 'date': '2026-2-3'}, 'unpadded date');
      rejects({...good, 'date': '2026-12-31T00:00'}, 'timestamp');
      for (final offset in [2, -1, 31, 60]) {
        rejects({...good, 'offset': offset}, 'offset $offset');
      }
      rejects({
        ...good,
        'kind': 'annualExtra',
        'offset': 3,
      }, 'annual extra must be 30 days');
    });
  });

  group('replenishment sentinel', () {
    final base = json(replenish);

    test('a valid notice decodes and is not a subscription', () {
      final decoded = ReminderPayload.decode(raw(base))!;
      expect(decoded.kind, ReminderKind.replenish);
      expect(decoded.subscriptionId, ReminderPayload.noSubscription);
      expect(ReminderPayload.isSubscriptionId('-'), isFalse);
    });

    test('malformed notices are rejected', () {
      for (final broken in [
        {...base, 'offset': 1},
        {...base, 'offset': 30},
        {...base, 'sub': uid(7)},
        {...base, 'sub': ''},
        {...base, 'sub': '--'},
        {...base, 'scope': 'x'},
      ]) {
        expect(ReminderPayload.decode(raw(broken)), isNull, reason: '$broken');
      }
    });

    test('the sentinel is rejected for renewal and annual reminders', () {
      expect(
        ReminderPayload.decode(raw({...json(renewal()), 'sub': '-'})),
        isNull,
      );
      expect(
        ReminderPayload.decode(
          raw({
            ...json(renewal(kind: ReminderKind.annualExtra, offset: 30)),
            'sub': '-',
          }),
        ),
        isNull,
      );
    });
  });

  test('subscription id formats', () {
    expect(ReminderPayload.isSubscriptionId(uid(1)), isTrue);
    expect(ReminderPayload.isSubscriptionId('sub_lz4k1x_00a9z3'), isTrue);
    expect(ReminderPayload.isSubscriptionId('sub_netflix'), isFalse);
    expect(ReminderPayload.isSubscriptionId('netflix'), isFalse);
  });
}
