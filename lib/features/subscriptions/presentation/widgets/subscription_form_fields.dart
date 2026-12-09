// The input fields of the subscription form (add and edit), kept apart
// from the form's state and save logic in `subscription_form_screen.dart`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/widgets/currency_selector.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../notifications/domain/notification_preferences.dart';
import '../../../notifications/domain/reminder_override.dart';
import '../../../notifications/presentation/providers/notification_settings_providers.dart';
import '../../../notifications/presentation/subscription_reminder_copy.dart';
import '../../../notifications/presentation/widgets/subscription_reminder_sheet.dart';
import '../../domain/subscription_draft.dart';

/// A titled form section (the title is a screen-reader header).
class FormSection extends StatelessWidget {
  const FormSection({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(label, style: AppTypography.titleSmall),
        ),
        const SizedBox(height: AppSpacing.xs),
        child,
      ],
    );
  }
}

class FormTextInput extends StatelessWidget {
  const FormTextInput({
    super.key,
    required this.label,
    required this.controller,
    required this.onChanged,
    this.hint,
    this.error,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
    this.maxLength,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String? hint;
  final String? error;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      maxLines: maxLines,
      maxLength: maxLength,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      style: AppTypography.bodyMedium,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppTypography.bodyMedium.copyWith(
          color: AppColors.textMuted,
        ),
        floatingLabelStyle: AppTypography.labelMedium.copyWith(
          color: AppColors.textPrimary,
        ),
        hintText: hint,
        errorText: error,
        counterText: '',
      ),
    );
  }
}

class FormCurrencyField extends ConsumerWidget {
  const FormCurrencyField({
    super.key,
    required this.code,
    required this.onChanged,
  });

  final String code;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = Currency.of(code);
    return Semantics(
      container: true,
      button: true,
      label: 'Currency, ${currency.name}. Change',
      excludeSemantics: true,
      child: PressableScale(
        onPressed: () async {
          final picked = await showCurrencyPicker(
            context,
            selectedCode: code,
            suggestedCode: ref.read(suggestedCurrencyProvider).code,
            title: 'Subscription currency',
            description:
                'The currency you are charged in. Totals are converted to '
                'your display currency.',
          );
          if (picked != null) onChanged(picked);
        },
        child: Container(
          height: AppSizes.inputHeight,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppRadius.mdAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(currency.code, style: AppTypography.labelLarge),
              const SizedBox(width: AppSpacing.xxs),
              const Icon(
                LucideIcons.chevronDown,
                size: AppSizes.iconSm,
                color: AppColors.textPrimary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live preview of the parsed price ("kr 199.00 per month"), plus the
/// converted monthly estimate when the form currency differs from the
/// display currency. Makes typos such as a misplaced separator obvious.
class FormPricePreview extends ConsumerWidget {
  const FormPricePreview({super.key, required this.draft});

  final SubscriptionDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final amount = draft.amountMinor;
    if (amount == null) return const SizedBox.shrink();
    final converter = ref.watch(moneyConverterProvider);
    final price = Money(amount, draft.currencyCode);
    final parts = <String>[
      '${CurrencyFormatter.format(price)} '
          '${draft.billingCycle.label.toLowerCase()}',
    ];
    if (draft.currencyCode != converter.targetCurrency) {
      final converted = converter.convert(
        draft.billingCycle.monthlyCost(price),
      );
      parts.add(
        converted == null
            ? 'no ${draft.currencyCode} rate, excluded from '
                  '${converter.targetCurrency} totals'
            : '≈ ${CurrencyFormatter.format(converted)}/mo in '
                  '${converter.targetCurrency}'
                  '${converter.usesMockRates ? ' (mock rates)' : ''}',
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, left: AppSpacing.md),
      child: Text(parts.join(' · '), style: AppTypography.caption),
    );
  }
}

/// The reminder choice as a row that opens the Default / Off / Custom
/// control (section 14.3).
class FormReminderField extends ConsumerWidget {
  const FormReminderField({
    super.key,
    required this.choice,
    required this.onTap,
  });

  final ReminderChoice choice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(notificationSettingsProvider);
    final days = SubscriptionReminderCopy.phrase([
      ...choice.offsetsDays,
      if (choice.renewalDay) ReminderOffsets.renewalDay,
    ]);
    final value = switch (choice.mode) {
      ReminderOverrideMode.inherit => SubscriptionReminderCopy.defaultSummary(
        preferences,
      ),
      ReminderOverrideMode.off => 'Off',
      ReminderOverrideMode.custom => 'Custom: ${days ?? 'no days selected'}',
    };
    final caption = choice.origin == ReminderOverrideOrigin.legacy
        ? 'Kept from your earlier reminder choice'
        : null;
    return Semantics(
      container: true,
      button: true,
      label: ['${SubscriptionReminderCopy.title}, $value', ?caption].join('. '),
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppSizes.inputHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppRadius.mdAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              const Icon(
                LucideIcons.bell,
                size: AppSizes.iconMd,
                color: AppColors.textPrimary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(value, style: AppTypography.bodyMedium),
                    if (caption != null)
                      Text(caption, style: AppTypography.caption),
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
      ),
    );
  }
}

class FormDateField extends StatelessWidget {
  const FormDateField({
    super.key,
    required this.date,
    required this.onTap,
    required this.semanticsName,
    this.error,
    this.dateLabel = DateLabels.weekdayDate,
  });

  final DateTime? date;
  final VoidCallback onTap;
  final String? error;

  /// What the field is, for screen readers ("Next renewal date").
  final String semanticsName;
  final String Function(DateTime) dateLabel;

  @override
  Widget build(BuildContext context) {
    final date = this.date;
    final text = date == null ? 'Choose a date' : dateLabel(date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          button: true,
          label: [semanticsName, text, ?error].join(', '),
          excludeSemantics: true,
          child: PressableScale(
            onPressed: onTap,
            child: Container(
              height: AppSizes.inputHeight,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: AppRadius.mdAll,
                border: Border.all(
                  color: error == null
                      ? AppColors.border
                      : AppColors.dangerStrong,
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.calendarDays,
                    size: AppSizes.iconMd,
                    color: AppColors.textPrimary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      text,
                      style: AppTypography.bodyMedium.copyWith(
                        color: date == null
                            ? AppColors.textMuted
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.md,
              top: AppSpacing.xxs,
            ),
            child: Text(
              error!,
              style: AppTypography.caption.copyWith(
                color: AppColors.dangerStrong,
              ),
            ),
          ),
      ],
    );
  }
}
