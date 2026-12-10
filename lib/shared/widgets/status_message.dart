import 'package:flutter/material.dart';

/// Shows a short message about the outcome of something the user just did
/// ("Netflix added.", "Couldn't save that change. Try again."), replacing
/// any message already shown.
///
/// Only for real outcomes: never use it to describe work that hasn't
/// happened or features that don't exist.
void showStatusMessage(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Wording shared by status messages across features.
abstract final class StatusCopy {
  /// A change the user made couldn't be stored; nothing was lost on screen.
  static const String saveFailed = "Couldn't save that change. Try again.";
}
