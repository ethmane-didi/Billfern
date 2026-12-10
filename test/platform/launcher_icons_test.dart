import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Width, height and PNG colour type (2 = RGB, 6 = RGBA) from the header.
({int width, int height, int colorType}) _png(String path) {
  final bytes = File(path).readAsBytesSync();
  expect(bytes.sublist(1, 4), utf8.encode('PNG'), reason: '$path is not a PNG');
  final header = ByteData.sublistView(bytes, 16, 26);
  return (
    width: header.getUint32(0),
    height: header.getUint32(4),
    colorType: header.getUint8(9),
  );
}

void main() {
  test('every iOS app icon exists at its size, opaque', () {
    const folder = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final contents = jsonDecode(
      File('$folder/Contents.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final images = contents['images'] as List<dynamic>;
    expect(images, isNotEmpty);
    final sizes = <int>{};
    for (final image in images.cast<Map<String, dynamic>>()) {
      final points = double.parse((image['size'] as String).split('x').first);
      final scale = int.parse((image['scale'] as String).replaceAll('x', ''));
      final png = _png('$folder/${image['filename']}');
      final expected = (points * scale).round();
      expect((png.width, png.height), (expected, expected));
      // No alpha channel: the App Store rejects transparent app icons.
      expect(png.colorType, 2, reason: '${image['filename']} has alpha');
      sizes.add(expected);
    }
    expect(sizes, contains(1024));
  });

  test('Android has legacy, round, adaptive and themed launcher icons', () {
    const res = 'android/app/src/main/res';
    const densities = {
      'mdpi': 1.0,
      'hdpi': 1.5,
      'xhdpi': 2.0,
      'xxhdpi': 3.0,
      'xxxhdpi': 4.0,
    };
    for (final MapEntry(key: density, value: factor) in densities.entries) {
      final folder = '$res/mipmap-$density';
      final legacy = (48 * factor).round();
      final adaptive = (108 * factor).round();
      expect(_png('$folder/ic_launcher.png').width, legacy);
      expect(_png('$folder/ic_launcher_round.png').width, legacy);
      expect(_png('$folder/ic_launcher_foreground.png').width, adaptive);
      // Foreground and monochrome layers need transparency.
      expect(_png('$folder/ic_launcher_foreground.png').colorType, 6);
      expect(_png('$folder/ic_launcher_monochrome.png').colorType, 6);
    }
    for (final name in ['ic_launcher', 'ic_launcher_round']) {
      final xml = File('$res/mipmap-anydpi-v26/$name.xml').readAsStringSync();
      expect(xml, contains('@color/ic_launcher_background'));
      expect(xml, contains('@mipmap/ic_launcher_foreground'));
      expect(xml, contains('@mipmap/ic_launcher_monochrome'));
    }
    expect(
      File('$res/values/ic_launcher_background.xml').readAsStringSync(),
      contains('#08061A'),
    );
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
    expect(manifest, contains('android:roundIcon="@mipmap/ic_launcher_round"'));
  });
}
