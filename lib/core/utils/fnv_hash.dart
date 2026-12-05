import 'dart:convert';

/// FNV-1a hashes for stable identifiers and fingerprints (not
/// cryptographic). Dart's 64-bit integers wrap on overflow, which is the
/// arithmetic FNV needs.
abstract final class FnvHash {
  /// FNV-1a 64-bit offset basis (0xcbf29ce484222325) as a signed integer.
  static const int _offset64 = -3750763034362895579;
  static const int _prime64 = 0x100000001b3;
  static const int _offset32 = 0x811c9dc5;
  static const int _prime32 = 0x01000193;
  static const int _mask32 = 0xFFFFFFFF;

  /// FNV-1a 64-bit hash of the UTF-8 bytes of [input], as 16 lower-case hex
  /// digits.
  static String hex64(String input) {
    var hash = _offset64;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash *= _prime64;
    }
    final high = (hash >> 32) & _mask32;
    final low = hash & _mask32;
    return high.toRadixString(16).padLeft(8, '0') +
        low.toRadixString(16).padLeft(8, '0');
  }

  /// FNV-1a 32-bit hash of the UTF-8 bytes of [input], from 0 to 2³² − 1.
  static int hash32(String input) {
    var hash = _offset32;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash = (hash * _prime32) & _mask32;
    }
    return hash;
  }
}
