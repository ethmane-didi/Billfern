/// Whether Billfern Pro restrictions are switched on in this build.
///
/// Built and **disabled** (Phase 8 M5a): only
/// `--dart-define=BILLFERN_ENFORCE_PRO=true` turns them on. No value, or any
/// other value, keeps every feature open, so default and production builds
/// behave exactly as before. There is no remote switch: changing it needs a
/// new build.
abstract final class ProEnforcement {
  static const String _value = String.fromEnvironment('BILLFERN_ENFORCE_PRO');

  /// The value this build was compiled with.
  static bool get fromEnvironment => parse(_value);

  /// Only the exact text `true` enables enforcement.
  static bool parse(String raw) => raw == 'true';
}
