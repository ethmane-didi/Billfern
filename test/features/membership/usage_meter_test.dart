// M4 regression tests for the usage meter's fill. Found on the Billfern
// Simulator: "3 of 5 active subscriptions" sat above an empty bar, because
// the fill collapsed to zero height inside its Stack. Widget tests checked
// text and semantics only, so this measures the rendered geometry.
import 'package:billfern/core/theme/theme.dart';
import 'package:billfern/features/membership/presentation/membership_copy.dart';
import 'package:billfern/features/membership/presentation/widgets/membership_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final Finder _fill = find.byKey(const ValueKey('usage-meter-fill'));

/// The track: the lavender box behind the fill.
final Finder _track = find.byWidgetPredicate(
  (widget) => widget is ColoredBox && widget.color == AppColors.lavender,
);

Future<void> _pump(
  WidgetTester tester,
  int active, {
  double width = 390,
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: UsageMeter(active: active, enforced: true),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  const cases = <int, double>{0: 0, 3: 0.6, 5: 1, 7: 1};

  for (final width in [320.0, 390.0, 430.0]) {
    for (final direction in TextDirection.values) {
      testWidgets('fill geometry at ${width.toInt()} px, ${direction.name}', (
        tester,
      ) async {
        for (final MapEntry(key: active, value: fraction) in cases.entries) {
          await _pump(tester, active, width: width, direction: direction);
          final track = tester.getRect(_track);
          final fill = tester.getRect(_fill);
          expect(track.height, AppSpacing.xs);
          expect(
            fill.width,
            moreOrLessEquals(track.width * fraction, epsilon: 0.01),
            reason: '$active of 5',
          );
          if (fraction > 0) {
            expect(fill.height, track.height, reason: 'full track height');
            expect(fill.top, track.top);
          }
          // Starts at the start edge: left in LTR, right in RTL.
          if (direction == TextDirection.ltr) {
            expect(fill.left, moreOrLessEquals(track.left, epsilon: 0.01));
          } else {
            expect(fill.right, moreOrLessEquals(track.right, epsilon: 0.01));
          }
        }
      });
    }
  }

  testWidgets('semantics keep the real count and the capped percentage', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final MapEntry(key: active, value: fraction) in cases.entries) {
      await _pump(tester, active);
      expect(
        find.bySemanticsLabel(MembershipCopy.usage(active)),
        findsOneWidget,
      );
      final node = tester.getSemantics(
        find.bySemanticsLabel(MembershipCopy.usage(active)),
      );
      expect(node.value, '${(fraction * 100).round()}%');
    }
    expect(MembershipCopy.usage(7), contains('7'));
    handle.dispose();
  });

  testWidgets('the fill is the midnight brand colour on the lavender track', (
    tester,
  ) async {
    await _pump(tester, 3);
    final fillBox = tester.widget<ColoredBox>(
      find.descendant(of: _fill, matching: find.byType(ColoredBox)),
    );
    expect(fillBox.color, AppColors.midnight);
    expect(_track, findsOneWidget);
  });
}
