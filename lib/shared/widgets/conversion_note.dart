import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/money/exchange_rates.dart';
import '../../core/theme/theme.dart';
import '../../core/utils/date_labels.dart';
import '../../core/utils/plural.dart';

/// Small caption explaining how a converted total was produced: whose rates,
/// from which day, whether they are old, and which subscriptions were left
/// out because no rate was available. Renders nothing when no conversion was
/// involved.
class ConversionNote extends StatelessWidget {
  const ConversionNote({
    super.key,
    required this.isEstimate,
    required this.rateState,
    this.coversPast = false,
    this.excludedCount = 0,
    this.missingCurrencies = const {},
    this.textAlign = TextAlign.start,
  });

  final bool isEstimate;
  final ExchangeRateState rateState;

  /// Whether earlier months are included: they use today's rates too, not
  /// the rates of those months, and the note says so.
  final bool coversPast;
  final int excludedCount;
  final Set<String> missingCurrencies;
  final TextAlign textAlign;

  /// "ECB rates, Dec 11, 2026".
  static String ratesLabel(ExchangeRates rates) =>
      '${rates.source} rates, ${DateLabels.date(rates.asOf)}';

  /// The note text, or `null` when there is nothing to explain.
  static String? describe({
    required bool isEstimate,
    required ExchangeRateState rateState,
    bool coversPast = false,
    int excludedCount = 0,
    Set<String> missingCurrencies = const {},
  }) {
    final parts = <String>[];
    if (isEstimate) {
      parts.add('Estimate');
      if (rateState case RatesAvailable(:final rates, :final isStale)) {
        final label = ratesLabel(rates);
        parts.add(coversPast ? 'past months also use $label' : label);
        if (isStale) parts.add('may be outdated');
      }
    }
    if (excludedCount > 0) {
      final codes = (missingCurrencies.toList()..sort()).join(', ');
      parts.add(
        'Excludes $excludedCount '
        '${Plural.noun(excludedCount, 'subscription')} in $codes '
        '(no rate)',
      );
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final text = describe(
      isEstimate: isEstimate,
      rateState: rateState,
      coversPast: coversPast,
      excludedCount: excludedCount,
      missingCurrencies: missingCurrencies,
    );
    if (text == null) return const SizedBox.shrink();
    final warning = excludedCount > 0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          warning ? LucideIcons.triangleAlert : LucideIcons.info,
          size: AppSizes.iconXs,
          color: warning ? AppColors.dangerStrong : AppColors.textMuted,
        ),
        const SizedBox(width: AppSpacing.xxs),
        Flexible(
          child: Text(
            text,
            textAlign: textAlign,
            style: AppTypography.caption.copyWith(
              color: warning ? AppColors.dangerStrong : AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}
