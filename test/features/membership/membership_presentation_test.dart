import 'package:billfern/core/money/money.dart';
import 'package:billfern/features/membership/data/purchase_preview.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/feature_access.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/domain/membership_savings.dart';
import 'package:billfern/features/membership/presentation/membership_copy.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import '../../helpers/fixed_clock.dart';
import 'fake_purchase_provider.dart';

final DateTime _at = DateTime.utc(2026, 12, 24, 12);

/// Every string the membership screens can show.
List<String> _allCopy() {
  final dates = DateFormat.yMMMd('en_US');
  final states = <MembershipState>[
    for (final source in MembershipSource.values)
      for (final willRenew in [true, false])
        for (final issue in BillingIssue.values)
          ProMembership(
            source: source,
            period: BillingPeriod.yearly,
            store: PurchaseStore.playStore,
            expiresAt: _at,
            willRenew: willRenew,
            billingIssue: issue,
            graceEndsAt: source == MembershipSource.offlineGrace ? _at : null,
          ),
    for (final reason in FreeReason.values)
      FreeMembership(reason, endedAt: _at),
    for (final reason in UnknownReason.values) UnknownMembership(reason),
  ];
  return [
    for (final state in states) ...[
      MembershipCopy.status(state, dates: dates),
      MembershipCopy.planName(state),
      ?MembershipCopy.source(state),
      ?MembershipCopy.billingIssue(state),
      MembershipCopy.summary(MembershipView(membership: state)),
      if (state is ProMembership)
        for (final (label, value) in MembershipCopy.proDetails(
          state,
          dates: dates,
        ))
          '$label $value',
    ],
    for (final failure in PurchaseFailure.values)
      MembershipCopy.failure(failure),
    for (final feature in [
      ...MembershipCopy.freeFeatures,
      ...MembershipCopy.proFeatures,
    ]) ...[feature.title, ?feature.detail],
    for (final row in MembershipCopy.comparison) ...[
      row.title,
      ?row.free,
      row.pro,
    ],
    MembershipCopy.ownership,
    MembershipCopy.paywallValue,
    MembershipCopy.purchasesUnavailable,
    MembershipCopy.noPlans,
    for (final store in StoreFamily.values) ...[
      MembershipCopy.manageFallback(store),
      MembershipCopy.deletionNotice(store),
      MembershipCopy.renewalDisclosure('€19.99', BillingPeriod.yearly, store),
    ],
    MembershipCopy.usage(3),
    for (final enforced in [true, false]) ...[
      MembershipCopy.usageNote(3, enforced: enforced),
      MembershipCopy.usageNote(7, enforced: enforced),
    ],
    MembershipCopy.nothingRestricted,
    MembershipCopy.saving(44),
    MembershipCopy.savingDetail(44),
  ];
}

void main() {
  group('MembershipPricing', () {
    test('converts micros to exact minor units', () {
      expect(
        MembershipPricing.fromMicros(2990000, 'EUR'),
        const Money(299, 'EUR'),
      );
      expect(
        MembershipPricing.fromMicros(19990000, 'eur'),
        const Money(1999, 'EUR'),
      );
      expect(
        MembershipPricing.fromMicros(400000000, 'JPY'),
        const Money(400, 'JPY'),
      );
      expect(
        MembershipPricing.fromMicros(2995000, 'USD'),
        const Money(300, 'USD'),
      );
    });

    test('refuses missing or malformed prices', () {
      expect(MembershipPricing.fromMicros(0, 'EUR'), isNull);
      expect(MembershipPricing.fromMicros(-1, 'EUR'), isNull);
      expect(MembershipPricing.fromMicros(100, 'EURO'), isNull);
      expect(MembershipPricing.fromMicros(100, '€'), isNull);
    });

    test('the yearly monthly equivalent is rounded once', () {
      expect(
        MembershipPricing.monthlyEquivalent(19990000, 'EUR'),
        const Money(167, 'EUR'),
      );
      expect(MembershipPricing.monthlyEquivalent(0, 'EUR'), isNull);
    });

    test('the saving for the proposed prices is 44%', () {
      expect(
        MembershipSavings.yearlyPercent(
          monthlyMicros: 2990000,
          monthlyCurrency: 'EUR',
          yearlyMicros: 19990000,
          yearlyCurrency: 'EUR',
        ),
        44,
      );
    });
  });

  group('MembershipCopy', () {
    test('the store follows the platform', () {
      expect(StoreFamily.forPlatform(TargetPlatform.iOS), StoreFamily.appStore);
      expect(
        StoreFamily.forPlatform(TargetPlatform.macOS),
        StoreFamily.appStore,
      );
      expect(
        StoreFamily.forPlatform(TargetPlatform.android),
        StoreFamily.googlePlay,
      );
    });

    test('store wording names only the platform\'s own store', () {
      for (final (store, named, other) in [
        (StoreFamily.appStore, 'App Store', 'Google'),
        (StoreFamily.googlePlay, 'Google Play', 'App Store'),
      ]) {
        for (final text in [
          MembershipCopy.manageFallback(store),
          MembershipCopy.deletionNotice(store),
          MembershipCopy.renewalDisclosure(
            'kr 249',
            BillingPeriod.yearly,
            store,
          ),
        ]) {
          expect(text, contains('$named subscription settings'));
          expect(text, isNot(contains(other)), reason: text);
        }
      }
    });

    test('never pressures, promises or claims unavailable features', () {
      final banned = [
        'trial',
        'guarantee',
        'limited time',
        'hurry',
        'only today',
        'last chance',
        'expires soon',
        'reviews',
        'rated',
        ' AI ',
        'artificial intelligence',
        'forever',
        'lose your data',
        'deleted when',
        'locked',
      ];
      for (final text in _allCopy()) {
        final lower = ' ${text.toLowerCase()} ';
        for (final word in banned) {
          if (word == 'trial' && text.contains('No free trial')) continue;
          if (word == 'locked' && text == MembershipCopy.ownership) continue;
          expect(
            lower.contains(word.toLowerCase()),
            isFalse,
            reason: '"$text" contains "$word"',
          );
        }
      }
    });

    test('a pending purchase is never summarised as Pro', () {
      expect(
        MembershipCopy.summary(
          const MembershipView(
            membership: FreeMembership(FreeReason.neverPurchased),
            activity: PurchaseActivity.pending,
          ),
        ),
        'Purchase pending',
      );
    });

    test('cancelled Pro keeps access until the paid period ends', () {
      final status = MembershipCopy.status(
        ProMembership(
          source: MembershipSource.confirmed,
          period: BillingPeriod.monthly,
          expiresAt: _at,
          willRenew: false,
        ),
        dates: DateFormat.yMMMd('en_US'),
      );
      expect(status, contains('You keep Billfern Pro until Dec 24, 2026'));
    });

    test('unknown facts are left out, never invented', () {
      const pro = ProMembership(
        source: MembershipSource.cached,
        period: null,
        expiresAt: null,
        willRenew: true,
      );
      final details = MembershipCopy.proDetails(pro);
      expect(details.map((d) => d.$1), ['Automatic renewal']);
      expect(MembershipCopy.status(pro), 'Billfern Pro is active.');
    });

    test('the comparison follows the M1 policies', () {
      expect(MembershipCopy.proFeatures, hasLength(ProFeature.values.length));
      expect(MembershipCopy.comparison.first.free, 'Up to 5');
      expect(MembershipCopy.freeFeatures.first.title, contains('5 active'));
      expect(
        MembershipCopy.freeFeatures.map((f) => f.title),
        contains('3- and 6-month spending trends'),
      );
      expect(
        MembershipCopy.freeFeatures.map((f) => f.title),
        contains('Payments due in the next 7 or 30 days'),
      );
    });
  });

  group('PreviewPurchaseProvider', () {
    test('is configured only by a known scenario', () {
      expect(PreviewPurchaseProvider.parse(''), isNull);
      expect(PreviewPurchaseProvider.parse('pro'), isNull);
      expect(
        PreviewPurchaseProvider.parse('success')!.scenario,
        PurchasePreviewScenario.success,
      );
      // Not configured in tests (no define), so the default stays the
      // unavailable provider.
      expect(PreviewPurchaseProvider.fromEnvironment(), isNull);
    });

    test('is always labelled a development preview', () async {
      final preview = PreviewPurchaseProvider(PurchasePreviewScenario.cancel);
      expect(preview.isDevelopmentPreview, isTrue);
      expect(const UnavailablePurchaseProvider().isDevelopmentPreview, isFalse);
      final offers = await preview.offers();
      expect(offers.map((o) => o.priceLabel), ['€2.99', '€19.99']);
      expect(await preview.managementUrl(), isNull);
    });

    test('simulates each outcome; success is in memory per identity', () async {
      final now = DateTime.utc(2026, 11, 24, 9);
      expect(
        await PreviewPurchaseProvider(PurchasePreviewScenario.pending)
            .purchase('preview_monthly'),
        isA<PurchasePending>(),
      );
      expect(
        await PreviewPurchaseProvider(PurchasePreviewScenario.cancel)
            .purchase('preview_monthly'),
        isA<PurchaseCancelled>(),
      );
      await expectLater(
        PreviewPurchaseProvider(PurchasePreviewScenario.error)
            .purchase('preview_monthly'),
        throwsA(isA<PurchaseProviderException>()),
      );
      final success = PreviewPurchaseProvider(
        PurchasePreviewScenario.success,
        clock: () => now,
      );
      await success.identify(
        PurchaseIdentity.account('0a000000-0000-4000-8000-00000000000a'),
      );
      final result = await success.purchase('preview_yearly');
      expect(result, isA<PurchaseCompleted>());
      final pro = (result as PurchaseCompleted).info.pro;
      expect(pro.isActive, isTrue);
      expect(pro.period, BillingPeriod.yearly);
      expect(pro.expiresAt, DateTime.utc(2027, 11, 24));
      await success.identify(PurchaseIdentity.anonymous);
      expect((await success.customerInfo()).pro.isActive, isFalse);
    });
  });

  group('MembershipController offers and management', () {
    ProviderContainer container(PurchaseProvider? provider) {
      final c = ProviderContainer(
        overrides: [
          ...baseTestOverrides,
          ...preferenceOverrides(),
          if (provider != null)
            purchaseProviderProvider.overrideWithValue(provider),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test(
      'without a provider there are no offers and no management link',
      () async {
        final c = container(null);
        final controller = c.read(membershipProvider.notifier);
        expect(await controller.loadOffers(), isA<OffersUnavailable>());
        expect(await controller.managementUrl(), isNull);
      },
    );

    test(
      'offers come only from the provider; failures are told apart',
      () async {
        final purchases = FakePurchaseProvider();
        final c = container(purchases);
        final controller = c.read(membershipProvider.notifier);
        final empty = await controller.loadOffers();
        expect(empty, isA<OffersLoaded>());
        expect((empty as OffersLoaded).offers, isEmpty);

        purchases.offerList = const [
          MembershipOffer(
            id: 'm',
            period: BillingPeriod.monthly,
            priceLabel: '€2.99',
            priceMicros: 2990000,
            currencyCode: 'EUR',
          ),
        ];
        final loaded = await controller.loadOffers();
        expect((loaded as OffersLoaded).offers.single.id, 'm');

        purchases.failOffers = PurchaseFailure.network;
        final failed = await controller.loadOffers();
        expect((failed as OffersFailed).failure, PurchaseFailure.network);
      },
    );

    test('management is the provider link or nothing', () async {
      final purchases = FakePurchaseProvider();
      final c = container(purchases);
      final controller = c.read(membershipProvider.notifier);
      expect(await controller.managementUrl(), isNull);
      purchases.management = Uri.parse('https://example.test/manage');
      expect(
        await controller.managementUrl(),
        Uri.parse('https://example.test/manage'),
      );
    });

    test('a finished activity can be acknowledged; pending stays', () async {
      final purchases = FakePurchaseProvider()
        ..onPurchase = (_) => const PurchasePending();
      final c = container(purchases);
      final controller = c.read(membershipProvider.notifier);
      await controller.purchase('m');
      controller.acknowledgeActivity();
      expect(c.read(membershipProvider).activity, PurchaseActivity.pending);
      expect(c.read(membershipProvider).membership.isPro, isFalse);

      purchases
        ..onPurchase = null
        ..failPurchase = PurchaseFailure.network;
      final failing = ProviderContainer(
        overrides: [
          ...baseTestOverrides,
          ...preferenceOverrides(),
          purchaseProviderProvider.overrideWithValue(purchases),
        ],
      );
      addTearDown(failing.dispose);
      final other = failing.read(membershipProvider.notifier);
      await other.purchase('m');
      expect(
        failing.read(membershipProvider).activity.kind,
        PurchaseActivityKind.failed,
      );
      other.acknowledgeActivity();
      expect(failing.read(membershipProvider).activity, PurchaseActivity.idle);
    });
  });
}
