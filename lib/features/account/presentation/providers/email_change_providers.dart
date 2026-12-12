import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/email_change_gateway.dart';
import '../../domain/auth_models.dart';
import 'account_providers.dart';

/// The verified email-change backend. `main` overrides it when Supabase is
/// configured; `null` (no email change) by default and in tests.
final emailChangeGatewayProvider = Provider<EmailChangeGateway?>((ref) => null);

/// Whether the email-change screen is offered. Off until the two hosted
/// Supabase settings (section 6.5) are approved and applied: then builds
/// pass `--dart-define=BILLFERN_EMAIL_CHANGE=true`.
final emailChangeEnabledProvider = Provider<bool>(
  (ref) =>
      const bool.fromEnvironment('BILLFERN_EMAIL_CHANGE') &&
      ref.watch(emailSignInEnabledProvider) &&
      ref.watch(emailChangeGatewayProvider) != null,
);

enum EmailChangePhase {
  /// Nothing requested yet.
  idle,

  /// Supabase sent codes; waiting for them.
  codesSent,

  /// Supabase confirmed the new email.
  completed,
}

@immutable
class EmailChangeState {
  const EmailChangeState({
    this.phase = EmailChangePhase.idle,
    this.newEmail,
    this.currentEmail,
    this.currentConfirmed = false,
    this.newConfirmed = false,
    this.busy = false,
    this.error,
    this.notice,
  });

  final EmailChangePhase phase;
  final String? newEmail;

  /// The sign-in email when the change was requested.
  final String? currentEmail;

  /// Which addresses' codes Supabase accepted (secure email change asks
  /// for both; the email changes only after the last one).
  final bool currentConfirmed;
  final bool newConfirmed;
  final bool busy;
  final AuthFailureKind? error;

  /// A neutral message (code resent, account changed).
  final String? notice;

  EmailChangeState copyWith({
    EmailChangePhase? phase,
    bool? currentConfirmed,
    bool? newConfirmed,
    bool? busy,
    AuthFailureKind? error,
    String? notice,
  }) => EmailChangeState(
    phase: phase ?? this.phase,
    newEmail: newEmail,
    currentEmail: currentEmail,
    currentConfirmed: currentConfirmed ?? this.currentConfirmed,
    newConfirmed: newConfirmed ?? this.newConfirmed,
    busy: busy ?? this.busy,
    error: error,
    notice: notice,
  );
}

/// One verified email change for the signed-in account.
///
/// - Rebuilt (and reset) whenever the account changes: a step started for
///   one account is never completed or shown for another (generation and
///   account id are checked after every request).
/// - The account's email in the app changes only after Supabase returns a
///   session whose user has the new email
///   ([AuthController.accountUpdated]); nothing is changed locally before.
/// - "Cancel" forgets the pending change on this device; Supabase's codes
///   simply expire and the current email stays.
class EmailChangeController extends Notifier<EmailChangeState> {
  int _generation = 0;
  String? _userId;

  static const String changedNotice =
      'Your account changed, so the email change was stopped.';
  static const String resentNotice = 'We sent new codes.';

  @override
  EmailChangeState build() {
    final account = ref.watch(currentAccountProvider.select((u) => u?.id));
    final hadAccount = _userId != null;
    _userId = account;
    _generation++;
    return EmailChangeState(
      notice: hadAccount && account != null ? changedNotice : null,
    );
  }

  EmailChangeGateway? get _gateway => ref.read(emailChangeGatewayProvider);

  bool _current(int generation, String userId) =>
      ref.mounted &&
      generation == _generation &&
      ref.read(currentAccountProvider)?.id == userId;

  /// Starts changing the email to [raw].
  Future<void> request(String raw) async {
    final gateway = _gateway;
    final user = ref.read(currentAccountProvider);
    if (gateway == null || user == null || state.busy) return;
    final email = raw.trim();
    if (!isPlausibleEmail(email)) {
      state = state.copyWith(error: AuthFailureKind.invalidEmail);
      return;
    }
    if (email.toLowerCase() == user.email.toLowerCase()) {
      state = state.copyWith(error: AuthFailureKind.sameEmail);
      return;
    }
    final generation = _generation;
    state = state.copyWith(busy: true);
    try {
      await gateway.request(user.id, email);
      if (!_current(generation, user.id)) return;
      state = EmailChangeState(
        phase: EmailChangePhase.codesSent,
        newEmail: email,
        currentEmail: user.email,
      );
    } on AuthFailure catch (failure) {
      if (_current(generation, user.id)) {
        state = state.copyWith(busy: false, error: failure.kind);
      }
    } on Object {
      if (_current(generation, user.id)) {
        state = state.copyWith(busy: false, error: AuthFailureKind.unknown);
      }
    }
  }

  /// Checks [code] sent to the current ([toNewEmail] false) or the new
  /// address.
  Future<void> verify(String code, {required bool toNewEmail}) async {
    final gateway = _gateway;
    final user = ref.read(currentAccountProvider);
    final newEmail = state.newEmail;
    final currentEmail = state.currentEmail;
    if (gateway == null ||
        user == null ||
        newEmail == null ||
        currentEmail == null ||
        state.busy ||
        state.phase != EmailChangePhase.codesSent) {
      return;
    }
    final normalized = OtpCode.normalize(code);
    if (!OtpCode.isPlausible(normalized)) {
      state = state.copyWith(error: AuthFailureKind.invalidCode);
      return;
    }
    final generation = _generation;
    state = state.copyWith(busy: true);
    try {
      final step = await gateway.verify(
        user.id,
        address: toNewEmail ? newEmail : currentEmail,
        code: normalized,
        newEmail: newEmail,
      );
      if (!_current(generation, user.id)) return;
      switch (step) {
        case EmailChangeAwaitingOther():
          state = state.copyWith(
            busy: false,
            currentConfirmed: state.currentConfirmed || !toNewEmail,
            newConfirmed: state.newConfirmed || toNewEmail,
          );
        case EmailChangeCompleted(user: final updated):
          if (updated.id != user.id) return;
          ref.read(authControllerProvider.notifier).accountUpdated(updated);
          state = state.copyWith(
            phase: EmailChangePhase.completed,
            busy: false,
            currentConfirmed: true,
            newConfirmed: true,
          );
      }
    } on AuthFailure catch (failure) {
      if (_current(generation, user.id)) {
        state = state.copyWith(busy: false, error: failure.kind);
      }
    } on Object {
      if (_current(generation, user.id)) {
        state = state.copyWith(busy: false, error: AuthFailureKind.unknown);
      }
    }
  }

  /// Asks Supabase to send the codes again.
  Future<void> resend() async {
    final gateway = _gateway;
    final user = ref.read(currentAccountProvider);
    final newEmail = state.newEmail;
    if (gateway == null || user == null || newEmail == null || state.busy) {
      return;
    }
    final generation = _generation;
    state = state.copyWith(busy: true);
    try {
      await gateway.resend(user.id, newEmail);
      if (_current(generation, user.id)) {
        state = state.copyWith(busy: false, notice: resentNotice);
      }
    } on AuthFailure catch (failure) {
      if (_current(generation, user.id)) {
        state = state.copyWith(busy: false, error: failure.kind);
      }
    } on Object {
      if (_current(generation, user.id)) {
        state = state.copyWith(busy: false, error: AuthFailureKind.unknown);
      }
    }
  }

  /// Forgets the pending change on this device (the current email stays).
  void cancel() {
    _generation++;
    state = const EmailChangeState();
  }
}

final emailChangeProvider =
    NotifierProvider<EmailChangeController, EmailChangeState>(
      EmailChangeController.new,
    );
