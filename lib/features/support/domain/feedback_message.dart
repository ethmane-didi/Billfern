/// What the feedback is about.
enum FeedbackKind {
  problem('Report a problem', 'Problem report'),
  improvement('Suggest an improvement', 'Suggestion'),
  help('Ask for help', 'Help request');

  const FeedbackKind(this.label, this.subjectLabel);

  final String label;
  final String subjectLabel;
}

/// Composes a feedback email. Pure. The body contains only what the user
/// typed and, if they leave it switched on, the technical line they can
/// see before sending (app version and platform). It never includes
/// subscriptions, amounts, email addresses, account or membership ids, or
/// tokens.
abstract final class FeedbackMessage {
  static const int maxLength = 2000;

  static String subject(FeedbackKind kind) => 'Billfern: ${kind.subjectLabel}';

  static String body(String message, {String? technicalDetails}) {
    final text = message.trim();
    final details = technicalDetails?.trim();
    return [
      text,
      if (details != null && details.isNotEmpty) ...['', '—', details],
    ].join('\n');
  }

  /// "Billfern 1.0.0 (1) · iOS", or just the platform without a version.
  static String technicalLine({String? appVersion, required String platform}) =>
      appVersion == null ? platform : 'Billfern $appVersion · $platform';

  /// The `mailto:` link for [email]. Spaces stay `%20` (not `+`), which mail
  /// apps show correctly.
  static Uri mailto(
    String email, {
    required FeedbackKind kind,
    required String message,
    String? technicalDetails,
  }) => Uri.parse(
    'mailto:$email'
    '?subject=${Uri.encodeComponent(subject(kind))}'
    '&body=${Uri.encodeComponent(body(message, technicalDetails: technicalDetails))}',
  );
}
