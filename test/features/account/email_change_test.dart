// Email change (Phase 8 M3, specification 6.5). Mocked: the Supabase
// gateway is a fake; the hosted "Secure email change" setting and the
// code template are not exercised here.
import 'dart:async';

import 'package:billfern/app.dart';
import 'package:billfern/core/router/app_router.dart';
import 'package:billfern/features/account/data/email_change_gateway.dart';
import 'package:billfern/features/account/domain/auth_models.dart';
import 'package:billfern/features/account/presentation/providers/account_providers.dart';
import 'package:billfern/features/account/presentation/providers/email_change_providers.dart';
import 'package:billfern/features/account/presentation/screens/email_change_screen.dart';
import 'package:billfern/features/sync/presentation/providers/sync_providers.dart';
import 'package:billfern/shared/data/local_store.dart';
import 'package:billfern/shared/providers/clock_provider.dart';
import 'package:billfern/shared/providers/currency_providers.dart';
import 'package:billfern/shared/providers/local_store_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixed_clock.dart';

const String _alexId = '0a000000-0000-4000-8000-00000000000a';
final DateTime _now = DateTime.utc(2026, 11, 24, 9);

/// Supabase's secure email change: both addresses get a code, and the
/// email changes only after both are accepted.
class FakeEmailChangeGateway implements EmailChangeGateway {
  final List<String> log = [];
  String currentCode = '11111111';
  String newCode = '22222222';
  final Set<String> confirmed = {};
  AuthFailureKind? failRequest;
  AuthFailureKind? failVerify;
  AuthFailureKind? failResend;
  Completer<void>? hold;
  String? session = _alexId;
  String? _pendingFor;

  void _check(String userId) {
    if (session != userId) {
      throw const AuthFailure(AuthFailureKind.sessionExpired);
    }
  }

  @override
  Future<void> request(String userId, String newEmail) async {
    log.add('request:$newEmail');
    if (hold case final h?) await h.future;
    _check(userId);
    if (failRequest case final kind?) throw AuthFailure(kind);
    _pendingFor = newEmail;
    confirmed.clear();
  }

  @override
  Future<EmailChangeStep> verify(
    String userId, {
    required String address,
    required String code,
    required String newEmail,
  }) async {
    log.add('verify:$address:$code');
    if (hold case final h?) await h.future;
    _check(userId);
    if (failVerify case final kind?) throw AuthFailure(kind);
    final isNew = address == newEmail;
    if (_pendingFor != newEmail || code != (isNew ? newCode : currentCode)) {
      throw const AuthFailure(AuthFailureKind.invalidCode);
    }
    confirmed.add(isNew ? 'new' : 'current');
    if (confirmed.length < 2) return const EmailChangeAwaitingOther();
    return EmailChangeCompleted(AccountUser(id: userId, email: newEmail));
  }

  @override
  Future<void> resend(String userId, String newEmail) async {
    log.add('resend:$newEmail');
    _check(userId);
    if (failResend case final kind?) throw AuthFailure(kind);
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await pumpEventQueue(times: 50);
  }
}

class _H {
  _H(this.container, this.gateway);

  final ProviderContainer container;
  final FakeEmailChangeGateway gateway;

  EmailChangeState get state => container.read(emailChangeProvider);
  EmailChangeController get controller =>
      container.read(emailChangeProvider.notifier);
  AuthController get auth => container.read(authControllerProvider.notifier);
  AccountUser? get account => container.read(currentAccountProvider);

  Future<void> signIn(String email) async {
    await auth.requestCode(email, createAccount: false);
    await auth.verifyCode(email, '123456');
    await _settle();
  }
}

Future<_H> _harness({bool signedIn = true}) async {
  final opener = memoryOpener(clock: () => _now);
  final guest = await opener.open(LocalIdentity.guest);
  final gateway = FakeEmailChangeGateway();
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => _now),
      deviceLocaleProvider.overrideWithValue(const Locale('en', 'US')),
      ...preferenceOverrides(),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      localStoreOpenerProvider.overrideWithValue(opener),
      initialLocalStoreProvider.overrideWithValue(guest),
      connectivitySignalProvider.overrideWithValue(FakeConnectivity()),
      emailChangeGatewayProvider.overrideWithValue(gateway),
    ],
  );
  addTearDown(container.dispose);
  container.listen(emailChangeProvider, (_, _) {});
  final h = _H(container, gateway);
  if (signedIn) await h.signIn('alex@example.test');
  return h;
}

void main() {
  group('request', () {
    test('an invalid address is refused before any request', () async {
      final h = await _harness();
      await h.controller.request('not-an-email');
      expect(h.state.error, AuthFailureKind.invalidEmail);
      expect(h.gateway.log, isEmpty);
    });

    test('the current address is refused', () async {
      final h = await _harness();
      await h.controller.request(' ALEX@example.test ');
      expect(h.state.error, AuthFailureKind.sameEmail);
      expect(h.gateway.log, isEmpty);
    });

    test('an address in use by another account is reported', () async {
      final h = await _harness();
      h.gateway.failRequest = AuthFailureKind.emailInUse;
      await h.controller.request('blair@example.test');
      expect(h.state.phase, EmailChangePhase.idle);
      expect(h.state.error, AuthFailureKind.emailInUse);
      expect(h.state.error!.message, contains('Another account'));
    });

    test('a network failure keeps the current email', () async {
      final h = await _harness();
      h.gateway.failRequest = AuthFailureKind.offline;
      await h.controller.request('new@example.test');
      expect(h.state.error, AuthFailureKind.offline);
      expect(h.account!.email, 'alex@example.test');
    });

    test('a sent request waits for both codes', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      expect(h.state.phase, EmailChangePhase.codesSent);
      expect(h.state.newEmail, 'new@example.test');
      expect(h.state.currentEmail, 'alex@example.test');
      expect(h.account!.email, 'alex@example.test');
    });

    test('nothing happens without an account', () async {
      final h = await _harness(signedIn: false);
      await h.controller.request('new@example.test');
      expect(h.gateway.log, isEmpty);
      expect(h.state.phase, EmailChangePhase.idle);
    });
  });

  group('verify', () {
    test('the email changes only after both codes are accepted', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      await h.controller.verify('1111-1111', toNewEmail: false);
      expect(h.state.currentConfirmed, isTrue);
      expect(h.state.newConfirmed, isFalse);
      expect(h.state.phase, EmailChangePhase.codesSent);
      expect(h.account!.email, 'alex@example.test', reason: 'one of two');

      await h.controller.verify('22222222', toNewEmail: true);
      expect(h.state.phase, EmailChangePhase.completed);
      expect(
        h.account,
        const AccountUser(id: _alexId, email: 'new@example.test'),
      );
    });

    test('a wrong or expired code is reported and can be retried', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      await h.controller.verify('99999999', toNewEmail: true);
      expect(h.state.error, AuthFailureKind.invalidCode);
      expect(h.state.newConfirmed, isFalse);
      h.gateway.failVerify = AuthFailureKind.invalidCode;
      await h.controller.verify('22222222', toNewEmail: true);
      expect(h.state.error, AuthFailureKind.invalidCode);
      h.gateway.failVerify = null;
      await h.controller.verify('22222222', toNewEmail: true);
      expect(h.state.newConfirmed, isTrue);
      expect(h.state.error, isNull);
    });

    test('an implausible code is refused locally', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      h.gateway.log.clear();
      await h.controller.verify('12', toNewEmail: true);
      expect(h.state.error, AuthFailureKind.invalidCode);
      expect(h.gateway.log, isEmpty);
    });

    test('an ended session is reported and nothing changes', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      h.gateway.session = null;
      await h.controller.verify('22222222', toNewEmail: true);
      expect(h.state.error, AuthFailureKind.sessionExpired);
      expect(h.account!.email, 'alex@example.test');
    });
  });

  group('resend and cancel', () {
    test('resend reports success and rate limits', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      await h.controller.resend();
      expect(h.state.notice, EmailChangeController.resentNotice);
      h.gateway.failResend = AuthFailureKind.rateLimited;
      await h.controller.resend();
      expect(h.state.error, AuthFailureKind.rateLimited);
      expect(h.state.phase, EmailChangePhase.codesSent);
    });

    test('cancel forgets the change; the current email stays', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      h.controller.cancel();
      expect(h.state.phase, EmailChangePhase.idle);
      await h.controller.verify('22222222', toNewEmail: true);
      expect(h.gateway.log.where((e) => e.startsWith('verify')), isEmpty);
      expect(h.account!.email, 'alex@example.test');
    });
  });

  group('account changes', () {
    test('a pending change is dropped when the account changes', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      await h.auth.signOut();
      await _settle();
      expect(h.state.phase, EmailChangePhase.idle);
      await h.signIn('blair@example.test');
      expect(h.state.phase, EmailChangePhase.idle);
      expect(h.state.newEmail, isNull);
    });

    test('an answer that arrives after sign-out is never applied', () async {
      final h = await _harness();
      await h.controller.request('new@example.test');
      h.gateway.hold = Completer();
      final pending = h.controller.verify('11111111', toNewEmail: false);
      await _settle();
      await h.auth.signOut();
      await _settle();
      h.gateway.hold!.complete();
      await pending;
      expect(h.state.phase, EmailChangePhase.idle);
      expect(h.account, isNull);
    });

    test('a confirmation for another account is ignored', () {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(
              currentUser: const AccountUser(
                id: _alexId,
                email: 'alex@example.test',
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final auth = container.read(authControllerProvider.notifier);
      final before = container.read(authControllerProvider);
      auth.accountUpdated(
        const AccountUser(id: 'someone-else', email: 'x@example.test'),
      );
      expect(container.read(authControllerProvider), before);
    });
  });

  testWidgets('the screen walks through both codes', (tester) async {
    final opener = memoryOpener(clock: () => fixedNow);
    // A restored session: the account's own file is the initial store,
    // as `main` opens it.
    final account = (await tester.runAsync(
      () => opener.open(LocalIdentity.account(_alexId)),
    ))!;
    final gateway = FakeEmailChangeGateway();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...baseTestOverrides,
          ...preferenceOverrides(),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(
              currentUser: const AccountUser(
                id: _alexId,
                email: 'alex@example.test',
              ),
            ),
          ),
          localStoreOpenerProvider.overrideWithValue(opener),
          initialLocalStoreProvider.overrideWithValue(account),
          emailChangeGatewayProvider.overrideWithValue(gateway),
        ],
        child: const BillfernApp(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BillfernApp)),
    );
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
      }
    }

    await settle();
    expect(container.read(currentAccountProvider)?.id, _alexId);
    container.read(appRouterProvider).push(AppRoutes.emailChange);
    await settle();
    expect(find.byType(EmailChangeScreen), findsOneWidget);
    expect(find.text('Change your sign-in email'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'new@example.test');
    await tester.ensureVisible(find.text('Send codes'));
    await tester.tap(find.text('Send codes'));
    await settle();
    expect(find.text('Check both inboxes'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '11111111');
    await tester.ensureVisible(find.text('Verify').first);
    await tester.tap(find.text('Verify').first);
    await settle();
    expect(container.read(currentAccountProvider)!.email, 'alex@example.test');

    await tester.enterText(find.byType(TextField).last, '22222222');
    await tester.ensureVisible(find.text('Verify').last);
    await tester.tap(find.text('Verify').last);
    await settle();
    expect(find.text('Email changed'), findsOneWidget);
    expect(container.read(currentAccountProvider)!.email, 'new@example.test');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
