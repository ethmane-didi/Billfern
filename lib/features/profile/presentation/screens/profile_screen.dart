import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/router/back_navigation.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/confirmation_sheet.dart';
import '../../../../shared/widgets/profile_avatar.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/status_message.dart';
import '../../../account/domain/auth_models.dart';
import '../../../account/presentation/providers/email_change_providers.dart';
import '../../../account/presentation/widgets/account_scaffold.dart';
import '../../domain/display_name.dart';
import '../../domain/user_profile.dart';
import '../profile_copy.dart';
import '../providers/profile_providers.dart';

/// Settings → Personal profile (`/settings/profile`): the optional display
/// name (saved on this device for the active identity), the account status
/// and the read-only sign-in email. No email change, password or photo.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late final TextEditingController _name;
  bool _saving = false;
  bool _leaving = false;
  String? _failure;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: ref.read(profileProvider).displayName ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? get _savedName => ref.read(profileProvider).displayName;

  DisplayNameCheck get _check => DisplayName.check(_name.text);

  bool get _dirty {
    final check = _check;
    if (!check.isValid) return true;
    return check.value != _savedName;
  }

  void _resetField({String? notice, bool keepNotice = false}) {
    void reset() {
      if (!mounted) return;
      _name.text = _savedName ?? '';
      setState(() {
        _failure = null;
        if (!keepNotice) _notice = notice;
      });
    }

    // Provider listeners can fire while another widget builds.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => reset());
    } else {
      reset();
    }
  }

  Future<void> _save() async {
    final check = _check;
    if (!check.isValid || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _failure = null;
      _notice = null;
    });
    final removing = check.value == null;
    final result = await ref.read(profileProvider.notifier).save(_name.text);
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case ProfileSaveResult.saved || ProfileSaveResult.unchanged:
        // Show the stored (normalized) form.
        _name.text = _savedName ?? '';
        showStatusMessage(
          context,
          removing ? ProfileCopy.removed : ProfileCopy.saved,
        );
      case ProfileSaveResult.failed:
        setState(() => _failure = ProfileCopy.saveFailed);
      case ProfileSaveResult.stale:
        _resetField(notice: ProfileCopy.staleSave);
      case ProfileSaveResult.invalid:
        setState(() {});
    }
  }

  Future<void> _remove() async {
    final confirmed = await showConfirmationSheet(
      context,
      title: ProfileCopy.removeTitle,
      message: ProfileCopy.removeMessage,
      confirmLabel: ProfileCopy.removeName,
    );
    if (!confirmed || !mounted) return;
    _name.text = '';
    await _save();
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    final discard = await showConfirmationSheet(
      context,
      title: ProfileCopy.discardTitle,
      message: ProfileCopy.discardMessage,
      confirmLabel: ProfileCopy.discard,
      cancelLabel: ProfileCopy.keepEditing,
    );
    return discard;
  }

  Future<void> _leave() async {
    if (_leaving || !await _confirmDiscard() || !mounted) return;
    // Let PopScope allow the pop before popping.
    setState(() => _leaving = true);
    await SchedulerBinding.instance.endOfFrame;
    if (!mounted) return;
    context.popOrGo(AppDestination.settings.path);
  }

  @override
  Widget build(BuildContext context) {
    // Another identity (sign-in, sign-out, deletion, erase) replaces the
    // field with that identity's own name; nothing typed for the previous
    // identity is kept or saved.
    ref.listen(activeLocalStoreProvider, (previous, next) {
      if (identical(previous, next)) return;
      _resetField(notice: ProfileCopy.identityChanged);
    });
    ref.listen(profileProvider, (previous, next) {
      // A save from elsewhere (or a reload) while the field is untouched.
      if (previous?.displayName != next.displayName && !_saving) {
        final typed = DisplayName.check(_name.text).value;
        if (typed == previous?.displayName) _resetField(keepNotice: true);
      }
    });

    final profile = ref.watch(currentProfileProvider);
    final saved = ref.watch(profileProvider).displayName;
    final check = _check;
    final dirty = _dirty;
    final error = ProfileCopy.error(check.error);
    final preview = check.isValid
        ? DisplayName.initials(check.value)
        : profile.initials;
    final bottomInset =
        MediaQuery.paddingOf(context).bottom +
        MediaQuery.viewInsetsOf(context).bottom;
    final notice = _notice;
    final failure = _failure;

    return PopScope(
      canPop: !dirty || _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: SafeArea(
        bottom: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            AppSpacing.screenHorizontal,
            AppSpacing.xs,
            AppSpacing.screenHorizontal,
            bottomInset + AppSpacing.xl,
          ),
          children: [
            ScreenHeader(title: ProfileCopy.title, onBack: _leave),
            const SizedBox(height: AppSpacing.xl),
            _ProfileHeader(
              initials: preview,
              name: saved,
              status: ProfileCopy.kind(profile.kind),
            ),
            if (notice != null) ...[
              const SizedBox(height: AppSpacing.md),
              _Notice(notice),
            ],
            const SizedBox(height: AppSpacing.lg),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _name,
                    enabled: !_saving,
                    textCapitalization: TextCapitalization.words,
                    autocorrect: false,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() => _failure = null),
                    onSubmitted: (_) {
                      if (_dirty && _check.isValid) _save();
                    },
                    style: AppTypography.bodyMedium,
                    decoration: InputDecoration(
                      labelText: ProfileCopy.nameLabel,
                      labelStyle: AppTypography.bodyMedium.copyWith(
                        color: AppColors.textMuted,
                      ),
                      floatingLabelStyle: AppTypography.labelMedium.copyWith(
                        color: AppColors.textPrimary,
                      ),
                      errorText: error,
                      errorMaxLines: 2,
                      counterText: ProfileCopy.counter(
                        (check.value ?? _name.text.trim()).characters.length,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(ProfileCopy.nameHelp, style: AppTypography.caption),
                  if (failure != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    FormErrorText(failure),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  PrimaryButton(
                    label: ProfileCopy.save,
                    isLoading: _saving,
                    onPressed: dirty && check.isValid && !_saving
                        ? _save
                        : null,
                  ),
                  if (dirty && !_saving) ...[
                    const SizedBox(height: AppSpacing.xs),
                    SecondaryButton(
                      label: ProfileCopy.cancel,
                      onPressed: () => _resetField(),
                    ),
                  ],
                  if (saved != null && !dirty && !_saving) ...[
                    const SizedBox(height: AppSpacing.xs),
                    LinkButton(
                      label: ProfileCopy.removeName,
                      onPressed: _remove,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ExcludeSemantics(
                        child: Icon(
                          LucideIcons.smartphone,
                          size: AppSizes.iconSm,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            ProfileCopy.storageNote(
                              profile.kind,
                              ref.watch(profileSyncStatusProvider),
                            ),
                            style: AppTypography.caption,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _AccountCard(
              profile: profile,
              emailChange: ref.watch(emailChangeEnabledProvider),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.initials,
    required this.name,
    required this.status,
  });

  final String? initials;
  final String? name;
  final String status;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '${name ?? ProfileCopy.noName}, $status',
      excludeSemantics: true,
      child: Row(
        children: [
          ProfileAvatar(initials: initials, size: AppSizes.avatarLarge),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name ?? ProfileCopy.noName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  status,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: AppCard(
        color: AppColors.lavender,
        shadows: AppShadows.none,
        padding: const EdgeInsets.all(AppSpacing.md),
        borderRadius: AppRadius.lgAll,
        child: Text(message, style: AppTypography.bodySmall),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.profile, this.emailChange = false});

  final UserProfile profile;

  /// Whether the verified email change is offered (M3, off until the
  /// hosted Supabase settings are approved).
  final bool emailChange;

  @override
  Widget build(BuildContext context) {
    final email = profile.email;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: switch (profile.kind) {
          ProfileAccountKind.account => [
            Text(ProfileCopy.emailLabel, style: AppTypography.labelSmall),
            const SizedBox(height: AppSpacing.xxs),
            Semantics(
              container: true,
              label: '${ProfileCopy.emailLabel}, ${email ?? 'not available'}',
              readOnly: true,
              excludeSemantics: true,
              child: Text(
                email ?? '—',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleSmall,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(switch (email) {
              final e? when isAppleRelayEmail(e) => ProfileCopy.hiddenEmailNote,
              _ when emailChange => ProfileCopy.emailChangeNote,
              _ => ProfileCopy.emailNote,
            }, style: AppTypography.caption),
            if (emailChange) ...[
              const SizedBox(height: AppSpacing.sm),
              SecondaryButton(
                label: ProfileCopy.changeEmail,
                icon: LucideIcons.mail,
                onPressed: () => context.push(AppRoutes.emailChange),
              ),
            ],
          ],
          ProfileAccountKind.guest => [
            Semantics(
              container: true,
              header: true,
              child: Text(
                ProfileCopy.guestTitle,
                style: AppTypography.titleSmall,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(ProfileCopy.guestMessage, style: AppTypography.bodySmall),
            const SizedBox(height: AppSpacing.md),
            SecondaryButton(
              label: ProfileCopy.signIn,
              icon: LucideIcons.logIn,
              onPressed: () =>
                  context.push(AppRoutes.signIn(returnTo: AppRoutes.profile)),
            ),
          ],
          ProfileAccountKind.localOnly => [
            Text(ProfileCopy.localOnlyMessage, style: AppTypography.bodySmall),
          ],
        },
      ),
    );
  }
}
