import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../../core/theme/theme.dart';

/// Apple's black sign-in button, with Billfern's pill shape (which Apple's
/// guidelines allow). The logo, font and colours are Apple's: don't restyle.
class AppleSignInButton extends StatelessWidget {
  const AppleSignInButton({super.key, required this.onPressed});

  static const String label = 'Continue with Apple';

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      enabled: onPressed != null,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      // The text size follows the button's height, so it can't grow freely.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.1,
        child: SignInWithAppleButton(
          text: label,
          height: AppSizes.minTapTarget,
          borderRadius: AppRadius.pillAll,
          onPressed: onPressed,
        ),
      ),
    );
  }
}
