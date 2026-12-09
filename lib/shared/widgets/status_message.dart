import 'package:flutter/material.dart';

/// Shows a short confirmation of something that actually happened (for
/// example "Netflix added."), replacing any message already shown.
///
/// Only for completed actions: never use it to describe work that hasn't
/// happened or features that don't exist.
void showStatusMessage(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
