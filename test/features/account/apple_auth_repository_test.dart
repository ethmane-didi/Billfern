import 'dart:convert';

import 'package:billfern/features/account/data/apple_credentials.dart';
import 'package:billfern/features/account/data/supabase_auth_repository.dart';
import 'package:billfern/features/account/domain/auth_models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

/// Sign in with Apple through the real Supabase client, against a fake
/// server and a fake Apple sheet.

const _userId = '0a000000-0000-4000-8000-00000000000a';
const _relay = 'x7f3@privaterelay.appleid.com';

String _jwt(Map<String, Object?> claims) => [
  for (final part in [
    {'alg': 'HS256'},
    claims,
  ])
    base64Url.encode(utf8.encode(jsonEncode(part))).replaceAll('=', ''),
  'signature',
].join('.');

/// Apple's sheet. By default the person approves and Apple signs the nonce.
class _FakeApple implements AppleCredentials {
  bool approves = true;
  bool fails = false;
  bool sendsToken = true;
  String? tamperedNonce;
  String? name;
  Object? revoked = false;

  final List<String> nonces = [];
  final List<String> checked = [];

  @override
  Future<AppleCredential?> request({required String hashedNonce}) async {
    nonces.add(hashedNonce);
    if (fails) throw const AuthFailure(AuthFailureKind.appleFailed);
    if (!approves) return null;
    return AppleCredential(
      identityToken: sendsToken
          ? _jwt({'nonce': tamperedNonce ?? hashedNonce})
          : null,
      authorizationCode: 'fresh-code',
      name: name,
    );
  }

  @override
  Future<bool> isRevoked(String appleUserId) async {
    checked.add(appleUserId);
    final result = revoked;
    return result is bool ? result : throw result!;
  }
}

class _Server {
  int status = 200;
  bool offline = false;
  String provider = 'apple';
  Map<String, Object?> metadata = {};
  int deletionStatus = 200;
  final List<http.Request> requests = [];

  Map<String, Object?> body(String path) =>
      jsonDecode(requests.singleWhere((r) => r.url.path == path).body)
          as Map<String, Object?>;

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    if (offline) throw http.ClientException('offline');
    http.Response reply(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );
    return switch (request.url.path) {
      '/auth/v1/token' when status == 200 => reply(_session(), 200),
      '/auth/v1/token' => reply({'code': 'bad_jwt', 'message': 'no'}, status),
      '/functions/v1/delete-account' => reply({}, deletionStatus),
      _ => reply({}, 200),
    };
  }

  Map<String, Object?> _session() {
    final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    return {
      'access_token': _jwt({'sub': _userId, 'exp': exp}),
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'refresh',
      'user': {
        'id': _userId,
        'aud': 'authenticated',
        'email': _relay,
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, Object?>{},
        'user_metadata': metadata,
        'identities': [
          {
            'id': 'apple-user',
            'user_id': _userId,
            'identity_id': 'identity',
            'provider': provider,
            'identity_data': {'sub': 'apple-user'},
            'created_at': '2026-01-01T00:00:00Z',
            'last_sign_in_at': '2026-01-01T00:00:00Z',
          },
        ],
      },
    };
  }
}

void main() {
  late _FakeApple apple;
  late _Server server;
  late SupabaseAuthRepository auth;

  setUp(() {
    apple = _FakeApple();
    server = _Server();
    final client = SupabaseClient(
      'http://localhost',
      'sb_publishable_test',
      httpClient: MockClient(server.handle),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    auth = SupabaseAuthRepository(client, apple: apple);
    addTearDown(client.dispose);
    addTearDown(auth.dispose);
  });

  Matcher fails(AuthFailureKind kind) =>
      throwsA(isA<AuthFailure>().having((f) => f.kind, 'kind', kind));

  group('signing in', () {
    test('Apple gets the hashed nonce and Supabase the raw one', () async {
      final user = (await auth.signInWithApple())!.user;
      expect(user.id, _userId);
      expect(user.usesApple, isTrue);

      final body = server.body('/auth/v1/token');
      final raw = body['nonce']! as String;
      expect(body['provider'], 'apple');
      expect(raw.length, greaterThanOrEqualTo(32));
      expect(apple.nonces.single, '${sha256.convert(utf8.encode(raw))}');
    });

    test('every attempt uses a new nonce', () async {
      apple.approves = false;
      await auth.signInWithApple();
      await auth.signInWithApple();
      expect(apple.nonces.toSet(), hasLength(2));
    });

    test('a hidden email address is kept as the account email', () async {
      final user = (await auth.signInWithApple())!.user;
      expect(user.email, _relay);
      expect(user.hidesEmail, isTrue);
    });

    test("closing Apple's sheet changes nothing", () async {
      apple.approves = false;
      expect(await auth.signInWithApple(), isNull);
      expect(server.requests, isEmpty);
      expect(auth.currentUser, isNull);
    });

    test('a missing token or another nonce never reaches the server', () async {
      apple.sendsToken = false;
      await expectLater(
        auth.signInWithApple(),
        fails(AuthFailureKind.appleFailed),
      );
      apple
        ..sendsToken = true
        ..tamperedNonce = 'somebody-elses';
      await expectLater(
        auth.signInWithApple(),
        fails(AuthFailureKind.appleFailed),
      );
      expect(server.requests, isEmpty);
    });

    test('a refused token and no connection are told apart', () async {
      server.status = 400;
      await expectLater(
        auth.signInWithApple(),
        fails(AuthFailureKind.appleFailed),
      );
      server.offline = true;
      await expectLater(auth.signInWithApple(), fails(AuthFailureKind.offline));
      expect(auth.currentUser, isNull);
    });

    test("Apple's name is offered only to an account without one", () async {
      apple.name = 'Sam Example';
      expect((await auth.signInWithApple())!.newName, 'Sam Example');
      server.metadata = {'display_name': 'Sammy'};
      expect((await auth.signInWithApple())!.newName, isNull);
    });
  });

  group('removed access', () {
    test("is checked with Apple's id for the account", () async {
      expect(await auth.isAppleAccessRevoked(), isFalse);
      await auth.signInWithApple();
      expect(await auth.isAppleAccessRevoked(), isFalse);
      apple.revoked = true;
      expect(await auth.isAppleAccessRevoked(), isTrue);
      expect(apple.checked, ['apple-user', 'apple-user']);
    });

    test('a failed check never signs anyone out', () async {
      await auth.signInWithApple();
      apple.revoked = StateError('unavailable');
      expect(await auth.isAppleAccessRevoked(), isFalse);
    });
  });

  group('deleting an account', () {
    const path = '/functions/v1/delete-account';

    Future<void> signIn() async {
      await auth.signInWithApple();
      server.requests.clear();
      apple.nonces.clear();
    }

    test('sends a fresh code for the server to revoke', () async {
      await signIn();
      await auth.deleteAccount();
      expect(server.body(path), {
        'confirm': SupabaseAuthRepository.deleteConfirmation,
        'appleCode': 'fresh-code',
      });
      expect(auth.currentUser, isNull);
    });

    test("without Apple's confirmation nothing is sent", () async {
      await signIn();
      apple.approves = false;
      await expectLater(
        auth.deleteAccount(),
        fails(AuthFailureKind.appleNotConfirmed),
      );
      apple.fails = true;
      await expectLater(
        auth.deleteAccount(),
        fails(AuthFailureKind.appleNotConfirmed),
      );
      expect(server.requests, isEmpty);
      expect(auth.currentUser, isNotNull);
    });

    test('a code the server refuses keeps the account', () async {
      await signIn();
      server.deletionStatus = 409;
      await expectLater(
        auth.deleteAccount(),
        fails(AuthFailureKind.appleNotConfirmed),
      );
      expect(auth.currentUser, isNotNull);
    });

    test('can go ahead without Apple when the person insists', () async {
      await signIn();
      await auth.deleteAccount(confirmWithApple: false);
      expect(apple.nonces, isEmpty);
      expect(server.body(path), isNot(contains('appleCode')));
      expect(auth.currentUser, isNull);
    });

    test('an email account never involves Apple', () async {
      server.provider = 'email';
      await signIn();
      await auth.deleteAccount();
      expect(apple.nonces, isEmpty);
      expect(server.body(path), isNot(contains('appleCode')));
    });
  });

  group('NativeAppleCredentials', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel(
      'com.aboutyou.dart_packages.sign_in_with_apple',
    );

    void answer(Future<Object?> Function(MethodCall) handler) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, handler);

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    test('closing the sheet is not an error', () async {
      answer(
        (_) async =>
            throw PlatformException(code: 'authorization-error/canceled'),
      );
      expect(
        await const NativeAppleCredentials().request(hashedNonce: 'n'),
        isNull,
      );
    });

    test('anything else is a plain failure without platform text', () async {
      for (final code in ['authorization-error/failed', 'not-supported']) {
        answer((_) async => throw PlatformException(code: code));
        await expectLater(
          const NativeAppleCredentials().request(hashedNonce: 'n'),
          fails(AuthFailureKind.appleFailed),
        );
      }
    });
  });
}
