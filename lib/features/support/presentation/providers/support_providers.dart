import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/platform/app_info.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../account/domain/data_export.dart';
import '../../data/data_export_sharer.dart';
import '../../data/link_opener.dart';
import '../../domain/support_links.dart';

/// The configured support and legal destinations (none by default).
final supportLinksProvider = Provider<SupportLinks>(
  (ref) => SupportLinks.fromEnvironment(),
);

final linkOpenerProvider = Provider<LinkOpener>(
  (ref) => const UrlLauncherLinkOpener(),
);

final appInfoGatewayProvider = Provider<AppInfoGateway>(
  (ref) => const AppInfoGateway(),
);

/// This build's version, or `null` when the platform can't report it
/// (tests, desktop).
final appVersionProvider = FutureProvider<AppVersion?>(
  (ref) => ref.read(appInfoGatewayProvider).appVersion(),
);

/// The platform name used in feedback details.
final platformNameProvider = Provider<String>(
  (ref) => switch (defaultTargetPlatform) {
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.android => 'Android',
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.fuchsia => 'Fuchsia',
  },
);

/// Where "Rate Billfern" leads on this platform, or `null` (hidden).
final reviewUrlProvider = Provider<Uri?>(
  (ref) => ref.watch(supportLinksProvider).reviewUrl(defaultTargetPlatform),
);

final dataExportSharerProvider = Provider<DataExportSharer>(
  (ref) => const SharePlusDataExportSharer(),
);

/// "Export my data": the active identity's **own** subscriptions (never
/// sample data), with their full history, as the portable JSON export,
/// handed to the share sheet. Works for every membership.
final dataExportActionProvider = Provider<DataExportAction>(
  DataExportAction.new,
);

class DataExportAction {
  DataExportAction(this._ref);

  final Ref _ref;

  Future<ExportShareOutcome> share({Rect? origin}) {
    final repository = _ref.read(personalSubscriptionRepositoryProvider);
    final now = _ref.read(clockProvider)();
    final json = const DataExportService().toJson([
      ...repository.fetchAll(),
      ...repository.fetchEnded(),
    ], exportedAt: now);
    final date = DateFormat('yyyy-MM-dd').format(now);
    return _ref
        .read(dataExportSharerProvider)
        .share(
          fileName: 'billfern-export-$date.json',
          json: json,
          origin: origin,
        );
  }
}
