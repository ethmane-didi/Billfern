import 'dart:convert';
import 'dart:io';

import 'package:billfern/shared/data/catalog_overlap_groups.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/overlap_group.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:flutter_test/flutter_test.dart';

Subscription _custom(SubscriptionCategory category, {String? catalogId}) =>
    Subscription(
      id: 'x',
      name: 'X',
      plan: '',
      priceMinor: 100,
      currencyCode: 'USD',
      billingCycle: BillingCycle.monthly,
      category: category,
      startedOn: DateTime(2026, 1, 1),
      catalogId: catalogId,
    );

void main() {
  final catalog = {
    for (final entry
        in (jsonDecode(
              File('assets/data/subscription_catalog.json').readAsStringSync(),
            ) as Map<String, dynamic>)['services']
            as List)
      (entry as Map<String, dynamic>)['id'] as String:
          entry['category'] as String,
  };

  test('every grouped service exists in the catalog, in the group\'s '
      'category', () {
    for (final MapEntry(key: id, value: group)
        in CatalogOverlapGroups.byCatalogId.entries) {
      expect(catalog, contains(id), reason: id);
      expect(catalog[id], group.category.name, reason: id);
    }
  });

  test('every group has at least two services (otherwise it can\'t '
      'overlap)', () {
    for (final group in OverlapGroup.values) {
      final members = CatalogOverlapGroups.byCatalogId.values.where(
        (value) => value == group,
      );
      expect(members.length, greaterThanOrEqualTo(2), reason: group.name);
    }
  });

  test('services that are not substitutes stay ungrouped', () {
    for (final id in [
      'youtube-premium', // ad-free video and music, not a Netflix substitute
      'xbox-game-pass', // console subscriptions are platform-bound
      'playstation-plus',
      'adobe-creative-cloud', // contains Lightroom; not alternatives
      'adobe-lightroom',
      'strava', // different fitness products
      'peloton',
      'figma',
      'canva',
    ]) {
      expect(catalog, contains(id), reason: id);
      expect(CatalogOverlapGroups.byCatalogId[id], isNull, reason: id);
    }
  });

  test('custom subscriptions keep the Phase 4 category fallback', () {
    expect(
      CatalogOverlapGroups.of(_custom(SubscriptionCategory.music)),
      OverlapGroup.musicStreaming,
    );
    expect(
      CatalogOverlapGroups.of(_custom(SubscriptionCategory.entertainment)),
      OverlapGroup.videoStreaming,
    );
    expect(
      CatalogOverlapGroups.of(_custom(SubscriptionCategory.cloudStorage)),
      OverlapGroup.cloudStorage,
    );
    expect(
      CatalogOverlapGroups.of(_custom(SubscriptionCategory.productivity)),
      isNull,
    );
  });

  test('a catalog service without a group never falls back by category', () {
    expect(
      CatalogOverlapGroups.of(
        _custom(
          SubscriptionCategory.entertainment,
          catalogId: 'youtube-premium',
        ),
      ),
      isNull,
    );
  });
}
