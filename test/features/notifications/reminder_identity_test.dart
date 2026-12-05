import 'package:billfern/core/utils/fnv_hash.dart';
import 'package:billfern/features/insights/domain/insight_identity.dart';
import 'package:billfern/features/notifications/domain/reminder_identity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notification_fixtures.dart';

/// Specification section 7: stable, collision-free ids and versioned
/// schedule fingerprints.
void main() {
  group('FNV-1a', () {
    test('matches the reference vectors', () {
      expect(FnvHash.hash32(''), 0x811c9dc5);
      expect(FnvHash.hash32('a'), 0xe40c292c);
      expect(FnvHash.hash32('foobar'), 0xbf9cf968);
      expect(FnvHash.hex64(''), 'cbf29ce484222325');
      expect(FnvHash.hex64('a'), 'af63dc4c8601ec8c');
      expect(FnvHash.hex64('foobar'), '85944171f73967e8');
    });

    test('insight fingerprints are unchanged by the shared utility', () {
      expect(InsightIdentity.fnv1a64('foobar'), '85944171f73967e8');
    });
  });

  group('notification ids', () {
    test('positive 31-bit, stable, and scoped', () {
      const key = 'k|renewal|2026-12-31|3';
      final id = ReminderIdentity.baseId(scope, key);
      expect(id, greaterThan(0));
      expect(id, lessThanOrEqualTo(ReminderIdentity.maxId));
      expect(ReminderIdentity.baseId(scope, key), id);
      expect(ReminderIdentity.baseId(otherScope, key), isNot(id));
    });

    test('never 0', () {
      expect(ReminderIdentity.baseId(scope, 'x', hash: (_) => 0), 1);
      expect(
        ReminderIdentity.baseId(scope, 'x', hash: (_) => 0x80000000),
        1,
        reason: 'masks to 0',
      );
    });

    test('forced collisions resolve deterministically with no shared id', () {
      int same(String _) => 42;
      final ids = ReminderIdentity.assignIds(scope, [
        'c',
        'a',
        'b',
        'a',
      ], hash: same);
      expect(ids, {'a': 42, 'b': 43, 'c': 44});
      expect(
        ReminderIdentity.assignIds(scope, ['b', 'c', 'a'], hash: same),
        ids,
        reason: 'independent of input order',
      );
    });

    test('collisions wrap after the largest id and skip 0', () {
      final ids = ReminderIdentity.assignIds(scope, [
        'a',
        'b',
        'c',
      ], hash: (_) => ReminderIdentity.maxId);
      expect(ids, {'a': ReminderIdentity.maxId, 'b': 1, 'c': 2});
    });

    test('a collision with a taken successor keeps searching', () {
      // 'a' → 10, 'b' → 11, 'c' → 10 (collides with a, then b) → 12.
      int hash(String input) => input.endsWith('|b') ? 11 : 10;
      expect(ReminderIdentity.assignIds(scope, ['a', 'b', 'c'], hash: hash), {
        'a': 10,
        'b': 11,
        'c': 12,
      });
    });

    test('48 real keys get 48 distinct ids', () {
      final keys = [
        for (var i = 0; i < 48; i++)
          '${uid(i)}|renewal|2026-12-${10 + i % 18}|1',
      ];
      final ids = ReminderIdentity.assignIds(scope, keys);
      expect(ids.values.toSet(), hasLength(48));
    });
  });

  group('schedule fingerprint', () {
    String fp({
      String key = 'k',
      DateTime? fireAt,
      String zoneId = 'Europe/Oslo',
      String title = 'Netflix renews in 3 days',
      String body = 'Expected charge: \$15.99 on Thu, Dec 31.',
      String channelId = 'renewal_reminders',
      bool hideDetails = false,
      String locale = 'en_US',
    }) => ReminderIdentity.fingerprint(
      key: key,
      fireAt: fireAt ?? DateTime.utc(2026, 12, 28, 8),
      zoneId: zoneId,
      title: title,
      body: body,
      channelId: channelId,
      hideDetails: hideDetails,
      locale: locale,
    );

    test('16 lower-case hex digits, stable', () {
      expect(fp(), matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(fp(), fp());
      // The same instant expressed in local time gives the same value.
      expect(fp(fireAt: DateTime.utc(2026, 12, 28, 8).toLocal()), fp());
    });

    test('changes with every input', () {
      final base = fp();
      for (final changed in [
        fp(key: 'k2'),
        fp(fireAt: DateTime.utc(2026, 12, 28, 9)),
        fp(zoneId: 'America/New_York'),
        fp(title: 'Netflix renews tomorrow'),
        fp(body: 'Expected charge: \$16.99 on Thu, Dec 31.'),
        fp(channelId: 'other'),
        fp(hideDetails: true),
        fp(locale: 'nb_NO'),
      ]) {
        expect(changed, isNot(base));
      }
    });

    test('is version 1', () {
      expect(ReminderIdentity.fingerprintVersion, 1);
    });
  });
}
