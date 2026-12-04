import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/money/money_parser.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/buttons/secondary_button.dart';
import '../../../../shared/widgets/confirmation_sheet.dart';
import '../../../../shared/widgets/currency_selector.dart';
import '../../../../shared/widgets/gradient_scaffold.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../data/insight_state_repository.dart';
import '../../domain/insight_state.dart';
import '../insight_presentation.dart';
import '../providers/insight_providers.dart';
import '../widgets/budget_overview_card.dart';

/// Create, edit or remove the monthly subscription budget.
///
/// The amount is parsed into exact minor units (`MoneyParser`, no floating
/// point) and validated by `SubscriptionBudget.validate`. The budget keeps
/// the currency chosen here; changing the display currency never rewrites
/// it. The editor remembers which identity it was opened for and refuses to
/// save into a different one (account switch, sign-out, sample mode).
class BudgetEditorScreen extends ConsumerStatefulWidget {
  const BudgetEditorScreen({super.key});

  @override
  ConsumerState<BudgetEditorScreen> createState() => _BudgetEditorScreenState();
}

class _BudgetEditorScreenState extends ConsumerState<BudgetEditorScreen> {
  /// The repository this editor was opened for. Captured in [initState]
  /// (not lazily), so a later identity switch is always detected.
  late final InsightStateRepository _openedFor;
  late final SubscriptionBudget? _initial = ref.read(
    subscriptionBudgetProvider,
  );
  late String _currency =
      _initial?.amount.currencyCode ?? ref.read(preferredCurrencyProvider);
  late final TextEditingController _amount = TextEditingController(
    text: _initial == null ? '' : _plainAmount(_initial.amount),
  );
  static const String _saveFailed = 'Couldn\'t save that change. Try again.';

  String? _error;
  bool _saving = false;
  bool _stale = false;

  @override
  void initState() {
    super.initState();
    _openedFor = ref.read(insightStateRepositoryProvider);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// "1234.50" for editing (exact, from minor units).
  static String _plainAmount(Money money) {
    final digits = Currency.of(money.currencyCode).decimalDigits;
    if (digits == 0) return '${money.minorUnits}';
    final perMajor = Currency.of(money.currencyCode).minorPerMajor;
    final whole = money.minorUnits ~/ perMajor;
    final fraction = (money.minorUnits % perMajor).toString().padLeft(
      digits,
      '0',
    );
    return '$whole.$fraction';
  }

  MoneyParseResult? get _parsed => _amount.text.trim().isEmpty
      ? null
      : MoneyParser.parse(_amount.text, _currency);

  bool get _identityChanged =>
      _stale ||
      !identical(_openedFor, ref.read(insightStateRepositoryProvider));

  void _close() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.insights);

  Future<void> _save() async {
    if (_identityChanged) return;
    final parsed = _parsed;
    switch (parsed) {
      case null:
        setState(() => _error = 'Enter your monthly budget.');
        return;
      case MoneyParseError(:final message):
        setState(() => _error = message);
        return;
      case ParsedMoney(:final money):
        setState(() {
          _saving = true;
          _error = null;
        });
        final BudgetError? error;
        try {
          error = await ref
              .read(insightStateControllerProvider.notifier)
              .setBudget(money);
        } on Object {
          // A storage failure must not block the editor (specification
          // section 14): keep the input and let the user try again.
          if (!mounted) return;
          setState(() {
            _saving = false;
            _error = _saveFailed;
          });
          return;
        }
        if (!mounted) return;
        setState(() {
          _saving = false;
          _error = BudgetCopy.validationMessage(error);
        });
        if (error == null) _close();
    }
  }

  Future<void> _remove() async {
    if (_identityChanged) return;
    final confirmed = await showConfirmationSheet(
      context,
      title: 'Remove budget?',
      message:
          'Billfern stops comparing your spending with a budget. Your '
          'subscriptions are not affected.',
      confirmLabel: 'Remove budget',
      destructive: true,
    );
    if (!confirmed || !mounted || _identityChanged) return;
    try {
      await ref.read(insightStateControllerProvider.notifier).removeBudget();
    } on Object {
      if (mounted) setState(() => _error = _saveFailed);
      return;
    }
    if (mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    // An identity or data-mode switch while the editor is open: never save
    // into the new identity.
    ref.listen(insightStateRepositoryProvider, (_, next) {
      if (!identical(next, _openedFor) && !_stale) {
        setState(() => _stale = true);
      }
    });

    final parsed = _parsed;
    final preview = switch (parsed) {
      ParsedMoney(:final money) =>
        '${CurrencyFormatter.format(money)} per month',
      _ => null,
    };
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return GradientScaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inset = math.max(
              AppSpacing.screenHorizontal,
              (constraints.maxWidth - AppSizes.contentMaxWidth) / 2,
            );
            return ListView(
              padding: EdgeInsets.fromLTRB(
                inset,
                AppSpacing.xs,
                inset,
                bottomInset + AppSpacing.xl,
              ),
              children: [
                ScreenHeader(title: 'Monthly budget', onBack: _close),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Compare your monthly recurring subscription spending with '
                  'a budget. It stays on this device and keeps the currency '
                  'you choose.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                if (_stale) ...[
                  const SizedBox(height: AppSpacing.md),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      'Your account or data changed while editing, so this '
                      'budget can\'t be saved. Close and open the editor '
                      'again.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.dangerStrong,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _amount,
                        enabled: !_stale,
                        onChanged: (_) => setState(() => _error = null),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _save(),
                        style: AppTypography.bodyMedium,
                        decoration: InputDecoration(
                          labelText: 'Monthly budget',
                          labelStyle: AppTypography.bodyMedium.copyWith(
                            color: AppColors.textMuted,
                          ),
                          errorText: _error,
                          helperText: preview,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _CurrencyButton(
                      code: _currency,
                      enabled: !_stale,
                      onChanged: (code) => setState(() {
                        _currency = code;
                        _error = null;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                PrimaryButton(
                  label: 'Save budget',
                  icon: LucideIcons.check,
                  isLoading: _saving,
                  onPressed: _stale || _saving ? null : _save,
                ),
                if (_initial != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  SecondaryButton(
                    label: 'Remove budget',
                    icon: LucideIcons.trash2,
                    onPressed: _stale ? null : _remove,
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                Semantics(
                  container: true,
                  header: true,
                  child: Text('Right now', style: AppTypography.sectionTitle),
                ),
                const SizedBox(height: AppSpacing.sm),
                IgnorePointer(child: BudgetOverviewCard(onEdit: () {})),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CurrencyButton extends ConsumerWidget {
  const _CurrencyButton({
    required this.code,
    required this.enabled,
    required this.onChanged,
  });

  final String code;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = Currency.of(code);
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: 'Budget currency, ${currency.name}. Change',
      excludeSemantics: true,
      child: PressableScale(
        onPressed: !enabled
            ? null
            : () async {
                final picked = await showCurrencyPicker(
                  context,
                  selectedCode: code,
                  suggestedCode: ref.read(suggestedCurrencyProvider).code,
                  title: 'Budget currency',
                  description:
                      'The budget keeps this currency. It is converted only '
                      'to compare with spending in your display currency.',
                );
                if (picked != null) onChanged(picked);
              },
        child: Container(
          height: AppSizes.inputHeight,
          constraints: const BoxConstraints(minWidth: AppSizes.minTapTarget),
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
