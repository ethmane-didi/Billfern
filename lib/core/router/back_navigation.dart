import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

extension BackNavigation on BuildContext {
  /// Goes back to the previous screen, or to [fallback] when there is none
  /// (a screen opened from a notification, a deep link or a restored route).
  void popOrGo(String fallback) => canPop() ? pop() : go(fallback);
}
