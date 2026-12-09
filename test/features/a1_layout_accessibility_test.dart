// A1.3 and A1.5: every Phase 8 screen and the screens A1 changed, on the
// smallest and largest supported phones at 1.0×, 1.35× and 2.0× text, with
// long names and large amounts; plus tap-target, label and contrast
// guidelines. Each screen is scrolled to its end so lazily built rows are
// laid out too.
import 'package:billfern/core/router/app_destination.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/support/domain/support_links.dart';
import 'package:billfern/features/support/presentation/providers/support_providers.dart';
import 'package:billfern/shared/models/billing_cycle.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/models/subscription_category.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';
import 'membership/fake_purchase_provider.dart';

const _monthly = MembershipOffer(
  id: 'monthly',
  period: BillingPeriod.monthly,
  priceLabel: r'US$ 9,99',
  priceMicros: 9990000,
  currencyCode: 'USD',
);
const _yearly = MembershipOffer(
  id: 'yearly',
  period: BillingPeriod.yearly,
  priceLabel: r'US$ 79,99',
  priceMicros: 79990000,
  currencyCode: 'USD',
);

// The longest name the form accepts (60) and a seven-figure price.
final _long = Subscription(
  id: 'long',
  name: 'Extraordinarily Long Streaming Service Name Family Plan Max',
  plan: 'Ultimate household bundle with every add-on included',
  priceMinor: 99999999,
  currencyCode: 'NOK',
  billingCycle: BillingCycle.yearly,
  category: SubscriptionCategory.entertainment,
  startedOn: DateTime(2025, 1, 15),
  billingAnchor: DateTime(2027, 1, 15),
  websiteDomain: 'an-unusually-long-domain-name-for-testing.example',
  notes:
      'Shared with the whole family. Renewal price changed twice last year, '
      'so check the statement before the next renewal.',
);

final _ended = Subscription(
  id: 'ended',
  name: 'Another Remarkably Long Name for an Ended Subscription',
  plan: '',
  priceMinor: 12345678,
  currencyCode: 'USD',
  billingCycle: BillingCycle.monthly,
  category: SubscriptionCategory.productivity,
  startedOn: DateTime(2024, 2, 29),
  billingAnchor: DateTime(2026, 9, 29),
  endedOn: DateTime(2026, 10, 1),
);

final _seed = [
  _long,
  _ended,
  Subscription(
    id: 'short',
    name: 'Music',
    plan: '',
    priceMinor: 1099,
    currencyCode: 'USD',
    billingCycle: BillingCycle.monthly,
    category: SubscriptionCategory.music,
    startedOn: DateTime(2026, 2, 1),
    billingAnchor: DateTime(2026, 12, 1),
  ),
];

/// Screens to sweep: label → location.
final _screens = <String, String>{
  'Home': AppDestination.home.path,
  'Subscriptions': AppDestination.subscriptions.path,
  'Subscription details (long)': AppRoutes.subscriptionDetails('long'),
  'Ended subscription': AppRoutes.subscriptionDetails('ended'),
  'Edit subscription': AppRoutes.editSubscription('long'),
  'Settings': AppDestination.settings.path,
  'Profile': AppRoutes.profile,
  'My membership': AppRoutes.membership,
  'Plans (paywall)': AppRoutes.upgrade,
  'Sign in': AppRoutes.signIn(createAccount: true),
};

Future<void> _pumpAt(
  WidgetTester tester,
  String location, {
  Size size = const Size(393, 852),
  double textScale = 1,
}) async {
  await pumpBillfern(
    tester,
    seed: _seed,
    size: size,
    textScale: textScale,
    overrides: [
      purchaseProviderProvider.overrideWithValue(
        FakePurchaseProvider()..offerList = const [_monthly, _yearly],
      ),
      supportLinksProvider.overrideWithValue(
        SupportLinks(
          supportEmail: 'support@example.test',
          helpUrl: Uri.parse('https://example.test/help'),
          privacyUrl: Uri.parse('https://example.test/privacy'),
          termsUrl: Uri.parse('https://example.test/terms'),
        ),
      ),
    ],
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  container.read(appRouterProvider).go(location);
  await tester.pumpAndSettle();
}

Finder get _verticalScrollable => find.byWidgetPredicate(
  (widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.down,
);

/// Layout errors reported while a sweep runs, with their full details
/// (the overflowing widget and its creator chain), so an overflow can be
/// fixed from the CI log.
final List<FlutterErrorDetails> _errors = [];

void _expectNoLayoutError(String when) {
  if (_errors.isEmpty) return;
  fail('$when:\n${_errors.first}');
}

/// Scrolls the screen's main list to its end, failing on the first layout
/// error (overflow, clipping assertions).
Future<void> _scrollThrough(WidgetTester tester, String label) async {
  _expectNoLayoutError('$label on open');
  for (var i = 0; i < 25; i++) {
    final scrollable = _verticalScrollable;
    if (scrollable.evaluate().isEmpty) return;
    final position = tester.state<ScrollableState>(scrollable.first).position;
    if (position.pixels >= position.maxScrollExtent) return;
    await tester.drag(scrollable.first, const Offset(0, -300));
    await tester.pumpAndSettle();
    _expectNoLayoutError('$label while scrolling');
  }
}

void main() {
  group('no overflow with long names, large amounts and large text', () {
    for (final (device, size) in [
      ('iPhone SE', const Size(320, 568)),
      ('iPhone 16 Pro Max', const Size(440, 956)),
    ]) {
      for (final scale in [1.0, 1.35, 2.0]) {
        for (final MapEntry(key: label, value: location) in _screens.entries) {
          testWidgets('$label on $device at ${scale}x', (tester) async {
            _errors.clear();
            final previous = FlutterError.onError;
            FlutterError.onError = _errors.add;
            try {
              await _pumpAt(tester, location, size: size, textScale: scale);
              await _scrollThrough(tester, label);
            } finally {
              FlutterError.onError = previous;
            }
          });
        }
      }
    }
  });

  group('tap targets, labels and contrast', () {
    for (final MapEntry(key: label, value: location) in _screens.entries) {
      testWidgets(label, (tester) async {
        final handle = tester.ensureSemantics();
        await _pumpAt(tester, location);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });
}
