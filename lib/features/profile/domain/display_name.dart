import 'package:flutter/widgets.dart' show StringCharacters;

/// Why a display name can't be saved.
enum DisplayNameError {
  /// Longer than [DisplayName.maxLength] characters.
  tooLong,

  /// Contains control or formatting characters (line breaks, tabs, …).
  invalidCharacters,
}

/// The result of checking a typed display name.
final class DisplayNameCheck {
  const DisplayNameCheck._(this.value, this.error);

  /// The normalized name; `null` when the name is empty (removing it) or
  /// invalid.
  final String? value;
  final DisplayNameError? error;

  bool get isValid => error == null;
}

/// Rules for the optional display name (Phase 8 specification, section 6).
/// Pure. Any script is allowed (Unicode letters, marks, digits, spaces,
/// apostrophes, hyphens, emoji); length is counted in user-perceived
/// characters (grapheme clusters).
abstract final class DisplayName {
  static const int maxLength = 50;

  /// Characters that would break a single-line name: C0 and C1 controls,
  /// line and paragraph separators, and bidirectional overrides.
  static final RegExp _forbidden = RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u2028\u2029\u202A-\u202E\u2066-\u2069]',
  );

  static final RegExp _spaces = RegExp(r'\s+');

  /// Trims, collapses inner whitespace and validates [raw]. An empty
  /// result is valid and means "no name".
  static DisplayNameCheck check(String raw) {
    if (_forbidden.hasMatch(raw.replaceAll(RegExp(r'[ \t\n\r]'), ' '))) {
      return const DisplayNameCheck._(null, DisplayNameError.invalidCharacters);
    }
    final normalized = raw.trim().replaceAll(_spaces, ' ');
    if (normalized.isEmpty) return const DisplayNameCheck._(null, null);
    if (normalized.characters.length > maxLength) {
      return const DisplayNameCheck._(null, DisplayNameError.tooLong);
    }
    return DisplayNameCheck._(normalized, null);
  }

  /// Up to two initials: the first character of the first and last words,
  /// upper-cased where the script has case. `null` without a name.
  static String? initials(String? name) {
    final words = _words(name);
    if (words.isEmpty) return null;
    final first = words.first.characters.first;
    if (words.length == 1) return first.toUpperCase();
    return '$first${words.last.characters.first}'.toUpperCase();
  }

  /// The name used in greetings: the first word ("Ana María" → "Ana").
  static String? greetingName(String? name) {
    final words = _words(name);
    return words.isEmpty ? null : words.first;
  }

  static List<String> _words(String? name) {
    if (name == null) return const [];
    return [
      for (final word in name.trim().split(_spaces))
        if (word.isNotEmpty) word,
    ];
  }
}
