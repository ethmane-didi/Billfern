import 'package:url_launcher/url_launcher.dart';

/// Opens an external destination (browser, mail app, store). Returns
/// whether it could be opened; never throws.
abstract interface class LinkOpener {
  Future<bool> open(Uri uri);
}

/// [LinkOpener] over `url_launcher`, always outside the app.
class UrlLauncherLinkOpener implements LinkOpener {
  const UrlLauncherLinkOpener();

  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}
