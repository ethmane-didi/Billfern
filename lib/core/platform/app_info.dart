import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// This build's version, as the operating system reports it.
@immutable
class AppVersion {
  const AppVersion({required this.version, required this.build});

  /// The marketing version, for example `1.0.0`.
  final String version;

  /// The build number, for example `1`.
  final String build;

  /// "1.0.0 (1)".
  String get label => '$version ($build)';

  static final RegExp _version = RegExp(r'^[0-9A-Za-z.+\-]{1,32}$');

  /// Parses the native reply; `null` for anything unexpected.
  static AppVersion? fromNative(Object? reply) {
    if (reply is! Map) return null;
    final version = reply['version'];
    final build = reply['build'];
    if (version is! String || build is! String) return null;
    if (!_version.hasMatch(version) || !_version.hasMatch(build)) return null;
    return AppVersion(version: version, build: build);
  }

  @override
  bool operator ==(Object other) =>
      other is AppVersion && other.version == version && other.build == build;

  @override
  int get hashCode => Object.hash(version, build);
}

/// Reads the app version over the approved native channel
/// `com.billfern.app/device` (method `appVersion`, no arguments), so no
/// package is needed. Every failure gives `null`.
class AppInfoGateway {
  const AppInfoGateway([
    this._channel = const MethodChannel('com.billfern.app/device'),
  ]);

  final MethodChannel _channel;

  static const String appVersionMethod = 'appVersion';

  Future<AppVersion?> appVersion() async {
    try {
      return AppVersion.fromNative(
        await _channel.invokeMethod<Object?>(appVersionMethod),
      );
    } on Object {
      return null;
    }
  }
}
