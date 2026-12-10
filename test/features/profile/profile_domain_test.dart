import 'package:billfern/features/profile/data/profile_repository.dart';
import 'package:billfern/features/profile/domain/display_name.dart';
import 'package:billfern/features/profile/domain/local_profile.dart';
import 'package:billfern/features/profile/domain/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  group('DisplayName.check', () {
    test('trims and collapses whitespace', () {
      final check = DisplayName.check('  Ana   María \t ');
      expect(check.isValid, isTrue);
      expect(check.value, 'Ana María');
    });

    test('an empty or blank name is valid and means "no name"', () {
      for (final raw in ['', '   ', '\t\n']) {
        final check = DisplayName.check(raw);
        expect(check.isValid, isTrue, reason: raw);
        expect(check.value, isNull, reason: raw);
      }
    });

    test('accepts any script, marks, apostrophes, hyphens and emoji', () {
      for (final name in [
        'José Ñúñez',
        'Zoë O’Brien-Smith',
        '李小龍',
        'محمد',
        'Ἀλέξανδρος',
        'Đặng Thị Ngọc',
        'Dev 👩🏽‍💻',
      ]) {
        expect(DisplayName.check(name).value, name, reason: name);
      }
    });

    test('a pasted line break becomes a space', () {
      expect(DisplayName.check('Ana\nMaría').value, 'Ana María');
    });

    test('the limit counts user-perceived characters', () {
      final family = '👨‍👩‍👧' * DisplayName.maxLength;
      expect(DisplayName.check(family).isValid, isTrue);
      expect(
        DisplayName.check('$family👨‍👩‍👧').error,
        DisplayNameError.tooLong,
      );
      expect(DisplayName.check('a' * 50).isValid, isTrue);
      expect(DisplayName.check('a' * 51).error, DisplayNameError.tooLong);
    });

    test('control and bidirectional override characters are refused', () {
      for (final raw in ['A\u0000B', 'A\u0007B', 'A\u202EB', 'A\u2066B']) {
        expect(
          DisplayName.check(raw).error,
          DisplayNameError.invalidCharacters,
          reason: raw.codeUnits.toString(),
        );
      }
    });

    test('initials use the first and last words', () {
      expect(DisplayName.initials('ana maría lópez'), 'AL');
      expect(DisplayName.initials('José Ñúñez'), 'JÑ');
      expect(DisplayName.initials('Sam'), 'S');
      expect(DisplayName.initials('李小龍'), '李');
      expect(DisplayName.initials('👩🏽‍💻 Dev'), '👩🏽‍💻D');
      expect(DisplayName.initials(null), isNull);
      expect(DisplayName.initials('  '), isNull);
    });

    test('the greeting uses the first word only', () {
      expect(DisplayName.greetingName('Ana María'), 'Ana');
      expect(DisplayName.greetingName(null), isNull);
    });
  });

  group('UserProfile', () {
    test('never derives a name from the email', () {
      const profile = UserProfile(
        kind: ProfileAccountKind.account,
        email: 'alex@example.test',
      );
      expect(profile.initials, isNull);
      expect(profile.greetingName, isNull);
      expect(profile.isSignedIn, isTrue);
    });

    test('uses the saved display name', () {
      const profile = UserProfile(
        kind: ProfileAccountKind.guest,
        displayName: 'Ana María',
      );
      expect(profile.initials, 'AM');
      expect(profile.greetingName, 'Ana');
      expect(profile.isSignedIn, isFalse);
    });
  });

  group('LocalProfileCodec', () {
    final at = DateTime.utc(2026, 11, 24, 9);

    test('round-trips', () {
      final profile = LocalProfile(displayName: 'Ana María', updatedAt: at);
      expect(
        LocalProfileCodec.fromMap(LocalProfileCodec.toMap(profile)),
        profile,
      );
      expect(
        LocalProfileCodec.fromMap(
          LocalProfileCodec.toMap(LocalProfile(updatedAt: at)),
        ),
        LocalProfile(updatedAt: at),
      );
    });

    test('rejects anything malformed', () {
      for (final map in <Map<String, Object?>>[
        {},
        {'schema': 2, 'displayName': 'Ana'},
        {'schema': 1, 'displayName': 42},
        {'schema': 1, 'displayName': 'Ana', 'updatedAt': 'yesterday'},
        {'schema': 1, 'displayName': 'Ana', 'updatedAt': 7},
        {'schema': 1, 'displayName': '  Ana  '},
        {'schema': 1, 'displayName': 'A\u202EB'},
        {'schema': 1, 'displayName': 'a' * 51},
      ]) {
        expect(LocalProfileCodec.fromMap(map), isNull, reason: '$map');
      }
    });

    test('profiles are always local in M2', () {
      expect(LocalProfile.empty.origin, ProfileOrigin.thisDevice);
      expect(LocalProfile.empty.hasName, isFalse);
      expect(
        const LocalProfile(displayName: 'Ana').toString(),
        isNot(contains('Ana')),
        reason: 'never logs the name',
      );
    });
  });

  group('SembastProfileRepository', () {
    test('persists in the identity file and survives reopening', () async {
      final factory = newDatabaseFactoryMemory();
      final db = await factory.openDatabase('profile.db');
      final repository = await SembastProfileRepository.open(db);
      expect(repository.profile, LocalProfile.empty);
      final profile = LocalProfile(
        displayName: 'Ana',
        updatedAt: DateTime.utc(2026, 11, 24),
      );
      await repository.save(profile);
      final reopened = await SembastProfileRepository.open(db);
      expect(reopened.profile, profile);
      await db.close();
    });

    test('an unreadable record loads empty and is left in place', () async {
      final factory = newDatabaseFactoryMemory();
      final db = await factory.openDatabase('profile.db');
      await SembastProfileRepository.store
          .record(SembastProfileRepository.key)
          .put(db, {'schema': 99});
      final repository = await SembastProfileRepository.open(db);
      expect(repository.profile, LocalProfile.empty);
      expect(
        await SembastProfileRepository.store
            .record(SembastProfileRepository.key)
            .get(db),
        {'schema': 99},
      );
      await db.close();
    });
  });
}
