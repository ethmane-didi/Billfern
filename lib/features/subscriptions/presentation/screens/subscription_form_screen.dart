import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/money/money.dart';
import '../../../../core/money/money_parser.dart';
import '../../../../core/router/app_destination.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme.dart';
import '../../../../core/utils/date_labels.dart';
import '../../../../core/utils/date_math.dart';
import '../../../../shared/models/billing_cycle.dart';
import '../../../../shared/models/subscription.dart';
import '../../../../shared/models/subscription_catalog_item.dart';
import '../../../../shared/models/subscription_category.dart';
import '../../../../shared/providers/catalog_providers.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/currency_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/buttons/primary_button.dart';
import '../../../../shared/widgets/choice_pill.dart';
import '../../../../shared/widgets/status_message.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/gradient_scaffold.dart';
import '../../../../shared/widgets/screen_header.dart';
import '../../../../shared/widgets/subscription_logo.dart';
import '../../../notifications/domain/reminder_override.dart';
import '../../../notifications/presentation/providers/notification_settings_providers.dart';
import '../../../notifications/presentation/providers/subscription_reminder_providers.dart';
import '../../../notifications/presentation/subscription_reminder_copy.dart';
import '../../../notifications/presentation/widgets/subscription_reminder_sheet.dart';
import '../../domain/subscription_draft.dart';
import '../../../membership/presentation/widgets/subscription_limit_sheet.dart';
import '../widgets/subscription_form_fields.dart';

enum _FormMode { custom, catalog, edit }

/// Configuration form for adding (from the catalog or custom) or editing a
/// subscription.
class SubscriptionFormScreen extends ConsumerWidget {
  const SubscriptionFormScreen.custom({super.key})
    : _mode = _FormMode.custom,
      catalogId = null,
      subscriptionId = null;

  const SubscriptionFormScreen.catalog({super.key, required this.catalogId})
    : _mode = _FormMode.catalog,
      subscriptionId = null;

  const SubscriptionFormScreen.edit({super.key, required this.subscriptionId})
    : _mode = _FormMode.edit,
      catalogId = null;

  final _FormMode _mode;

  /// Catalog service to pre-fill from (catalog mode).
  final String? catalogId;

  /// Subscription to edit (edit mode).
  final String? subscriptionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferred = ref.watch(preferredCurrencyProvider);
    final catalog = ref.watch(subscriptionCatalogProvider);

    Widget body;
    switch (_mode) {
      case _FormMode.custom:
        body = _SubscriptionForm(
          initial: SubscriptionDraft.custom(currencyCode: preferred),
        );
      case _FormMode.catalog:
        body = catalog.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) =>
              const _Missing(message: 'The catalog could not load.'),
          data: (catalog) {
            final item = catalog.byId(catalogId);
            if (item == null) {
              return const _Missing(message: 'This service is not available.');
            }
            return _SubscriptionForm(
              catalogItem: item,
              initial: SubscriptionDraft.fromCatalog(
                item,
                currencyCode: preferred,
              ),
            );
          },
        );
      case _FormMode.edit:
        final existing = ref.read(subscriptionByIdProvider(subscriptionId!));
        if (existing == null) {
          body = const _Missing(message: 'This subscription no longer exists.');
        } else {
          body = _SubscriptionForm(
            existing: existing,
            catalogItem: catalog.value?.byId(existing.catalogId),
            initial: SubscriptionDraft.fromSubscription(
              existing,
              today: ref.read(todayProvider),
            ),
          );
        }
    }

    return GradientScaffold(body: SafeArea(bottom: false, child: body));
  }
}

class _Missing extends StatelessWidget {
  const _Missing({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppSpacing.screenPadding,
      child: Column(
        children: [
          const SizedBox(height: AppSpacing.xs),
          ScreenHeader(title: 'Subscription', onBack: () => _leave(context)),
          const SizedBox(height: AppSpacing.xl),
          EmptyStateCard(
            icon: LucideIcons.searchX,
            title: 'Not found',
            message: message,
          ),
        ],
      ),
    );
  }
}

void _leave(BuildContext context) => context.canPop()
    ? context.pop()
    : context.go(AppDestination.subscriptions.path);

class _SubscriptionForm extends ConsumerStatefulWidget {
  const _SubscriptionForm({
    required this.initial,
    this.catalogItem,
    this.existing,
  });

  final SubscriptionDraft initial;
  final SubscriptionCatalogItem? catalogItem;
  final Subscription? existing;

  @override
  ConsumerState<_SubscriptionForm> createState() => _SubscriptionFormState();
}

class _SubscriptionFormState extends ConsumerState<_SubscriptionForm> {
  late SubscriptionDraft _draft = widget.initial;
  late final TextEditingController _name = TextEditingController(
    text: widget.initial.name,
  );
  late final TextEditingController _plan = TextEditingController(
    text: widget.initial.plan,
  );
  late final TextEditingController _amount = TextEditingController(
    text: widget.initial.amountMinor == null
        ? ''
        : MoneyParser.toInput(
            Money(widget.initial.amountMinor!, widget.initial.currencyCode),
          ),
  );
  late final TextEditingController _interval = TextEditingController(
    text: '${widget.initial.billingCycle.count}',
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.initial.notes,
  );
  late final TextEditingController _website = TextEditingController(
    text: widget.initial.website,
  );

  late bool _customCycle =
      widget.initial.billingCycle.kind == BillingCycleKind.custom;
  late BillingUnit _customUnit = widget.initial.billingCycle.unit;
  String? _amountError;
  String? _intervalError;
  bool _showErrors = false;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  /// The stored reminder choice when editing (or its legacy equivalent).
  late final ReminderOverride? _storedReminder = widget.existing == null
      ? null
      : ref
            .read(subscriptionRemindersProvider.notifier)
            .effective(widget.existing!);

  /// The reminder choice (Default for a new subscription). Stored in the
  /// identity's local notification settings after the subscription is
  /// saved; the synced legacy `reminder` field is never changed by it.
  late ReminderChoice _reminder = switch (_storedReminder) {
    final stored? => ReminderChoice.of(stored),
    null => ReminderChoice.inherit,
  };

  Future<void> _pickReminder() async {
    final picked = await pickSubscriptionReminder(
      context,
      initial: _reminder,
      cycle: _draft.billingCycle,
    );
    if (picked != null && mounted) setState(() => _reminder = picked);
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _plan,
      _amount,
      _interval,
      _notes,
      _website,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _update(SubscriptionDraft draft) => setState(() => _draft = draft);

  void _onAmountChanged(String text) {
    final result = MoneyParser.parse(text, _draft.currencyCode);
    setState(() {
      switch (result) {
        case ParsedMoney(:final money):
          _amountError = null;
          _draft = _draft.copyWith(amountMinor: money.minorUnits);
        case MoneyParseError(:final message):
          _amountError = text.trim().isEmpty ? null : message;
          _draft = _draft.copyWith(clearAmount: true);
      }
    });
  }

  void _onCurrencyChanged(String code) {
    _update(_draft.copyWith(currencyCode: code));
    // Re-parse: precision differs between currencies.
    _onAmountChanged(_amount.text);
  }

  void _setCustomInterval() {
    final count = int.tryParse(_interval.text.trim());
    setState(() {
      if (count == null || count < 1 || count > BillingCycle.maxCount) {
        _intervalError = 'Enter a number from 1 to ${BillingCycle.maxCount}';
      } else {
        _intervalError = null;
        _draft = _draft.copyWith(
          billingCycle: BillingCycle.custom(count, _customUnit),
        );
      }
    });
  }

  Future<void> _pickDate() async {
    final today = ref.read(todayProvider);
    final initial =
        _draft.nextRenewal != null && !_draft.nextRenewal!.isBefore(today)
        ? _draft.nextRenewal!
        : _draft.billingCycle.advance(today, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: DateTime(today.year + 5, today.month, today.day),
      helpText: 'Next renewal date',
    );
    if (picked != null) _update(_draft.copyWith(nextRenewal: picked));
  }

  Future<void> _pickPayingSince() async {
    final today = DateMath.dateOnly(ref.read(todayProvider));
    final stored = _draft.storedPayingSince;
    // A stored start after today (another device's time zone) stays
    // selectable; new choices are today or earlier.
    final last = stored != null && stored.isAfter(today) ? stored : today;
    final current = _draft.payingSince ?? today;
    final first = SubscriptionDraft.earliestPayingSince;
    final initial = current.isAfter(last)
        ? last
        : current.isBefore(first)
        ? first
        : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'Paying since',
    );
    if (picked != null) _update(_draft.copyWith(payingSince: picked));
  }

  Future<void> _save() async {
    final today = ref.read(todayProvider);
    final errors = _draft.validate(today: today);
    setState(() => _showErrors = true);
    if (errors.isNotEmpty || _amountError != null || _intervalError != null) {
      return;
    }

    setState(() => _saving = true);
    final subscription = _draft.toSubscription(
      id: ref.read(subscriptionIdGeneratorProvider)(),
      today: today,
      now: ref.read(clockProvider)(),
      existing: widget.existing,
    );
    final notifier = ref.read(subscriptionsProvider.notifier);
    final reminders = ref.read(subscriptionRemindersProvider.notifier);
    try {
      if (_isEdit) {
        await notifier.update(subscription);
      } else {
        final limit = await notifier.add(subscription);
        if (!limit.isAllowed) {
          // The free limit applies (Pro enforcement only): nothing was
          // saved. Keep the form and explain.
          if (!mounted) return;
          setState(() => _saving = false);
          await showSubscriptionLimitSheet(context, ref, limit);
          return;
        }
      }
    } on Object {
      // Storage failed: nothing was saved. Keep the form and its input.
      if (!mounted) return;
      setState(() => _saving = false);
      showStatusMessage(context, SubscriptionDraftCopy.saveFailed);
      return;
    }
    // Only an actual change is stored, so an imported choice kept as is
    // stays imported.
    var reminderFailed = false;
    final stored = _storedReminder;
    if (stored == null || !_reminder.sameAs(stored)) {
      final result = await reminders.set(_reminder.toOverride(subscription.id));
      reminderFailed = result == ReminderSaveResult.failed;
    }
    if (!mounted) return;
    if (_isEdit) {
      _leave(context);
    } else {
      context.go(AppRoutes.subscriptionDetails(subscription.id));
    }
    final saved = _isEdit ? 'Changes saved.' : '${subscription.name} added.';
    showStatusMessage(
      context,
      reminderFailed
          ? "$saved Its reminder choice couldn't be saved. Try again from "
                'its details.'
          : saved,
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final errors = _showErrors ? _draft.validate(today: today) : const {};
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final branding = ref
        .watch(subscriptionLogoResolverProvider)
        .resolve(
          name: _draft.name.trim().isEmpty ? '?' : _draft.name,
          category: _draft.category,
          catalogItem: widget.catalogItem,
          websiteDomain: SubscriptionDraft.normalizeDomain(_draft.website),
          customColor: _draft.customColor,
          customGlyph: _draft.customGlyph,
        );

    return LayoutBuilder(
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
            ScreenHeader(
              title: _isEdit ? 'Edit subscription' : 'New subscription',
              onBack: () => _leave(context),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppCard(
              child: Row(
                children: [
                  SubscriptionLogo(
                    branding: branding,
                    size: SubscriptionLogoSize.large,
                    shape: SubscriptionLogoShape.squircle,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FormTextInput(
                      label: 'Name',
                      controller: _name,
                      hint: 'e.g. Local gym',
                      error: errors[DraftField.name],
                      maxLength: SubscriptionDraft.maxNameLength,
                      onChanged: (value) =>
                          _update(_draft.copyWith(name: value)),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.catalogItem != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'From the catalog: ${widget.catalogItem!.name} · '
                '${widget.catalogItem!.domain}',
                style: AppTypography.caption,
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            FormSection(
              label: 'Price',
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FormTextInput(
                      label: 'Amount',
                      controller: _amount,
                      hint: '0.00',
                      error: _amountError ?? errors[DraftField.amount],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.,\s]')),
                      ],
                      onChanged: _onAmountChanged,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  FormCurrencyField(
                    code: _draft.currencyCode,
                    onChanged: _onCurrencyChanged,
                  ),
                ],
              ),
            ),
            FormPricePreview(draft: _draft),
            const SizedBox(height: AppSpacing.lg),
            FormSection(
              label: 'Billing cycle',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      for (final preset in BillingCycle.presets)
                        ChoicePill(
                          label: preset.label,
                          selected:
                              !_customCycle && _draft.billingCycle == preset,
                          onSelected: () {
                            setState(() => _customCycle = false);
                            _update(_draft.copyWith(billingCycle: preset));
                          },
                        ),
                      ChoicePill(
                        label: 'Custom',
                        selected: _customCycle,
                        onSelected: () {
                          setState(() => _customCycle = true);
                          _setCustomInterval();
                        },
                      ),
                    ],
                  ),
                  if (_customCycle) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: AppSizes.numberFieldWidth,
                          child: FormTextInput(
                            label: 'Every',
                            controller: _interval,
                            error: _intervalError,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: (_) => _setCustomInterval(),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Wrap(
                            spacing: AppSpacing.xs,
                            children: [
                              for (final unit in BillingUnit.values)
                                ChoicePill(
                                  label: unit.plural,
                                  selected: unit == _customUnit,
                                  onSelected: () {
                                    setState(() => _customUnit = unit);
                                    _setCustomInterval();
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FormSection(
              label: 'Next renewal',
              child: FormDateField(
                date: _draft.nextRenewal,
                error: errors[DraftField.nextRenewal],
                onTap: _pickDate,
                semanticsName: 'Next renewal date',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FormSection(
              label: 'Paying since',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FormDateField(
                    date: _draft.payingSince ?? ref.watch(todayProvider),
                    error: errors[DraftField.payingSince],
                    onTap: _pickPayingSince,
                    semanticsName: 'Paying since',
                    dateLabel: DateLabels.date,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.md),
                    child: Text(
                      SubscriptionDraftCopy.payingSinceNote,
                      style: AppTypography.caption,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FormSection(
              label: 'Category',
              child: Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final category in SubscriptionCategory.values)
                    ChoicePill(
                      label: category.label,
                      icon: category.icon,
                      selected: category == _draft.category,
                      onSelected: () =>
                          _update(_draft.copyWith(category: category)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FormSection(
              label: SubscriptionReminderCopy.title,
              child: FormReminderField(choice: _reminder, onTap: _pickReminder),
            ),
            const SizedBox(height: AppSpacing.lg),
            FormSection(
              label: 'Details (optional)',
              child: Column(
                children: [
                  FormTextInput(
                    label: 'Plan',
                    controller: _plan,
                    hint: 'e.g. Premium',
                    onChanged: (value) => _update(_draft.copyWith(plan: value)),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  FormTextInput(
                    label: 'Website',
                    controller: _website,
                    hint: 'example.com',
                    error: errors[DraftField.website],
                    keyboardType: TextInputType.url,
                    onChanged: (value) =>
                        _update(_draft.copyWith(website: value)),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  FormTextInput(
                    label: 'Notes',
                    controller: _notes,
                    hint: 'Shared with family, cancel before trial ends…',
                    error: errors[DraftField.notes],
                    maxLines: 3,
                    maxLength: SubscriptionDraft.maxNotesLength,
                    onChanged: (value) =>
                        _update(_draft.copyWith(notes: value)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            if (_showErrors &&
                (errors.isNotEmpty ||
                    _amountError != null ||
                    _intervalError != null)) ...[
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  'Check the highlighted fields.',
                  textAlign: TextAlign.center,
                  style: AppTypography.labelMedium.copyWith(
                    color: AppColors.dangerStrong,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            PrimaryButton(
              label: _isEdit ? 'Save changes' : 'Add subscription',
              icon: _isEdit ? LucideIcons.check : LucideIcons.plus,
              isLoading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ],
        );
      },
    );
  }
}

/// Wording for the subscription form.
abstract final class SubscriptionDraftCopy {
  static const saveFailed =
      "Couldn't save it. Your changes are still here. Try again.";

  static const payingSinceNote =
      'Earlier months count as estimated spending from the billing terms, '
      'not as recorded payments.';
}
