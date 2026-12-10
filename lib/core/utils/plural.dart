/// English singular and plural wording for counted things.
abstract final class Plural {
  /// "subscription" for 1, otherwise "subscriptions" (or [plural]).
  static String noun(int count, String singular, [String? plural]) =>
      count == 1 ? singular : plural ?? '${singular}s';

  /// "1 subscription", "3 subscriptions" (or [plural] for irregular forms).
  static String count(int count, String singular, [String? plural]) =>
      '$count ${noun(count, singular, plural)}';
}
