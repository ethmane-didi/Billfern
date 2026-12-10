import 'package:billfern/core/platform/app_info.dart';
import 'package:billfern/features/support/domain/feedback_message.dart';
import 'package:billfern/features/support/domain/support_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SupportLinks', () {
    test('nothing is configured by default', () {
      final links = SupportLinks.fromEnvironment();
      expect(links.supportEmail, isNull);
      expect(links.helpUrl, isNull);
      expect(links.privacyUrl, isNull);
      expect(links.termsUrl, isNull);
      for (final platform in TargetPlatform.values) {
        expect(links.reviewUrl(platform), isNull, reason: '$platform');
      }
    });

    test('valid destinations are kept', () {
      final links = SupportLinks.parse(
        supportEmail: ' support@billfern.example ',
        helpUrl: 'https://billfern.example/help',
        privacyUrl: 'https://billfern.example/privacy',
        termsUrl: 'https://billfern.example/terms',
        appStoreId: '1234567890',
        playStoreListed: true,
      );
      expect(links.supportEmail, 'support@billfern.example');
      expect(links.helpUrl, Uri.parse('https://billfern.example/help'));
      expect(links.privacyUrl!.host, 'billfern.example');
      expect(links.termsUrl!.path, '/terms');
      expect(
        links.reviewUrl(TargetPlatform.iOS).toString(),
        'https://apps.apple.com/app/id1234567890?action=write-review',
      );
      expect(
        links.reviewUrl(TargetPlatform.android).toString(),
        'https://play.google.com/store/apps/details?id=com.billfern.app',
      );
      expect(links.reviewUrl(TargetPlatform.macOS), isNull);
    });

    test('invalid destinations are dropped, never guessed', () {
      final links = SupportLinks.parse(
        supportEmail: 'not an email',
        helpUrl: 'http://billfern.example/help',
        privacyUrl: 'javascript:alert(1)',
        termsUrl: 'https://user:secret@billfern.example/terms',
        appStoreId: 'id123',
      );
      expect(links.supportEmail, isNull);
      expect(links.helpUrl, isNull, reason: 'https only');
      expect(links.privacyUrl, isNull);
      expect(links.termsUrl, isNull, reason: 'no credentials in links');
      expect(links.reviewUrl(TargetPlatform.iOS), isNull);
      expect(
        SupportLinks.parse(supportEmail: 'a@b.c,evil@x.y').supportEmail,
        isNull,
      );
    });
  });

  group('FeedbackMessage', () {
    test('the subject names the kind only', () {
      expect(
        FeedbackMessage.subject(FeedbackKind.problem),
        'Billfern: Problem report',
      );
      expect(
        FeedbackMessage.subject(FeedbackKind.improvement),
        'Billfern: Suggestion',
      );
      expect(
        FeedbackMessage.subject(FeedbackKind.help),
        'Billfern: Help request',
      );
    });

    test('the body is the message plus the visible details, if kept', () {
      expect(FeedbackMessage.body('  Hello  '), 'Hello');
      expect(
        FeedbackMessage.body(
          'Hello',
          technicalDetails: 'Billfern 1.0.0 (1) · iOS',
        ),
        'Hello\n\n—\nBillfern 1.0.0 (1) · iOS',
      );
      expect(
        FeedbackMessage.technicalLine(appVersion: '1.0.0 (1)', platform: 'iOS'),
        'Billfern 1.0.0 (1) · iOS',
      );
      expect(FeedbackMessage.technicalLine(platform: 'Android'), 'Android');
    });

    test('the mailto link carries only the subject and typed body', () {
      final uri = FeedbackMessage.mailto(
        'support@billfern.example',
        kind: FeedbackKind.help,
        message: 'How do I export? 50% & more',
      );
      expect(uri.scheme, 'mailto');
      expect(uri.path, 'support@billfern.example');
      expect(uri.queryParameters['subject'], 'Billfern: Help request');
      expect(uri.queryParameters['body'], 'How do I export? 50% & more');
      expect(uri.toString(), isNot(contains('+')));
    });
  });

  group('AppVersion', () {
    test('parses the native reply strictly', () {
      expect(
        AppVersion.fromNative({'version': '1.0.0', 'build': '1'}),
        const AppVersion(version: '1.0.0', build: '1'),
      );
      expect(
        AppVersion.fromNative({'version': '1.0.0', 'build': '1'})!.label,
        '1.0.0 (1)',
      );
      for (final reply in <Object?>[
        null,
        'nope',
        {'version': '1.0.0'},
        {'version': 1, 'build': '1'},
        {'version': '1.0.0 <script>', 'build': '1'},
        {'version': '', 'build': '1'},
      ]) {
        expect(AppVersion.fromNative(reply), isNull, reason: '$reply');
      }
    });

    test('the gateway asks the device channel and never throws', () async {
      const channel = MethodChannel('com.billfern.app/device');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return {'version': '2.1.0', 'build': '42'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(
        await const AppInfoGateway().appVersion(),
        const AppVersion(version: '2.1.0', build: '42'),
      );
      expect(calls.single.method, 'appVersion');
      expect(calls.single.arguments, isNull);

      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'boom'),
      );
      expect(await const AppInfoGateway().appVersion(), isNull);

      messenger.setMockMethodCallHandler(channel, null);
      expect(await const AppInfoGateway().appVersion(), isNull);
    });
  });
}
