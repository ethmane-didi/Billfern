import 'dart:io';
import 'dart:ui';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// How sharing the export ended.
enum ExportShareOutcome { shared, dismissed, failed }

/// Hands the user's export file to the system share sheet, where the user
/// chooses where it goes. Nothing is uploaded by Billfern.
abstract interface class DataExportSharer {
  Future<ExportShareOutcome> share({
    required String fileName,
    required String json,
    Rect? origin,
  });
}

/// [DataExportSharer] over `share_plus`: writes the file to the app's
/// temporary directory (cleared by the system) and opens the share sheet.
class SharePlusDataExportSharer implements DataExportSharer {
  const SharePlusDataExportSharer();

  @override
  Future<ExportShareOutcome> share({
    required String fileName,
    required String json,
    Rect? origin,
  }) async {
    try {
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}${Platform.pathSeparator}$fileName');
      await file.writeAsString(json, flush: true);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: 'Billfern data export',
          sharePositionOrigin: origin,
        ),
      );
      return result.status == ShareResultStatus.dismissed
          ? ExportShareOutcome.dismissed
          : ExportShareOutcome.shared;
    } on Object {
      return ExportShareOutcome.failed;
    }
  }
}
