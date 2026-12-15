import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Version 1.0 is iPhone-only: iPad needs its own layouts and testing.
void main() {
  test('every iOS configuration targets iPhone only', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    final families = RegExp('TARGETED_DEVICE_FAMILY = (.+);')
        .allMatches(project)
        .map((match) => match.group(1));
    expect(families, ['1', '1', '1']);
    expect(
      File('ios/Runner/Info.plist').readAsStringSync(),
      isNot(contains('~ipad')),
    );
  });
}
