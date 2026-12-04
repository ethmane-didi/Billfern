import 'package:billfern/core/utils/clock_time.dart';
import 'package:billfern/shared/widgets/app_switch.dart';
import 'package:billfern/shared/widgets/settings_toggle_row.dart';
import 'package:billfern/shared/widgets/time_of_day_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump_themed.dart';

/// `AppSwitch`, `SettingsToggleRow` and `TimeOfDaySheet` (specification
/// section 14.5).
void main() {
  group('AppSwitch', () {
    testWidgets('toggles, exposes its state and has a 48 px target', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var value = false;
      await tester.pumpThemed(
        StatefulBuilder(
          builder: (context, setState) => AppSwitch(
            value: value,
            semanticLabel: 'Reminders',
            onChanged: (next) => setState(() => value = next),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.byType(AppSwitch)),
        isSemantics(
          label: 'Reminders',
          hasToggledState: true,
          isToggled: false,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      final size = tester.getSize(find.byType(AppSwitch));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));

      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(value, isTrue);
      expect(
        tester.getSemantics(find.byType(AppSwitch)),
        isSemantics(
          label: 'Reminders',
          hasToggledState: true,
          isToggled: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('disabled: no tap action and nothing changes', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpThemed(
        const AppSwitch(value: true, onChanged: null, semanticLabel: 'X'),
      );
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(AppSwitch)),
        isSemantics(
          label: 'X',
          hasToggledState: true,
          isToggled: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
      handle.dispose();
    });
  });

  group('SettingsToggleRow', () {
    testWidgets('one node with label, caption and toggled state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var value = false;
      await tester.pumpThemed(
        StatefulBuilder(
          builder: (context, setState) => SettingsToggleRow(
            title: 'Hide names and prices',
            caption: 'Lock-screen privacy',
            value: value,
            onChanged: (next) => setState(() => value = next),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.byType(SettingsToggleRow)),
        isSemantics(
          label: 'Hide names and prices',
          value: 'Lock-screen privacy',
          hasToggledState: true,
          isToggled: false,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      // The whole row toggles, not just the switch.
      await tester.tap(find.text('Hide names and prices'));
      await tester.pumpAndSettle();
      expect(value, isTrue);
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(value, isFalse);
      expect(
        tester.getSize(find.byType(SettingsToggleRow)).height,
        greaterThanOrEqualTo(48),
      );
      handle.dispose();
    });
  });

  group('TimeOfDaySheet', () {
    /// Opens the sheet; its result is left in [_pending].
    Future<void> open(
      WidgetTester tester,
      int initial, {
      bool use24 = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: use24),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  final result = showTimeOfDaySheet(
                    context,
                    initialMinuteOfDay: initial,
                  );
                  _pending = () => result;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('12-hour: hour, minute and PM in 15-minute steps', (
      tester,
    ) async {
      await open(tester, 9 * 60);
      expect(find.text('Reminders at 9:00 AM'), findsOneWidget);
      await tester.tap(find.text('PM'));
      await tester.pump();
      await tester.tap(find.text('6'));
      await tester.pump();
      await tester.tap(find.text(':30'));
      await tester.pumpAndSettle();
      expect(find.text('Reminders at 6:30 PM'), findsOneWidget);
      await tester.tap(find.text('Set 6:30 PM'));
      await tester.pumpAndSettle();
      expect(await _pending!(), 18 * 60 + 30);
    });

    testWidgets('24-hour devices get 24 hour pills', (tester) async {
      await open(tester, 21 * 60 + 45, use24: true);
      expect(find.text('Reminders at 21:45'), findsOneWidget);
      expect(find.text('PM'), findsNothing);
      expect(find.text('00'), findsOneWidget);
      expect(find.text('23'), findsOneWidget);
      await tester.tap(find.text('07'));
      await tester.tap(find.text(':00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set 07:00'));
      await tester.pumpAndSettle();
      expect(await _pending!(), 7 * 60);
    });

    testWidgets('dismissing returns null', (tester) async {
      await open(tester, 9 * 60);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(await _pending!(), isNull);
    });

    testWidgets('pills are labelled buttons with selected state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, 9 * 60);
      expect(
        tester.getSemantics(find.text('9').last),
        isSemantics(
          label: '9',
          isButton: true,
          hasSelectedState: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });
  });

  test('ClockTime formats both conventions', () {
    expect(ClockTime.format(0, use24HourFormat: false), '12:00 AM');
    expect(ClockTime.format(12 * 60 + 15, use24HourFormat: false), '12:15 PM');
    expect(ClockTime.format(9 * 60, use24HourFormat: true), '09:00');
    expect(ClockTime.format(23 * 60 + 45, use24HourFormat: true), '23:45');
  });
}

Future<int?> Function()? _pending;
