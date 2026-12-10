import 'package:billfern/features/settings/presentation/widgets/settings_row.dart';
import 'package:billfern/shared/widgets/profile_avatar.dart';
import 'package:billfern/shared/widgets/section_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../helpers/pump_themed.dart';

void main() {
  group('ProfileAvatar', () {
    testWidgets('shows initials, or a neutral icon without a name', (
      tester,
    ) async {
      await tester.pumpThemed(const ProfileAvatar(initials: 'AM'));
      expect(find.text('AM'), findsOneWidget);
      expect(find.byKey(const ValueKey('neutral-avatar')), findsNothing);

      await tester.pumpThemed(const ProfileAvatar(initials: null));
      expect(find.byKey(const ValueKey('neutral-avatar')), findsOneWidget);
      expect(tester.getSize(find.byType(ProfileAvatar)), const Size(48, 48));
    });

    testWidgets('is decorative and never overflows at any size', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpThemed(
        const ProfileAvatar(initials: '👩🏽‍💻W', size: 24),
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel(RegExp('W')), findsNothing);
      handle.dispose();
    });
  });

  group('SettingsRow', () {
    testWidgets('reads as one button with its value', (tester) async {
      var taps = 0;
      await tester.pumpThemed(
        SettingsGroup(
          children: [
            SettingsRow(
              icon: LucideIcons.sparkles,
              title: 'My membership',
              value: 'Billfern Free',
              onTap: () => taps++,
            ),
            const SettingsRow(
              icon: LucideIcons.info,
              title: 'Version',
              value: '1.0.0 (1)',
              kind: SettingsRowKind.info,
            ),
          ],
        ),
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('My membership, Billfern Free'),
        ),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Version, 1.0.0 (1)')),
        isSemantics(isButton: false),
      );
      await tester.tap(find.text('My membership'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(find.byIcon(LucideIcons.chevronRight), findsOneWidget);
    });

    testWidgets('external rows say they leave the app', (tester) async {
      await tester.pumpThemed(
        SettingsRow(
          icon: LucideIcons.shield,
          title: 'Privacy policy',
          kind: SettingsRowKind.external,
          onTap: () {},
        ),
      );
      expect(
        find.bySemanticsLabel('Privacy policy, opens outside Billfern'),
        findsOneWidget,
      );
      expect(find.byIcon(LucideIcons.externalLink), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    });

    testWidgets('section labels are headers', (tester) async {
      await tester.pumpThemed(const SectionLabel('ACCOUNT'));
      expect(
        tester.getSemantics(find.text('ACCOUNT')),
        isSemantics(label: 'ACCOUNT', isHeader: true),
      );
    });
  });
}
