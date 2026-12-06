import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/choice_pill.dart';
import '../../../../shared/widgets/settings_toggle_row.dart';
import '../../../account/presentation/widgets/account_scaffold.dart';
import '../../domain/feedback_message.dart';
import '../providers/support_providers.dart';

/// Opens the feedback composer. Only offered when a support email is
/// configured (`BILLFERN_SUPPORT_EMAIL`).
Future<void> showFeedbackSheet(BuildContext context, {required String email}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => FeedbackSheet(email: email),
  );
}

/// Composes feedback in the user's own mail app. Billfern sends nothing
/// itself and attaches nothing automatically: only the typed message and,
/// if left on, the visible app version and platform line.
class FeedbackSheet extends ConsumerStatefulWidget {
  const FeedbackSheet({required this.email, super.key});

  final String email;

  @override
  ConsumerState<FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends ConsumerState<FeedbackSheet> {
  final _message = TextEditingController();
  FeedbackKind _kind = FeedbackKind.problem;
  bool _includeDetails = true;
  bool _opening = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  String get _details {
    final version = ref.watch(appVersionProvider).value;
    return FeedbackMessage.technicalLine(
      appVersion: version?.label,
      platform: ref.watch(platformNameProvider),
    );
  }

  Future<void> _send(String details) async {
    setState(() {
      _opening = true;
      _error = null;
    });
    final uri = FeedbackMessage.mailto(
      widget.email,
      kind: _kind,
      message: _message.text,
      technicalDetails: _includeDetails ? details : null,
    );
    final opened = await ref.read(linkOpenerProvider).open(uri);
    if (!mounted) return;
    if (opened) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _opening = false;
        _error =
            "Couldn't open an email app. You can write to ${widget.email} "
            'instead.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final length = _message.text.characters.length;
    final tooLong = length > FeedbackMessage.maxLength;
    final canSend = _message.text.trim().isNotEmpty && !tooLong && !_opening;
    final error = _error;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          0,
          AppSpacing.screenHorizontal,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              child: Text('Send feedback', style: AppTypography.sectionTitle),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Your message opens in your email app, and nothing is sent '
              'until you send it there. Billfern never attaches your '
              'subscriptions, amounts or account details.',
              style: AppTypography.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final kind in FeedbackKind.values)
                  ChoicePill(
                    label: kind.label,
                    selected: kind == _kind,
                    onSelected: () => setState(() => _kind = kind),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _message,
              minLines: 4,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              style: AppTypography.bodyMedium,
              decoration: InputDecoration(
                labelText: 'Message',
                alignLabelWithHint: true,
                labelStyle: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textMuted,
                ),
                errorText: tooLong
                    ? 'Use ${FeedbackMessage.maxLength} characters or fewer.'
                    : null,
                counterText: '$length/${FeedbackMessage.maxLength}',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SettingsToggleRow(
              title: 'Include app version',
              caption: details,
              value: _includeDetails,
              onChanged: (value) => setState(() => _includeDetails = value),
            ),
            if (error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              FormErrorText(error),
            ],
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'Continue in email',
              isLoading: _opening,
              onPressed: canSend ? () => _send(details) : null,
            ),
            const SizedBox(height: AppSpacing.xs),
            SecondaryButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
