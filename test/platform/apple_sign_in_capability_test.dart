import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every iOS configuration is signed for Sign in with Apple', () {
    final entitlements = File('ios/Runner/Runner.entitlements')
        .readAsStringSync();
    expect(entitlements, contains('com.apple.developer.applesignin'));

    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    const setting = 'CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;';
    expect(setting.allMatches(project), hasLength(3));
  });
}
