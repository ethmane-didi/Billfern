import 'package:flutter/widgets.dart';

import '../../core/theme/theme.dart';

/// Billfern's switch: a midnight track when on, lavender when off, a white
/// thumb and a 48 px tap target. Exposes `toggled` semantics; pass
/// [semanticLabel] when it stands alone (inside a [SettingsToggleRow] the
/// row carries the semantics instead).
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;

  /// `null` disables the switch.
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  static const double _trackWidth = 52;
  static const double _trackHeight = 32;
  static const double _thumbInset = 3;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final enabled = onChanged != null;
    const thumb = _trackHeight - _thumbInset * 2;
    return Semantics(
      container: true,
      toggled: value,
      enabled: enabled,
      label: semanticLabel,
      onTap: enabled ? () => onChanged(!value) : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged(!value) : null,
        child: SizedBox(
          width: AppSizes.minTapTarget + AppSpacing.xs,
          height: AppSizes.minTapTarget,
          child: Center(
            child: AnimatedOpacity(
              duration: AppMotion.fast,
              opacity: enabled ? 1 : AppMotion.disabledOpacity,
              child: AnimatedContainer(
                duration: AppMotion.fast,
                curve: AppMotion.standard,
                width: _trackWidth,
                height: _trackHeight,
                padding: const EdgeInsets.all(_thumbInset),
                decoration: BoxDecoration(
                  color: value ? AppColors.midnight : AppColors.lavender,
                  borderRadius: AppRadius.pillAll,
                  border: Border.all(
                    color: value ? AppColors.midnight : AppColors.borderStrong,
                    width: AppSizes.hairline,
                  ),
                ),
                child: AnimatedAlign(
                  duration: AppMotion.fast,
                  curve: AppMotion.standard,
                  alignment: value
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    width: thumb - AppSizes.hairline * 2,
                    height: thumb - AppSizes.hairline * 2,
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                      boxShadow: AppShadows.switchThumb,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
