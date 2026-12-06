import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../providers/account_providers.dart';
import '../providers/email_change_providers.dart';
import '../widgets/account_scaffold.dart';

/// Changes the sign-in email with Supabase's verified, passwordless flow
/// (`/settings/profile/email`; offered only when `emailChangeEnabledProvider`
/// is true). The email shown in Billfern changes only after Supabase
/// confirms it.
class EmailChangeScreen extends ConsumerStatefulWidget {
  const EmailChangeScreen({super.key});

  @override
  ConsumerState<EmailChangeScreen> createState() => _EmailChangeScreenState();
}

class _EmailChangeScreenState extends ConsumerState<EmailChangeScreen> {
  final _email = TextEditingController();
  final _currentCode = TextEditingController();
  final _newCode = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _currentCode.dispose();
    _newCode.dispose();
    super.dispose();
  }

  void _back() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.profile);

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(currentAccountProvider);
    final state = ref.watch(emailChangeProvider);
    final controller = ref.read(emailChangeProvider.notifier);
    final error = state.error?.message;

    if (account == null) {
      return AccountScaffold(
        title: 'Change email',
        icon: LucideIcons.mail,
        onBack: _back,
        heading: 'Sign in first',
        message: 'Sign in to the account whose email you want to change.',
        children: [SecondaryButton(label: 'Back', onPressed: _back)],
      );
    }

    return switch (state.phase) {
      EmailChangePhase.idle => AccountScaffold(
        title: 'Change email',
        icon: LucideIcons.mail,
        onBack: _back,
        heading: 'Change your sign-in email',
        message:
            'Your sign-in email is ${account.email}. We send a code to your '
            'current and your new address; your email changes only after '
            'both are confirmed.',
        children: [
          TextField(
            controller: _email,
            enabled: !state.busy,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => controller.request(_email.text),
            decoration: const InputDecoration(labelText: 'New email'),
          ),
          if (state.notice case final notice?) ...[
            const SizedBox(height: AppSpacing.sm),
            _Notice(notice),
          ],
          if (error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            FormErrorText(error),
          ],
          const SizedBox(height: AppSpacing.lg),
          PrimaryButton(
            label: 'Send codes',
            icon: LucideIcons.send,
            isLoading: state.busy,
            onPressed: state.busy
                ? null
                : () => controller.request(_email.text),
          ),
        ],
      ),
      EmailChangePhase.codesSent => AccountScaffold(
        title: 'Change email',
        icon: LucideIcons.mailCheck,
        onBack: _back,
        heading: 'Check both inboxes',
        message:
            'Enter the codes we sent to ${state.currentEmail} and '
            '${state.newEmail}. Codes expire after a short time.',
        children: [
          _CodeRow(
            label: 'Code sent to ${state.currentEmail}',
            controller: _currentCode,
            confirmed: state.currentConfirmed,
            busy: state.busy,
            onVerify: () =>
                controller.verify(_currentCode.text, toNewEmail: false),
          ),
          const SizedBox(height: AppSpacing.md),
          _CodeRow(
            label: 'Code sent to ${state.newEmail}',
            controller: _newCode,
            confirmed: state.newConfirmed,
            busy: state.busy,
            onVerify: () => controller.verify(_newCode.text, toNewEmail: true),
          ),
          if (state.notice case final notice?) ...[
            const SizedBox(height: AppSpacing.sm),
            _Notice(notice),
          ],
          if (error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            FormErrorText(error),
          ],
          const SizedBox(height: AppSpacing.md),
          LinkButton(
            label: 'Send the codes again',
            onPressed: state.busy ? null : controller.resend,
          ),
          SecondaryButton(
            label: 'Cancel email change',
            onPressed: state.busy
                ? null
                : () {
                    controller.cancel();
                    _back();
                  },
          ),
        ],
      ),
      EmailChangePhase.completed => AccountScaffold(
        title: 'Change email',
        icon: LucideIcons.check,
        onBack: _back,
        heading: 'Email changed',
        message: 'Your sign-in email is now ${account.email}.',
        children: [
          PrimaryButton(
            label: 'Done',
            onPressed: () {
              controller.cancel();
              _back();
            },
          ),
        ],
      ),
    };
  }
}

class _CodeRow extends StatelessWidget {
  const _CodeRow({
    required this.label,
    required this.controller,
    required this.confirmed,
    required this.busy,
    required this.onVerify,
  });

  final String label;
  final TextEditingController controller;
  final bool confirmed;
  final bool busy;
  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    if (confirmed) {
      return Semantics(
        container: true,
        label: '$label, confirmed',
        excludeSemantics: true,
        child: Row(
          children: [
            const Icon(
              LucideIcons.circleCheck,
              size: AppSizes.iconSm,
              color: AppColors.successStrong,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text('$label · confirmed', style: AppTypography.bodySmall),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: controller,
          enabled: !busy,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => onVerify(),
          decoration: InputDecoration(labelText: label),
        ),
        const SizedBox(height: AppSpacing.xs),
        SecondaryButton(label: 'Verify', onPressed: busy ? null : onVerify),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Text(message, style: AppTypography.bodySmall),
  );
}
