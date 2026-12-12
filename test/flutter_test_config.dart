import 'dart:async';

import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_fonts/src/google_fonts_base.dart' as google_fonts;

/// Global test setup: text always uses the default test font. Loading the
/// bundled Manrope would change layouts part-way through a test, and its thin
/// anti-aliased strokes make the text-contrast guideline unreliable.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  google_fonts.assetManifest = _NoBundledFonts();
  await testMain();
}

class _NoBundledFonts implements AssetManifest {
  @override
  List<String> listAssets() => const [];

  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}
