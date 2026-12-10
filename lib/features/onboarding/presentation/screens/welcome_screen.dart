import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/widgets/billfern_logo.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/content_inset_builder.dart';
import '../../../../shared/widgets/currency_selector.dart';
import '../../../../shared/widgets/fade_slide_in.dart';
import '../../../../shared/widgets/gradient_scaffold.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../account/domain/auth_models.dart';
import '../../../account/presentation/providers/account_providers.dart';
import '../../../account/presentation/widgets/account_scaffold.dart';
import '../providers/onboarding_providers.dart';

/// First-launch welcome: the Billfern logo, what the app does, and a choice
/// between starting fresh and exploring sample data.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  static const double _logoSize = 168;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onboarding = ref.read(onboardingCompletedProvider.notifier);
    final accountsAvailable =
        ref.watch(authControllerProvider) is! AuthUnavailable;

    return GradientScaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inset = ContentInsetBuilder.insetFor(
              constraints.maxWidth,
              minimum: AppSpacing.xl,
            );
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                inset,
                AppSpacing.xxl,
                inset,
                AppSpacing.xl,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - AppSpacing.xxl * 2,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    FadeSlideIn(
                      child: Column(
                        children: [
                          const BillfernLogo(size: _logoSize),
                          const SizedBox(height: AppSpacing.lg),
                          Semantics(
                            container: true,
                            header: true,
                            child: Text(
                              AppConstants.tagline,
                              textAlign: TextAlign.center,
                              style: AppTypography.headlineLarge,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'See every subscription, what renews next and what '
                            'you spend each month — in your currency.',
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyLarge.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxl),
                    const FadeSlideIn(
                      index: 1,
                      child: Column(
                        children: [
                          _Highlights(),
                          SizedBox(height: AppSpacing.xs),
                          _CurrencyConfirmation(),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxl),
                    FadeSlideIn(
                      index: 2,
                      child: Column(
                        children: [
                          PrimaryButton(
                            label: 'Get started',
                            icon: LucideIcons.arrowRight,
                            onPressed: onboarding.finish,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          SecondaryButton(
                            label: 'Explore with sample data',
                            icon: LucideIcons.flaskConical,
                            onPressed: () =>
                                onboarding.finish(withSampleData: true),
                          ),
                          if (accountsAvailable)
                            LinkButton(
                              label: 'Sign in or create an account',
                              onPressed: () => context.push(
                                AppRoutes.signIn(createAccount: true),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.md),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                LucideIcons.lock,
                                size: AppSizes.iconXs,
                                color: AppColors.textMuted,
                              ),
                              const SizedBox(width: AppSpacing.xxs),
                              Flexible(
                                child: Text(
                                  'Your data stays on this device unless you '
                                  'turn on cloud sync.',
                                  style: AppTypography.caption,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Highlights extends StatelessWidget {
  const _Highlights();

  static const _items = [
    (LucideIcons.layoutGrid, 'All your subscriptions in one place'),
    (LucideIcons.calendarClock, 'Know what renews next'),
    (LucideIcons.coins, 'Totals in your own currency'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (icon, text) in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              children: [
                Container(
                  width: AppSizes.subscriptionIconSm,
                  height: AppSizes.subscriptionIconSm,
                  decoration: const BoxDecoration(
                    color: AppColors.surfaceTranslucent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: AppSizes.iconSm,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(text, style: AppTypography.titleSmall)),
              ],
            ),
          ),
      ],
    );
  }
}

/// The suggested display currency, confirmed in place (A1.8): one tap
/// opens the existing picker; doing nothing keeps the suggestion. No extra
/// step and no account needed.
class _CurrencyConfirmation extends ConsumerWidget {
  const _CurrencyConfirmation();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(preferredCurrencyProvider);
    final currency = Currency.of(code);
    final text = 'Totals in ${currency.name} (${currency.code})';

    Future<void> change() async {
      final picked = await showCurrencyPicker(
        context,
        selectedCode: code,
        suggestedCode: ref.read(suggestedCurrencyProvider).code,
      );
      if (picked != null && picked != code) {
        await ref.read(preferredCurrencyProvider.notifier).select(picked);
      }
    }

    return Semantics(
      container: true,
      button: true,
      label: '$text. Change',
      excludeSemantics: true,
      onTap: change,
      child: PressableScale(
        onPressed: change,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: Row(
            children: [
              const Icon(
                LucideIcons.coins,
                size: AppSizes.iconSm,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: Text(text, style: AppTypography.bodySmall)),
              const SizedBox(width: AppSpacing.xs),
              Text('Change', style: AppTypography.labelMedium),
            ],
          ),
        ),
      ),
    );
  }
}
