import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/theme/theme.dart';

/// Gives a screen the horizontal inset that keeps its content readable:
/// the standard screen inset on phones, and wide enough on tablets to
/// centre the content at [AppSizes.contentMaxWidth].
class ContentInsetBuilder extends StatelessWidget {
  const ContentInsetBuilder({
    super.key,
    required this.builder,
    this.minimum = AppSpacing.screenHorizontal,
  });

  /// Builds the content with the horizontal [inset] for each side.
  final Widget Function(BuildContext context, double inset) builder;

  /// The smallest inset, used whenever the screen is narrower than the
  /// content width.
  final double minimum;

  /// The inset for a screen [width] pixels wide.
  static double insetFor(
    double width, {
    double minimum = AppSpacing.screenHorizontal,
  }) => math.max(minimum, (width - AppSizes.contentMaxWidth) / 2);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          builder(context, insetFor(constraints.maxWidth, minimum: minimum)),
    );
  }
}
