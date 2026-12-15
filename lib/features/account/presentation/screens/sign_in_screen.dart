import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/router/back_navigation.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../domain/auth_models.dart';
import '../../../profile/presentation/providers/profile_providers.dart';
import '../finish_sign_in.dart';
import '../providers/account_providers.dart';
import '../widgets/account_scaffold.dart';
import '../widgets/apple_sign_in_button.dart';

/// Create an account or sign in: with Apple, or with an emailed one-time
/// code where that is enabled.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.createAccount = false, this.returnTo});

  /// Whether new accounts may be created for unknown emails.
  final bool createAccount;

  /// Where to go after signing in (defaults to Home).
  final String? returnTo;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  late bool _create = widget.createAccount;
  bool _sending = false;
  bool _signingIn = false;
  String? _error;

  bool get _busy => _sending || _signingIn;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    if (!isPlausibleEmail(email)) {
      setState(() => _error = AuthFailureKind.invalidEmail.message);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .requestCode(email, createAccount: _create);
      if (!mounted) return;
      context.push(
        AppRoutes.verifyEmail,
        extra: VerifyEmailArgs(
          email: email,
          createAccount: _create,
          returnTo: widget.returnTo,
        ),
      );
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _continueWithApple() async {
    setState(() {
      _signingIn = true;
      _error = null;
    });
    try {
      final signIn = await ref
          .read(authControllerProvider.notifier)
          .signInWithApple();
      if (signIn == null || !mounted) return;
      await _keepNewName(signIn.newName);
      if (!mounted) return;
      await finishSignIn(context, ref, returnTo: widget.returnTo);
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  /// Apple shares a name only once; it never replaces an existing one.
  Future<void> _keepNewName(String? name) async {
    if (name == null || ref.read(profileProvider).displayName != null) return;
    await ref.read(profileProvider.notifier).save(name);
  }

  void _back() => context.popOrGo('/');

  @override
  Widget build(BuildContext context) {
    final repository = ref.watch(authRepositoryProvider);
    final withApple = repository.supportsAppleSignIn;
    final withEmail =
        repository.isConfigured && ref.watch(emailSignInEnabledProvider);
    final error = _error;

    return AccountScaffold(
      title: _create ? 'Create account' : 'Sign in',
      icon: _create ? LucideIcons.userPlus : LucideIcons.logIn,
      onBack: _back,
      heading: _create ? 'Back up and sync' : 'Welcome back',
      message: _create
          ? 'An account backs up your subscriptions and keeps them in sync '
                'across your devices. Billfern works fully without one.'
          : 'Sign in to sync your subscriptions with this device.',
      children: [
        if (!withApple && !withEmail)
          FormErrorText(AuthFailureKind.notConfigured.message),
        if (error != null) ...[
          FormErrorText(error),
          const SizedBox(height: AppSpacing.md),
        ],
        if (withApple) ...[
          AppleSignInButton(onPressed: _busy ? null : _continueWithApple),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'New here? This also creates your account. You can hide your '
            'email address from Billfern.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
        if (withApple && withEmail) const SizedBox(height: AppSpacing.xl),
        if (withEmail) ..._emailForm(),
      ],
    );
  }

  List<Widget> _emailForm() => [
    TextField(
      controller: _email,
      enabled: !_busy,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      autocorrect: false,
      textInputAction: TextInputAction.send,
      onSubmitted: (_) => _submit(),
      style: AppTypography.bodyMedium,
      decoration: InputDecoration(
        labelText: 'Email',
        labelStyle: AppTypography.bodyMedium.copyWith(
          color: AppColors.textMuted,
        ),
        hintText: 'you@example.com',
      ),
    ),
    const SizedBox(height: AppSpacing.lg),
    PrimaryButton(
      label: 'Email me a code',
      icon: LucideIcons.mail,
      isLoading: _sending,
      onPressed: _busy ? null : _submit,
    ),
    const SizedBox(height: AppSpacing.sm),
    Text(
      "We'll send a verification code to your email. No password needed.",
      textAlign: TextAlign.center,
      style: AppTypography.caption,
    ),
    const SizedBox(height: AppSpacing.md),
    LinkButton(
      label: _create
          ? 'Already have an account? Sign in'
          : 'New to Billfern? Create an account',
      onPressed: _busy
          ? null
          : () => setState(() {
              _create = !_create;
              _error = null;
            }),
    ),
  ];
}

/// Arguments for [AppRoutes.verifyEmail].
class VerifyEmailArgs {
  const VerifyEmailArgs({
    required this.email,
    required this.createAccount,
    this.returnTo,
  });

  final String email;
  final bool createAccount;
  final String? returnTo;
}
