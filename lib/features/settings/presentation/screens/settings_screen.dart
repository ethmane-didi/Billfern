import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/billfern_logo.dart';
import '../../../../shared/widgets/profile_avatar.dart';
import '../../../../shared/widgets/section_label.dart';
import '../../../account/presentation/widgets/account_sync_section.dart';
import '../../../membership/presentation/membership_copy.dart';
import '../../../membership/presentation/providers/membership_providers.dart';
import '../../../notifications/presentation/providers/notification_settings_providers.dart';
import '../../../notifications/presentation/providers/reminder_scheduling_providers.dart';
import '../../../notifications/presentation/reminder_settings_copy.dart';
import '../../../profile/presentation/profile_copy.dart';
import '../../../profile/presentation/providers/profile_providers.dart';
import '../../../support/data/data_export_sharer.dart';
import '../../../support/presentation/providers/support_providers.dart';
import '../../../support/presentation/widgets/feedback_sheet.dart';
import '../widgets/settings_row.dart';

/// Settings destination, in four parts:
///
/// 1. ACCOUNT: the personal profile card, My membership and account sync.
/// 2. PREFERENCES: display currency and renewal reminders.
/// 3. SUPPORT and ABOUT: only destinations configured for this build
///    (feedback, rating, help, privacy, terms), the version and About.
/// 4. DATA & SECURITY: export, local erase, sign out and account deletion,
///    available for every membership and kept apart from the rest.
///
/// A non-lazy scroll view, so every row exists for screen readers and
/// tests even when off screen.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.md,
          AppSpacing.screenHorizontal,
          bottomInset + AppSpacing.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              child: Text('Settings', style: AppTypography.headlineMedium),
            ),
            const SectionLabel('ACCOUNT'),
            const _ProfileCard(),
            const SizedBox(height: AppSpacing.sm),
            const _MembershipGroup(),
            const SizedBox(height: AppSpacing.sm),
            const AccountSyncSection(),
            const SectionLabel('PREFERENCES'),
            const _PreferencesGroup(),
            const _SupportSection(),
            const SectionLabel('ABOUT'),
            const _VersionRow(),
            const _AboutCard(),
            const SectionLabel('DATA & SECURITY'),
            const _ExportGroup(),
            const SizedBox(height: AppSpacing.sm),
            const LocalDataSection(),
            const _AccountSecurity(),
          ],
        ),
      ),
    );
  }
}

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final name = profile.displayName ?? ProfileCopy.noName;
    final summary = ProfileCopy.settingsSummary(profile);
    return Semantics(
      container: true,
      button: true,
      label: '${ProfileCopy.settingsTitle}, $name, $summary',
      excludeSemantics: true,
      onTap: () => context.go(AppRoutes.profile),
      child: AppCard(
        onTap: () => context.go(AppRoutes.profile),
        child: Row(
          children: [
            ProfileAvatar(initials: profile.initials),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleMedium,
                  ),
                  Text(
                    '${ProfileCopy.settingsTitle} · $summary',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(
              LucideIcons.chevronRight,
              size: AppSizes.iconMd,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _MembershipGroup extends ConsumerWidget {
  const _MembershipGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(membershipProvider);
    return SettingsGroup(
      children: [
        SettingsRow(
          icon: LucideIcons.sparkles,
          title: 'My membership',
          value: MembershipCopy.summary(view),
          onTap: () => context.go(AppRoutes.membership),
        ),
      ],
    );
  }
}

class _PreferencesGroup extends ConsumerWidget {
  const _PreferencesGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = Currency.of(ref.watch(preferredCurrencyProvider));
    final reminders = ReminderSettingsCopy.summary(
      ref.watch(notificationSettingsProvider),
      ref.watch(reminderSchedulingProvider),
      use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return SettingsGroup(
      children: [
        SettingsRow(
          icon: LucideIcons.coins,
          title: 'Display currency',
          value: '${currency.code} · ${currency.name}',
          onTap: () => context.go(AppRoutes.currency),
        ),
        SettingsRow(
          icon: LucideIcons.bell,
          title: ReminderSettingsCopy.title,
          value: reminders,
          onTap: () => context.go(AppRoutes.notifications),
        ),
      ],
    );
  }
}

/// Only destinations configured for this build; nothing otherwise.
class _SupportSection extends ConsumerWidget {
  const _SupportSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(supportLinksProvider);
    final review = ref.watch(reviewUrlProvider);
    final opener = ref.read(linkOpenerProvider);
    final rows = [
      if (links.supportEmail case final email?)
        SettingsRow(
          icon: LucideIcons.messageSquare,
          title: 'Send feedback',
          value: 'Report a problem, suggest an improvement or ask for help',
          onTap: () => showFeedbackSheet(context, email: email),
        ),
      if (review != null)
        SettingsRow(
          icon: LucideIcons.star,
          title: 'Rate Billfern',
          kind: SettingsRowKind.external,
          onTap: () => opener.open(review),
        ),
      if (links.helpUrl case final help?)
        SettingsRow(
          icon: LucideIcons.lifeBuoy,
          title: 'Help and support',
          kind: SettingsRowKind.external,
          onTap: () => opener.open(help),
        ),
      if (links.privacyUrl case final privacy?)
        SettingsRow(
          icon: LucideIcons.shield,
          title: 'Privacy policy',
          kind: SettingsRowKind.external,
          onTap: () => opener.open(privacy),
        ),
      if (links.termsUrl case final terms?)
        SettingsRow(
          icon: LucideIcons.fileText,
          title: 'Terms of Use (EULA)',
          kind: SettingsRowKind.external,
          onTap: () => opener.open(terms),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('SUPPORT'),
        SettingsGroup(children: rows),
      ],
    );
  }
}

class _VersionRow extends ConsumerWidget {
  const _VersionRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    if (version == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: SettingsGroup(
        children: [
          SettingsRow(
            icon: LucideIcons.info,
            title: 'Version',
            value: version.label,
            kind: SettingsRowKind.info,
          ),
        ],
      ),
    );
  }
}

class _ExportGroup extends ConsumerWidget {
  const _ExportGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sample = ref.watch(dataModeProvider) == DataMode.sample;
    return SettingsGroup(
      children: [
        Builder(
          builder: (rowContext) => SettingsRow(
            icon: LucideIcons.download,
            title: 'Export my data',
            value: sample
                ? "Your own subscriptions as a file. Sample data isn't "
                      'included.'
                : 'Your subscriptions and history as a file',
            onTap: () => _export(rowContext, ref),
          ),
        ),
      ],
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final outcome = await ref
        .read(dataExportActionProvider)
        .share(origin: origin);
    if (outcome == ExportShareOutcome.failed) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text("Couldn't export your data. Try again."),
          ),
        );
    }
  }
}

class _AccountSecurity extends StatelessWidget {
  const _AccountSecurity();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: AppSpacing.sm),
      child: AccountSecurityActions(),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const BillfernLogo(
                size: AppSizes.brandMarkAbout,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        AppConstants.appName,
                        style: AppTypography.titleLarge,
                      ),
                    ),
                    Text(
                      AppConstants.tagline,
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Track every subscription, see what renews next and what you '
            'spend each month. Your data is stored on this device, and in '
            'your account only if you turn on cloud sync.',
            style: AppTypography.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Service logos are trademarks of their respective owners, shown '
            'only to identify each service (via Simple Icons). Exchange rates '
            'are euro reference rates from the European Central Bank, for '
            'information only.',
            style: AppTypography.caption,
          ),
        ],
      ),
    );
  }
}
