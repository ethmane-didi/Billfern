import 'dart:async';

import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_destination.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/account/presentation/screens/sign_in_screen.dart';
import 'package:billfern/features/dashboard/presentation/widgets/dashboard_header.dart';
import 'package:billfern/features/membership/data/purchase_provider.dart';
import 'package:billfern/features/membership/domain/membership.dart';
import 'package:billfern/features/membership/presentation/membership_copy.dart';
import 'package:billfern/features/membership/presentation/providers/membership_providers.dart';
import 'package:billfern/features/profile/data/profile_repository.dart';
import 'package:billfern/features/profile/domain/local_profile.dart';
import 'package:billfern/features/profile/domain/user_profile.dart';
import 'package:billfern/features/profile/presentation/profile_copy.dart';
import 'package:billfern/features/profile/presentation/screens/profile_screen.dart';
import 'package:billfern/features/settings/presentation/screens/settings_screen.dart';
import 'package:billfern/features/support/data/data_export_sharer.dart';
import 'package:billfern/features/support/data/link_opener.dart';
import 'package:billfern/features/support/domain/support_links.dart';
import 'package:billfern/features/support/presentation/providers/support_providers.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/models/subscription.dart';
import 'package:billfern/shared/providers/catalog_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:billfern/shared/widgets/profile_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';
import '../membership/fake_purchase_provider.dart';
import '../notifications/notification_fixtures.dart' show rsub;

const double _dpr = 3;

class _Links implements LinkOpener {
  final List<Uri> opened = [];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

class _Sharer implements DataExportSharer {
  final List<(String, String)> shared = [];
  ExportShareOutcome outcome = ExportShareOutcome.shared;

  @override
  Future<ExportShareOutcome> share({
    required String fileName,
    required String json,
    Rect? origin,
  }) async {
    shared.add((fileName, json));
    return outcome;
  }
}

class _FailingProfile implements ProfileRepository {
  _FailingProfile(this._inner);

  final ProfileRepository _inner;
  bool fail = true;

  @override
  LocalProfile get profile => _inner.profile;

  @override
  Future<void> save(LocalProfile profile) async {
    if (fail) throw StateError('disk full');
    await _inner.save(profile);
  }
}

Subscription _seed() => rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 1));

Finder get _profileCard =>
    find.bySemanticsLabel(RegExp('^${ProfileCopy.settingsTitle}, '));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }
}

Future<void> _openProfile(WidgetTester tester) async {
  await openTab(tester, AppDestination.settings);
  await tapVisible(tester, _profileCard);
  expect(find.byType(ProfileScreen), findsOneWidget);
}

Future<void> _typeName(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(TextField), name);
  await tester.pumpAndSettle();
}

/// The app wired like `main`: accounts configured, real (memory) stores.
Future<({ProviderContainer container, _FailingProfile? profile})> _pumpStore(
  WidgetTester tester, {
  bool failSaves = false,
  Size size = const Size(393, 1400),
  List<Override> overrides = const [],
}) async {
  tester.view
    ..physicalSize = size * _dpr
    ..devicePixelRatio = _dpr
    ..padding = const FakeViewPadding(top: 59 * _dpr, bottom: 34 * _dpr)
    ..viewPadding = const FakeViewPadding(top: 59 * _dpr, bottom: 34 * _dpr);
  addTearDown(tester.view.reset);
  final opener = memoryOpener(clock: () => fixedNow);
  final opened = (await tester.runAsync(
    () => opener.open(LocalIdentity.guest),
  ))!;
  final failing = failSaves ? _FailingProfile(opened.profile) : null;
  final guest = failing == null
      ? opened
      : LocalStore(
          identity: opened.identity,
          database: opened.database,
          subscriptions: opened.subscriptions,
          insightState: opened.insightState,
          notificationSettings: opened.notificationSettings,
          membership: opened.membership,
          profile: failing,
          sync: opened.sync,
        );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...baseTestOverrides,
        ...preferenceOverrides(),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        syncRemoteProvider.overrideWithValue(FakeSyncRemote(FakeCloud())),
        localStoreOpenerProvider.overrideWithValue(opener),
        initialLocalStoreProvider.overrideWithValue(guest),
        syncDebounceProvider.overrideWithValue(Duration.zero),
        ...overrides,
      ],
      child: const BillfernApp(),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(BillfernApp)),
  );
  await tester.runAsync(
    () => container.read(subscriptionCatalogProvider.future),
  );
  await _settle(tester);
  return (container: container, profile: failing);
}

Future<void> _signIn(WidgetTester tester, String email) async {
  await openTab(tester, AppDestination.settings);
  await tapVisible(tester, find.text('Sign in'));
  await tester.enterText(find.byType(TextField), email);
  await tapVisible(tester, find.text('Email me a code'));
  await _settle(tester);
  await tester.enterText(find.byType(TextField), '123456');
  await tapVisible(tester, find.text('Verify and continue'));
  await _settle(tester);
}

void main() {
  group('Settings', () {
    testWidgets('is organised into account, preferences, about and data', (
      tester,
    ) async {
      await pumpBillfern(tester);
      await openTab(tester, AppDestination.settings);
      for (final label in [
        'ACCOUNT',
        'PREFERENCES',
        'ABOUT',
        'DATA & SECURITY',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // Nothing configured: no support destinations, no placeholders.
      expect(find.text('SUPPORT'), findsNothing);
      expect(find.text('Send feedback'), findsNothing);
      expect(find.text('Rate Billfern'), findsNothing);
      expect(find.text('Privacy policy'), findsNothing);
      expect(find.textContaining('oming soon'), findsNothing);
      expect(
        find.bySemanticsLabel(
          '${ProfileCopy.settingsTitle}, ${ProfileCopy.noName}, '
          'On this device',
        ),
        findsOneWidget,
      );
      expect(find.text('My membership'), findsOneWidget);
      expect(find.text('Export my data'), findsOneWidget);
      expect(find.text('Erase data on this device'), findsOneWidget);
      // The data section comes after About.
      expect(
        tester.getTopLeft(find.text('DATA & SECURITY')).dy,
        greaterThan(tester.getTopLeft(find.text('ABOUT')).dy),
      );
    });

    testWidgets('configured destinations appear and open outside Billfern', (
      tester,
    ) async {
      final links = _Links();
      await pumpBillfern(
        tester,
        overrides: [
          linkOpenerProvider.overrideWithValue(links),
          supportLinksProvider.overrideWithValue(
            SupportLinks.parse(
              helpUrl: 'https://billfern.example/help',
              privacyUrl: 'https://billfern.example/privacy',
              termsUrl: 'https://billfern.example/terms',
              playStoreListed: true,
              appStoreId: '1234567890',
            ),
          ),
        ],
      );
      await openTab(tester, AppDestination.settings);
      expect(find.text('SUPPORT'), findsOneWidget);
      expect(find.text('Send feedback'), findsNothing, reason: 'no email');
      expect(find.text('Rate Billfern'), findsOneWidget);
      await tapVisible(
        tester,
        find.bySemanticsLabel('Help and support, opens outside Billfern'),
      );
      await tapVisible(tester, find.text('Privacy policy'));
      await tapVisible(tester, find.text('Terms of Use (EULA)'));
      await tapVisible(tester, find.text('Rate Billfern'));
      expect(links.opened.map((u) => u.path), [
        '/help',
        '/privacy',
        '/terms',
        '/store/apps/details',
      ]);
    });

    testWidgets('feedback opens the mail app with only what the user sees', (
      tester,
    ) async {
      final links = _Links();
      await pumpBillfern(
        tester,
        seed: [rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 1))],
        overrides: [
          linkOpenerProvider.overrideWithValue(links),
          supportLinksProvider.overrideWithValue(
            SupportLinks.parse(supportEmail: 'support@billfern.example'),
          ),
        ],
      );
      await openTab(tester, AppDestination.settings);
      await tapVisible(tester, find.text('Send feedback'));
      expect(find.text('Report a problem'), findsOneWidget);
      expect(find.text('Suggest an improvement'), findsOneWidget);
      expect(find.text('Ask for help'), findsOneWidget);
      // The technical line is visible before sending (no version in tests).
      expect(find.text('Include app version'), findsOneWidget);
      await tapVisible(tester, find.text('Suggest an improvement'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Message'),
        'Dark mode please',
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Continue in email'));
      final mail = links.opened.single;
      expect(mail.scheme, 'mailto');
      expect(mail.path, 'support@billfern.example');
      expect(mail.queryParameters['subject'], 'Billfern: Suggestion');
      final body = mail.queryParameters['body']!;
      expect(body, startsWith('Dark mode please'));
      expect(body, isNot(contains('Netflix')));
      expect(body, isNot(contains('@')));

      await tapVisible(tester, find.text('Send feedback'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Message'),
        'Hello',
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Include app version'));
      await tapVisible(tester, find.text('Continue in email'));
      expect(links.opened.last.queryParameters['body'], 'Hello');
    });

    testWidgets('export shares the personal data file', (tester) async {
      final sharer = _Sharer();
      await pumpBillfern(
        tester,
        seed: [rsub(1, name: 'Netflix', anchor: DateTime(2026, 12, 1))],
        overrides: [dataExportSharerProvider.overrideWithValue(sharer)],
      );
      await openTab(tester, AppDestination.settings);
      await tapVisible(tester, find.text('Export my data'));
      final (fileName, json) = sharer.shared.single;
      expect(fileName, 'billfern-export-2026-11-24.json');
      expect(json, contains('Netflix'));

      sharer.outcome = ExportShareOutcome.failed;
      await tapVisible(tester, find.text('Export my data'));
      expect(
        find.text("Couldn't export your data. Try again."),
        findsOneWidget,
      );
    });
  });

  group('account deletion and membership', () {
    testWidgets("the deletion sheet says it doesn't cancel an active Pro", (
      tester,
    ) async {
      final purchases = FakePurchaseProvider()
        ..customers[PurchaseIdentity.account(
          '0a000000-0000-4000-8000-00000000000a',
        )] = activePro(
          expiresAt: DateTime.utc(2026, 12, 24),
        );
      await _pumpStore(
        tester,
        overrides: [
          purchaseProviderProvider.overrideWithValue(purchases),
          storeFamilyProvider.overrideWithValue(StoreFamily.appStore),
        ],
      );
      await _signIn(tester, 'alex@example.test');
      await tapVisible(tester, find.text('Delete account'));
      expect(find.text('Delete your account?'), findsOneWidget);
      expect(
        find.text(MembershipCopy.deletionNotice(StoreFamily.appStore)),
        findsOneWidget,
      );
      expect(find.textContaining('Google Play'), findsNothing);
      expect(find.text(MembershipCopy.manage), findsOneWidget);
    });

    testWidgets('without Pro the deletion sheet is unchanged', (tester) async {
      await _pumpStore(tester);
      await _signIn(tester, 'alex@example.test');
      await tapVisible(tester, find.text('Delete account'));
      expect(find.text('Delete your account?'), findsOneWidget);
      expect(find.textContaining("doesn't cancel Billfern Pro"), findsNothing);
    });
  });

  group('profile screen', () {
    testWidgets('the dashboard avatar opens the profile', (tester) async {
      await pumpBillfern(tester, seed: [_seed()]);
      await tester.tap(
        find.descendant(
          of: find.byType(DashboardHeader),
          matching: find.byType(ProfileAvatar),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);
    });

    testWidgets('a name personalises the dashboard and Settings', (
      tester,
    ) async {
      await pumpBillfern(tester, seed: [_seed()]);
      expect(find.text('Good morning'), findsOneWidget);
      expect(find.byKey(const ValueKey('neutral-avatar')), findsOneWidget);

      await _openProfile(tester);
      expect(
        find.text(ProfileCopy.storageNote(ProfileAccountKind.localOnly)),
        findsOneWidget,
      );
      await _typeName(tester, '  Ana   María ');
      expect(find.text('9/50'), findsOneWidget);
      await tapVisible(tester, find.text(ProfileCopy.save));
      expect(find.text(ProfileCopy.saved), findsOneWidget);
      expect(find.text('Ana María'), findsWidgets);

      await openTab(tester, AppDestination.home);
      expect(find.text('Good morning, Ana'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DashboardHeader),
          matching: find.text('AM'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('neutral-avatar')), findsNothing);

      await openTab(tester, AppDestination.settings);
      // The profile screen is still on the Settings branch; tapping the
      // active tab again returns to its root.
      await openTab(tester, AppDestination.settings);
      expect(
        find.bySemanticsLabel(
          '${ProfileCopy.settingsTitle}, Ana María, On this device',
        ),
        findsOneWidget,
      );
    });

    testWidgets('invalid names are explained and cannot be saved', (
      tester,
    ) async {
      await pumpBillfern(tester);
      await _openProfile(tester);
      await _typeName(tester, 'a' * 51);
      expect(find.text('Use 50 characters or fewer.'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel(ProfileCopy.save)),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
    });

    testWidgets('cancel restores the saved name', (tester) async {
      await pumpBillfern(tester);
      await _openProfile(tester);
      await _typeName(tester, 'Ana');
      await tapVisible(tester, find.text(ProfileCopy.save));
      await _typeName(tester, 'Somebody else');
      await tapVisible(tester, find.text(ProfileCopy.cancel));
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Ana');
      expect(find.text(ProfileCopy.cancel), findsNothing);
    });

    testWidgets('leaving with unsaved changes asks first', (tester) async {
      await pumpBillfern(tester);
      await _openProfile(tester);
      await _typeName(tester, 'Ana');
      await tapBack(tester);
      expect(find.text(ProfileCopy.discardTitle), findsOneWidget);
      await tester.tap(find.text(ProfileCopy.keepEditing));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);

      await tapBack(tester);
      await tester.tap(find.text(ProfileCopy.discard));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(ProfileCopy.noName)),
        findsOneWidget,
        reason: 'nothing was saved',
      );
    });

    testWidgets('removing the name asks first and restores the neutral '
        'greeting', (tester) async {
      await pumpBillfern(tester, seed: [_seed()]);
      await _openProfile(tester);
      await _typeName(tester, 'Ana');
      await tapVisible(tester, find.text(ProfileCopy.save));
      await tapVisible(tester, find.text(ProfileCopy.removeName));
      expect(find.text(ProfileCopy.removeTitle), findsOneWidget);
      await tester.tap(find.text(ProfileCopy.removeName).last);
      await tester.pumpAndSettle();
      expect(find.text(ProfileCopy.removed), findsOneWidget);
      await openTab(tester, AppDestination.home);
      expect(find.text('Good morning'), findsOneWidget);
    });

    testWidgets('a guest can use the profile and reach sign-in, never '
        'forced', (tester) async {
      await _pumpStore(tester);
      await _openProfile(tester);
      expect(find.text(ProfileCopy.guestTitle), findsOneWidget);
      expect(find.text(ProfileCopy.emailLabel), findsNothing);
      await _typeName(tester, 'Guest');
      await tapVisible(tester, find.text(ProfileCopy.save));
      await _settle(tester);
      expect(find.text(ProfileCopy.saved), findsOneWidget);
      await tapVisible(tester, find.text(ProfileCopy.signIn));
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('an account shows its email read-only and a local-only '
        'note; switching accounts replaces the open profile', (tester) async {
      final ui = await _pumpStore(tester);
      await _openProfile(tester);
      await _typeName(tester, 'Guest Name');
      await tapVisible(tester, find.text(ProfileCopy.save));
      await _settle(tester);

      await _signIn(tester, 'alex@example.test');
      // The account card shows the email once; the profile card never does.
      expect(find.text('alex@example.test'), findsOneWidget);
      await _openProfile(tester);
      expect(find.text('alex@example.test'), findsOneWidget);
      expect(find.text(ProfileCopy.emailNote), findsOneWidget);
      expect(
        find.text(ProfileCopy.storageNote(ProfileAccountKind.account)),
        findsOneWidget,
      );
      expect(find.text('Guest Name'), findsNothing, reason: 'never copied');

      // Unsaved typing, then the identity changes with the screen open.
      await _typeName(tester, 'Typed for Alex');
      // Started in the test zone (not runAsync): the switch queues work
      // that only advances with the pumps in _settle.
      unawaited(ui.container.read(authControllerProvider.notifier).signOut());
      await _settle(tester);
      expect(find.text(ProfileCopy.identityChanged), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Guest Name');
      expect(find.text('alex@example.test'), findsNothing);
    });

    testWidgets('a failed save keeps the typed name and explains', (
      tester,
    ) async {
      final ui = await _pumpStore(tester, failSaves: true);
      await _openProfile(tester);
      await _typeName(tester, 'Ana');
      await tapVisible(tester, find.text(ProfileCopy.save));
      await _settle(tester);
      expect(find.text(ProfileCopy.saveFailed), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Ana');

      ui.profile!.fail = false;
      await tapVisible(tester, find.text(ProfileCopy.save));
      await _settle(tester);
      expect(find.text(ProfileCopy.saved), findsOneWidget);
    });
  });

  group('layout and accessibility', () {
    for (final (name, size) in [
      ('iPhone SE', const Size(320, 568)),
      ('iPhone 13 mini', const Size(375, 812)),
    ]) {
      testWidgets('Settings and profile fit $name at large text', (
        tester,
      ) async {
        await pumpBillfern(tester, size: size, textScale: 1.35);
        await openTab(tester, AppDestination.settings);
        await tester.ensureVisible(find.text('Export my data'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _openProfile(tester);
        await _typeName(tester, 'a' * 51);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('tap targets and labels meet the guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpBillfern(tester);
      await openTab(tester, AppDestination.settings);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await _openProfile(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });
}
