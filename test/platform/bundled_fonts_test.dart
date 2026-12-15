import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app never downloads fonts, so every weight the design uses must be
/// bundled under the file name google_fonts looks for.
void main() {
  test('every Manrope weight in use is bundled with its licence', () {
    const names = {
      'w500': 'Medium',
      'w600': 'SemiBold',
      'w700': 'Bold',
      'w800': 'ExtraBold',
    };
    final typography = File('lib/core/theme/app_typography.dart')
        .readAsStringSync();
    final used = RegExp(r'FontWeight\.(w\d+)')
        .allMatches(typography)
        .map((match) => match.group(1)!)
        .toSet();

    expect(used, names.keys.toSet());
    for (final name in names.values) {
      expect(File('assets/fonts/Manrope-$name.ttf').existsSync(), isTrue);
    }
    expect(
      File('assets/fonts/OFL.txt').readAsStringSync(),
      contains('SIL Open Font License'),
    );
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('- assets/fonts/'),
    );
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains('allowRuntimeFetching = false'),
    );
  });
}
