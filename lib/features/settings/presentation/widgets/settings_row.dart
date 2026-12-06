import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/pressable_scale.dart';

/// A Settings section label ("PREFERENCES"), announced as a header.
class SettingsSectionLabel extends StatelessWidget {
  const SettingsSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.xs),
      child: Semantics(
        container: true,
        header: true,
        child: Text(label, style: AppTypography.labelSmall),
      ),
    );
  }
}

/// White card holding [SettingsRow]s separated by hairlines.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      borderRadius: AppRadius.lgAll,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              const SizedBox(
                height: AppSizes.hairline,
                child: ColoredBox(color: AppColors.border),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// What the trailing glyph of a [SettingsRow] says about its action.
enum SettingsRowKind {
  /// Opens another Billfern screen (chevron).
  navigation,

  /// Leaves the app (browser, store, mail): an external-link glyph, and
  /// screen readers hear "opens outside Billfern".
  external,

  /// Shows a fact; not tappable.
  info,
}

/// One Settings line: icon tile, title, optional value and a trailing
/// glyph. Read as a single button (or text, for [SettingsRowKind.info]).
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.icon,
    required this.title,
    this.value,
    this.onTap,
    this.kind = SettingsRowKind.navigation,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  final SettingsRowKind kind;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    final tappable = kind != SettingsRowKind.info && onTap != null;
    final label = [
      title,
      ?value,
      if (kind == SettingsRowKind.external) 'opens outside Billfern',
    ].join(', ');
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: AppSizes.subscriptionIconSm,
              height: AppSizes.subscriptionIconSm,
              decoration: const BoxDecoration(
                color: AppColors.lavender,
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(
                icon,
                size: AppSizes.iconSm,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTypography.titleSmall),
                  if (value != null)
                    Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall,
                    ),
                ],
              ),
            ),
            if (tappable)
              Icon(
                kind == SettingsRowKind.external
                    ? LucideIcons.externalLink
                    : LucideIcons.chevronRight,
                size: kind == SettingsRowKind.external
                    ? AppSizes.iconSm
                    : AppSizes.iconMd,
                color: AppColors.textMuted,
              ),
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      button: tappable,
      label: label,
      excludeSemantics: true,
      onTap: tappable ? onTap : null,
      child: tappable ? PressableScale(onPressed: onTap, child: row) : row,
    );
  }
}
