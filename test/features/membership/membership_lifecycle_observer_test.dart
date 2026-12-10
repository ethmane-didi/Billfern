import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/membership/presentation/widgets/membership_lifecycle_observer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixed_clock.dart';
import 'fake_purchase_provider.dart';

void main() {
  testWidgets('verifies on start-up and refreshes on resume', (tester) async {
    final purchases = FakePurchaseProvider();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyAppTestOverrides,
          purchaseProviderProvider.overrideWithValue(purchases),
        ],
        child: const MembershipLifecycleObserver(
          child: Text('app', textDirection: TextDirection.ltr),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('app'), findsOneWidget);
    expect(purchases.calls('customerInfo'), 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(purchases.calls('customerInfo'), 2);
  });

  testWidgets('inert with the production default', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: emptyAppTestOverrides,
        child: const MembershipLifecycleObserver(
          child: Text('app', textDirection: TextDirection.ltr),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('app'), findsOneWidget);
  });
}
